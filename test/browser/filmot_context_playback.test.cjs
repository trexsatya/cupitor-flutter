const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const path = require('node:path');
const {test, before, after} = require('node:test');
const {chromium} = require('playwright-core');

const dart = readFileSync(path.join(__dirname, '../../lib/filmot_context_playback.dart'), 'utf8');
const script = dart.match(/const kFilmotContextPlaybackJs = r'''([\s\S]*?)''';/)[1];
// Locally also exercise the exact, separately published caption reader. CI
// uses the reader's JSON contract and needs only this repository checkout.
const captureScript = process.env.CUPITOR_FILMOT_CAPTURE_SCRIPT
  ? readFileSync(process.env.CUPITOR_FILMOT_CAPTURE_SCRIPT, 'utf8')
  : '(function() { return JSON.stringify(window.captureData); })();';
const firstId = 'abcdefghijk', secondId = 'lmnopqrstuv';
const firstLines = [
  {i: 0, ts: 1, t: 'Introduction'}, {i: 1, ts: 4, t: 'Before the match'},
  {i: 2, ts: 10, t: 'hello first'}, {i: 3, ts: 15, t: 'After the match'},
  {i: 4, ts: 21, t: 'Next topic'},
];
const secondLines = [
  {i: 0, ts: 1, t: 'Second introduction'}, {i: 1, ts: 8, t: 'hello second'},
  {i: 2, ts: 12, t: 'Second context'}, {i: 3, ts: 25, t: 'Second ending'},
];
function html({api = true, lines = firstLines, second = secondLines, start = 10, delay = 300, asyncAdvance = false} = {}) {
  return `<!doctype html>
    <div id="vcard_${firstId}" class="vcard0"><a id="vlink0"><img id="thumb0"><span>First video</span></a></div>
    <div id="vcard_blocked0000" class="vcard1 d-none" style="display:none">Blacklisted</div>
    <div id="vcard_${secondId}" class="vcard2"><a id="vlink2"><img id="thumb2"><span>Second video</span></a></div>
    <div id="divVideoDetails"><div class="col-6">First video</div></div>
    <iframe id="player" src="https://www.youtube.com/embed/${firstId}?enablejsapi=1&start=${start}"></iframe>
    <div id="subtitlesIn"></div>
    <button id="subtitle" onclick="jtt(2, 10)">Play subtitle</button>
    <button id="nextVideoButton" onclick="playNextVideo(selectedId === '${firstId}' ? 0 : 2, 1)">Next</button>
    <script>
      window.messages = []; window.calls = []; window.selectedId = '${firstId}';
      window.currentTime = ${start}; window.playerState = 2;
      const videos = {
        '${firstId}': ${JSON.stringify(lines)}, '${secondId}': ${JSON.stringify(second)}
      };
      window.FilmotBridge = {postMessage: value => window.messages.push(JSON.parse(value))};
      window.stopDownTimer = () => {};
      window.renderCaptions = id => {
        const cues = videos[id];
        document.getElementById('subtitlesIn').innerHTML = cues.map(line =>
          '<div id="s' + line.i + '" data-start="' + line.ts + '">' + line.t + '</div>').join('');
        window.captureData = {videoId: id, query: 'hello', lines: cues,
          matchIdx: cues.findIndex(line => line.t.includes('hello')), matchReason: 'exact'};
      };
      window.renderCaptions(selectedId);
      window.playNextVideo = (index, step) => {
        if (${asyncAdvance} && !window.advanceReady) {
          window.advanceReady = true;
          setTimeout(() => window.playNextVideo(index, step), 80);
          return;
        }
        window.advanceReady = false;
        const id = index + step === 0 ? '${firstId}' : '${secondId}';
        window.calls.push(['select', id]); window.selectedId = id;
        document.getElementById('player').src = 'https://www.youtube.com/embed/' + id + '?enablejsapi=1&start=' + (id === '${firstId}' ? ${start} : 8);
        setTimeout(() => window.renderCaptions(id), ${delay});
      };
      window.jtt = (_, time) => { window.currentTime = time; window.calls.push(['manual-seek', time]); };
      ${api ? `window.player = {
        getVideoData: () => ({video_id: window.selectedId}),
        loadVideoById: bounds => { window.currentTime = bounds.startSeconds; window.playerState = 1;
          window.calls.push(['bounded-load', window.selectedId, bounds.startSeconds, bounds.endSeconds]);
          window.calls.push(['play', window.selectedId]); },
        seekTo: time => { window.currentTime = time; window.calls.push(['seek', window.selectedId, time]); },
        playVideo: () => { window.playerState = 1; window.calls.push(['play', window.selectedId]); },
        pauseVideo: () => { window.playerState = 2; window.calls.push(['pause', window.selectedId]); },
        getCurrentTime: () => window.currentTime,
        getPlayerState: () => window.playerState
      };` : ''}
    </script>`;
}
const iframeHtml = `<!doctype html><script>
  window.commands = []; window.mediaTime = 0;
  window.send = info => parent.postMessage(JSON.stringify({event: 'infoDelivery', info}), 'https://filmot.com');
  window.addEventListener('message', event => {
    const data = JSON.parse(event.data);
    if (data.event !== 'command') return;
    window.commands.push(data);
    if (data.func === 'seekTo') { window.mediaTime = data.args[0]; window.send({currentTime: mediaTime}); }
    if (data.func === 'playVideo') window.send({currentTime: mediaTime, playerState: 1});
    if (data.func === 'loadVideoById') { window.mediaTime = data.args[0].startSeconds; window.send({currentTime: mediaTime, playerState: 1}); }
  });
</script>`;
// Real media-clock coverage: generate a small silent WAV without a fixture
// download or ffmpeg dependency. Its cross-origin player uses the same API
// command/event transport, while HTMLMediaElement advances time by itself.
const silentWav = Buffer.alloc(44 + 8000 * 30 * 2);
silentWav.write('RIFF', 0); silentWav.writeUInt32LE(silentWav.length - 8, 4);
silentWav.write('WAVEfmt ', 8); silentWav.writeUInt32LE(16, 16);
silentWav.writeUInt16LE(1, 20); silentWav.writeUInt16LE(1, 22);
silentWav.writeUInt32LE(8000, 24); silentWav.writeUInt32LE(16000, 28);
silentWav.writeUInt16LE(2, 32); silentWav.writeUInt16LE(16, 34);
silentWav.write('data', 36); silentWav.writeUInt32LE(silentWav.length - 44, 40);
const mediaIframeHtml = `<!doctype html><audio id="media" muted preload="auto" src="/context-test.wav"></audio><script>
  const media = document.getElementById('media');
  media.muted = true;
  let end = null, loading = 0;
  function post(event, info) { parent.postMessage(JSON.stringify({event, info}), 'https://filmot.com'); }
  window.addEventListener('message', async event => {
    let data; try { data = JSON.parse(event.data); } catch (_) { return; }
    if (data.event !== 'command') return;
    if (data.func === 'pauseVideo') media.pause();
    if (data.func !== 'loadVideoById') return;
    const request = ++loading, bounds = data.args[0];
    if (!media.readyState) await new Promise(resolve => media.addEventListener('loadedmetadata', resolve, {once:true}));
    if (request !== loading) return;
    end = bounds.endSeconds;
    media.currentTime = bounds.startSeconds;
    media.playbackRate = 16;
    await media.play();
    post('infoDelivery', {currentTime: media.currentTime, playerState: 1});
  });
  setInterval(() => {
    if (media.paused) return;
    if (end !== null && media.currentTime >= end) {
      const actualTime = media.currentTime;
      media.pause(); end = null;
      post('mediaEnded', {id: location.pathname.split('/').pop(), actualTime});
      // Reproduce the terminal event with a reset clock, without manually
      // advancing any timestamp in the parent test.
      post('infoDelivery', {currentTime: 0, playerState: 0});
      post('onStateChange', 0);
    } else post('infoDelivery', {currentTime: media.currentTime, playerState: 1});
  }, 30);
</script>`;
let browser;
before(async () => {
  browser = await chromium.launch({
    executablePath: process.env.CUPITOR_CHROME_PATH || process.env.CHROME_BIN || '/usr/bin/google-chrome',
    // Match the Android WebView's setMediaPlaybackRequiresUserGesture(false).
    headless: true, args: ['--no-sandbox', '--autoplay-policy=no-user-gesture-required'],
  });
});
after(async () => { await browser?.close(); });
async function fixture(options, run) {
  const page = await browser.newPage();
  try {
    await page.route('**/*', route => route.fulfill({contentType: 'text/html',
      body: new URL(route.request().url()).hostname === 'www.youtube.com' ? iframeHtml : html(options)}));
    await page.goto('https://filmot.com/search/hello/1');
    await run(page);
  } finally { await page.close(); }
}
async function start(page, before = 1, after = 1, session = 1) {
  return JSON.parse(await page.evaluate(`(function() {
    var options = ${JSON.stringify({before, after, session})};
    function readCapture() { return ${captureScript} }
    ${script}
  })()`));
}
const waitForPlay = (page, id) => page.waitForFunction(id => window.calls.some(c => c[0] === 'play' && c[1] === id), id);
const reports = page => page.evaluate(() => window.messages.filter(m => m.action === 'contextPlayback'));

test('plays timestamp-bounded context in sequence, waits for fresh captions, and skips hidden channels', () => fixture({delay: 600}, async page => {
  assert.equal((await start(page)).started, true);
  await waitForPlay(page, firstId);
  assert.deepEqual((await reports(page)).filter(m => m.state === 'playing').map(m => [m.start, m.end]), [[4, 21]]);
  await page.waitForTimeout(300);
  assert.equal(await page.evaluate(() => window.selectedId), firstId, 'wall time cannot finish a paused/stalled clip');
  await page.evaluate(() => { window.currentTime = 20.99; });
  await page.waitForTimeout(150);
  assert.equal(await page.evaluate(() => window.selectedId), firstId);
  await page.evaluate(() => {
    window.currentTime = 21;
    window.playNextVideo(0, 1); // Filmot also tries to advance when a video ends.
  });
  await page.waitForFunction(id => window.selectedId === id, secondId);
  await page.waitForTimeout(200);
  assert.equal(await page.evaluate(id => window.calls.some(c => c[0] === 'play' && c[1] === id), secondId), false);
  await waitForPlay(page, secondId);
  assert.deepEqual((await reports(page)).filter(m => m.state === 'playing').map(m => [m.start, m.end]), [[4, 21], [1, 25]]);
  assert.deepEqual(await page.evaluate(() => window.calls.filter(c => c[0] === 'bounded-load')),
    [['bounded-load', firstId, 4, 21], ['bounded-load', secondId, 1, 25]]);
  await page.waitForTimeout(160); // Observe the seek before reaching its end.
  await page.evaluate(() => { window.currentTime = 25; });
  await page.waitForFunction(() => window.messages.some(m => m.state === 'done'));
  assert.equal(await page.evaluate(() => window.playerState), 2);
  assert.deepEqual(await page.evaluate(() => window.calls.filter(c => c[0] === 'select')), [['select', secondId]]);
}));

test('zero context plays only the match, and Stop prevents automatic advancement', () => fixture({}, async page => {
  await start(page, 0, 0);
  await waitForPlay(page, firstId);
  assert.deepEqual((await reports(page)).find(m => m.state === 'playing').start, 10);
  assert.deepEqual((await reports(page)).find(m => m.state === 'playing').end, 15);
  await page.evaluate(() => window.__cupitorFilmotContextPlayback.stop());
  await page.evaluate(() => { window.currentTime = 99; });
  await page.waitForTimeout(300);
  assert.equal(await page.evaluate(() => window.selectedId), firstId);
  assert.equal(await page.evaluate(() => window.playerState), 2);
  assert.equal((await reports(page)).at(-1).state, 'stopped');
  await page.evaluate(() => window.playNextVideo(0, 1));
  assert.equal(await page.evaluate(() => window.selectedId), secondId, 'Stop restores normal Filmot navigation');
}));

test('advances after an ended event even when YouTube resets its reported time', () => fixture({}, async page => {
  await start(page);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(160);
  await page.evaluate(() => { window.currentTime = 0; window.playerState = 0; });
  await page.waitForFunction(id => window.calls.some(c => c[0] === 'play' && c[1] === id), secondId, {timeout: 2000});
}));

test('allows Filmot to finish an asynchronous next-video transition', () => fixture({asyncAdvance: true}, async page => {
  await start(page);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(160);
  await page.evaluate(() => { window.currentTime = 21; });
  await page.waitForFunction(id => window.calls.some(c => c[0] === 'play' && c[1] === id), secondId, {timeout: 2000});
}));

test('recovers when Filmot\'s next button leaves the previous video selected', () => fixture({}, async page => {
  await page.evaluate(() => { document.getElementById('nextVideoButton').onclick = () => {}; });
  await start(page);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(160);
  await page.evaluate(() => { window.currentTime = 21; });
  await page.waitForFunction(id => window.calls.some(c => c[0] === 'play' && c[1] === id), secondId, {timeout: 3000});
}));

test('advances when a short bounded clip starts and ends between polling ticks', () => fixture({}, async page => {
  await page.evaluate(() => {
    window.stateListeners = new Set();
    window.player.addEventListener = (name, callback) => {
      if (typeof callback !== 'string') throw new TypeError('The YouTube API requires a global callback name');
      if (name === 'onStateChange') window.stateListeners.add(callback);
    };
    window.player.removeEventListener = (_, callback) => window.stateListeners.delete(callback);
    const load = window.player.loadVideoById;
    window.player.loadVideoById = bounds => {
      load(bounds);
      window.stateListeners.forEach(callback => window[callback]({data: 1}));
      window.currentTime = 0; window.playerState = 0;
      window.stateListeners.forEach(callback => window[callback]({data: 0}));
    };
  });
  await start(page);
  await page.waitForFunction(() => window.messages.some(m => m.state === 'done'), null, {timeout: 2500});
  assert.equal(await page.evaluate(() => window.stateListeners.size), 0, 'the final player listener is removed');
  assert.equal(await page.evaluate(() => Object.keys(window).filter(key => key.startsWith('__cupitorFilmotContextState_')).length), 0);
}));

test('accepts newly loaded but identical captions in another video', () => fixture({second: firstLines}, async page => {
  await start(page);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(160);
  await page.evaluate(() => { window.currentTime = 21; });
  await waitForPlay(page, secondId);
  const second = (await reports(page)).filter(m => m.state === 'playing').at(-1);
  assert.deepEqual([second.start, second.end], [4, 21]);
}));

test('waits for a delayed seek instead of treating the old playhead as the clip end', () => fixture({}, async page => {
  await page.evaluate(() => {
    delete window.player.loadVideoById;
    window.currentTime = 100;
    window.player.seekTo = time => {
      window.calls.push(['seek', window.selectedId, time]);
      setTimeout(() => { window.currentTime = time; }, 350);
    };
  });
  await start(page);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(200);
  assert.equal(await page.evaluate(() => window.selectedId), firstId);
  await page.waitForFunction(() => window.currentTime === 4);
  assert.equal(await page.evaluate(() => window.selectedId), firstId);
}));

test('accepts a preceding YouTube keyframe without repeatedly seeking', () => fixture({}, async page => {
  await page.evaluate(() => {
    delete window.player.loadVideoById;
    window.player.seekTo = time => {
      window.currentTime = time - 2;
      window.calls.push(['seek', window.selectedId, time]);
    };
  });
  await start(page);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(800);
  assert.equal(await page.evaluate(() => window.calls.filter(c => c[0] === 'seek').length), 1);
}));

test('does not reintroduce a blocked video when every result is hidden', () => fixture({}, async page => {
  await page.evaluate(() => document.querySelectorAll('[id^="vcard_"]').forEach(card => card.classList.add('d-none')));
  assert.equal((await start(page)).started, false);
  assert.equal((await reports(page)).at(-1).state, 'error');
  assert.equal(await page.evaluate(() => window.calls.some(c => c[0] === 'play')), false);
  assert.equal(await page.evaluate(() => window.playerState), 2);
}));

test('clamps context at transcript edges and gives the last cue its capture tail', () => fixture({}, async page => {
  await start(page, 15, 15);
  await waitForPlay(page, firstId);
  const playing = (await reports(page)).find(m => m.state === 'playing');
  assert.deepEqual([playing.start, playing.end], [1, 24]);
}));

test('uses the selected occurrence when a video contains multiple matches', () => fixture({start: 50, lines: [
  ...firstLines.slice(0, 3), {i: 3, ts: 40, t: 'Later context'},
  {i: 4, ts: 50, t: 'hello again'}, {i: 5, ts: 60, t: 'After later match'},
  {i: 6, ts: 70, t: 'Next subject'},
]}, async page => {
  await start(page);
  await waitForPlay(page, firstId);
  const playing = (await reports(page)).find(m => m.state === 'playing');
  assert.deepEqual([playing.start, playing.end], [40, 70]);
}));

test('manual subtitle clicks stop the sequence and keep the requested manual seek', () => fixture({}, async page => {
  await start(page);
  await waitForPlay(page, firstId);
  await page.locator('#subtitle').click();
  assert.equal(await page.evaluate(() => window.currentTime), 10);
  await page.evaluate(() => { window.currentTime = 100; });
  await page.waitForTimeout(200);
  assert.equal(await page.evaluate(() => window.selectedId), firstId);
  assert.equal((await reports(page)).at(-1).state, 'stopped');
}));

test('replacement sessions cancel old timers and cannot advance twice', () => fixture({}, async page => {
  await start(page);
  await waitForPlay(page, firstId);
  await page.evaluate(() => { window.calls = []; });
  await start(page, 0, 0, 2);
  await waitForPlay(page, firstId);
  await page.waitForTimeout(160);
  await page.evaluate(() => { window.currentTime = 15; });
  await waitForPlay(page, secondId);
  assert.deepEqual(await page.evaluate(() => window.calls.filter(c => c[0] === 'select')), [['select', secondId]]);
}));

test('controls a real cross-origin embed through timestamp messages and rejects unrelated messages', () => fixture({api: false}, async page => {
  await start(page);
  await page.waitForFunction(() => window.messages.some(m => m.state === 'playing'));
  const frame = page.frames().find(f => f.url().includes('youtube.com/embed/'));
  await frame.waitForFunction(() => window.commands.some(c => c.func === 'loadVideoById'));
  assert.equal(await frame.evaluate(() => window.mediaTime), 4);
  assert.equal(await frame.evaluate(() => window.commands.find(c => c.func === 'loadVideoById').args[0].endSeconds), 21);
  assert.equal(new URL(frame.url()).searchParams.get('end'), '21');
  await page.evaluate(() => window.postMessage(JSON.stringify({event: 'infoDelivery', info: {currentTime: 500, playerState: 0}}), '*'));
  await page.waitForTimeout(250);
  assert.equal(await page.evaluate(() => window.selectedId), firstId);
  await frame.evaluate(() => window.send({currentTime: 21, playerState: 1}));
  await page.waitForFunction(id => window.selectedId === id, secondId);
}));

test('automatically plays two real media clips to completion through the iframe bridge', async () => {
  const page = await browser.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  try {
    await page.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.pathname === '/context-test.wav') return route.fulfill({contentType:'audio/wav', body:silentWav});
      return route.fulfill({contentType:'text/html', body:url.hostname === 'www.youtube.com'
        ? mediaIframeHtml : html({api:false, asyncAdvance:true})});
    });
    await page.goto('https://filmot.com/search/hello/1');
    await page.evaluate(() => {
      window.mediaClips = [];
      window.addEventListener('message', event => {
        let data; try { data = JSON.parse(event.data); } catch (_) { return; }
        if (data.event === 'mediaEnded') window.mediaClips.push(data.info);
      });
    });
    await start(page);
    try { await page.waitForFunction(() => window.messages.some(m => m.state === 'done'), null, {timeout:15000}); }
    catch (error) {
      console.error(await page.evaluate(() => ({messages:window.messages, calls:window.calls, mediaClips:window.mediaClips})), errors,
        await Promise.all(page.frames().map(async frame => ({url:frame.url(), media:await frame.evaluate(() => {
          const media = document.querySelector('audio');
          return media ? {time:media.currentTime,duration:media.duration,ready:media.readyState,paused:media.paused,error:media.error?.message} : null;
        }).catch(() => null)}))));
      throw error;
    }
    const clips = await page.evaluate(() => window.mediaClips);
    assert.deepEqual(clips.map(clip => clip.id), [firstId, secondId]);
    assert(clips[0].actualTime >= 21 && clips[1].actualTime >= 25);
  } finally { await page.close(); }
});
