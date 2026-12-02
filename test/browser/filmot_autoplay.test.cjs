const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const path = require('node:path');
const {test, before, after} = require('node:test');
const {chromium} = require('playwright-core');

const dart = readFileSync(path.join(__dirname, '../../lib/filmot_autoplay.dart'), 'utf8');
const script = dart.match(/const kFilmotAutoplayJs = r'''([\s\S]*?)''';/)[1];
const fixture = `<!doctype html>
  <label><input id="autoplaySwitch" type="checkbox" checked>Autoplay</label>
  <label><input id="unrelated" type="checkbox" checked>Other setting</label>
  <div id="vcard_example123"><a id="vlink0" href="#"><img id="thumb0"><span>Video</span></a></div>
  <button id="subtitle">Play subtitle</button>
  <button id="other">Other hover</button>
  <script>
    window.previews = 0; window.clicks = 0; window.subtitles = 0; window.other = 0;
    window.messages = []; window.siteChanges = []; window.previewTimer = null;
    window.FilmotBridge = {postMessage: message => window.messages.push(JSON.parse(message))};
    window.stopDownTimer = () => clearTimeout(window.previewTimer);
    autoplaySwitch.onchange = () => window.siteChanges.push(autoplaySwitch.checked);
    // Both inline and delegated hover handlers occur on Filmot result cards.
    vlink0.onmouseover = () => {
      if (autoplaySwitch.checked) window.previewTimer = setTimeout(() => window.previews++, 50);
    };
    vlink0.onclick = event => { event.preventDefault(); window.clicks++; };
    subtitle.onclick = () => window.subtitles++;
    document.getElementById('other').onmouseover = () => window.other++;
  </script>`;

let browser;
before(async () => {
  browser = await chromium.launch({
    executablePath: process.env.CUPITOR_CHROME_PATH || process.env.CHROME_BIN || '/usr/bin/google-chrome',
    headless: true,
    args: ['--no-sandbox'],
  });
});
after(async () => { await browser?.close(); });

async function pageFixture(run) {
  const page = await browser.newPage();
  try {
    await page.route('https://filmot.com/**', route => route.fulfill({contentType: 'text/html', body: fixture}));
    await page.goto('https://filmot.com/search/hello/1');
    await run(page);
  } finally { await page.close(); }
}

async function setAutoplay(page, enabled) {
  await page.evaluate(`(function() { window.__cupitorFilmotAutoplayEnabled = ${enabled}; ${script} })()`);
}

test('switches previews off and on without affecting manual playback or other settings', () => pageFixture(async page => {
  await setAutoplay(page, false);
  await page.locator('#thumb0').dispatchEvent('mouseover');
  await page.waitForTimeout(100);
  assert.equal(await page.evaluate(() => window.previews), 0);
  assert.equal(await page.locator('#autoplaySwitch').isChecked(), false);
  assert.equal(await page.locator('#unrelated').isChecked(), true);
  await page.locator('#vlink0 span').click();
  await page.locator('#subtitle').click();
  await page.locator('#other').dispatchEvent('mouseover');
  assert.deepEqual(await page.evaluate(() => [window.clicks, window.subtitles, window.other]), [1, 1, 1]);

  await setAutoplay(page, true);
  await page.locator('#thumb0').dispatchEvent('mouseover');
  await page.waitForFunction(() => window.previews === 1);
  assert.deepEqual(await page.evaluate(() => window.siteChanges), [false, true]);
  assert.deepEqual(await page.evaluate(() => window.messages), []);
}));

test('cancels a pending preview and gates newly inserted cards even without a site switch', () => pageFixture(async page => {
  await page.locator('#thumb0').dispatchEvent('mouseover');
  await setAutoplay(page, false);
  await page.evaluate(() => {
    autoplaySwitch.remove();
    document.body.insertAdjacentHTML('beforeend', '<div id="vcard_next123"><a id="vlink1"><span>New video</span></a></div>');
    vlink1.onmouseover = () => window.previews++;
    vlink1.onpointerenter = () => window.previews++;
    vlink1.onclick = () => window.clicks++;
  });
  for (const type of ['mouseover', 'mouseenter', 'pointerover', 'pointerenter']) {
    await page.locator('#vlink1 span').dispatchEvent(type);
  }
  await page.waitForTimeout(100);
  assert.equal(await page.evaluate(() => window.previews), 0);
  await page.locator('#vlink1 span').click();
  assert.equal(await page.evaluate(() => window.clicks), 1);
  await setAutoplay(page, true);
  await page.locator('#vlink1 span').dispatchEvent('mouseover');
  assert.equal(await page.evaluate(() => window.previews), 1);
}));

test('page switch changes notify the app once after repeated injections', () => pageFixture(async page => {
  await setAutoplay(page, true);
  await setAutoplay(page, true);
  await page.locator('#autoplaySwitch').uncheck();
  assert.deepEqual(await page.evaluate(() => window.messages), [{action: 'autoplayChanged', enabled: false}]);
  assert.equal(await page.evaluate(() => window.__cupitorFilmotAutoplayEnabled), false);
  await page.locator('#autoplaySwitch').check();
  assert.deepEqual(await page.evaluate(() => window.messages), [
    {action: 'autoplayChanged', enabled: false}, {action: 'autoplayChanged', enabled: true},
  ]);
}));
