// The browser-tab media script (lib/tab_media.dart): it reports whether a tab
// has audible media and whether it is playing, and runs the tab chip's and the
// headphone keys' play / pause / seek commands.
//
// Runs the real scripts read out of the Dart files, against a small fake DOM,
// so it needs nothing beyond Node:
//
//   node --test test/js/tab_media.test.mjs
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

function dartConst(file, name) {
  const source = readFileSync(new URL(`../../lib/${file}`, import.meta.url), 'utf8');
  const m = source.match(new RegExp(`const String ${name} = '''([\\s\\S]*?)''';`));
  if (!m) throw new Error(`${name} not found in ${file}`);
  return m[1];
}

const FINDER = dartConst('lookup_video_hold.dart', 'kPageMediaElementsJs');
const TARGET = dartConst('tab_media.dart', '_targetJs');
const fill = (js) => js.replace('$kPageMediaElementsJs', FINDER).replace('$_targetJs', TARGET);
const REPORTER = fill(dartConst('tab_media.dart', 'kTabMediaReporterJs'));
const COMMAND = fill(dartConst('tab_media.dart', 'kTabMediaCommandJs'));
const SEEK = fill(dartConst('tab_media.dart', 'kTabMediaSeekJs'));
for (const js of [REPORTER, COMMAND, SEEK]) {
  assert.ok(!js.includes('$'), 'unfilled Dart interpolation');
}

// A window with capture listeners, a document that answers the two selectors
// the scripts use, and media elements that fire their events into that window.
function fakeWindow(title = 'Page') {
  const listeners = {};
  const media = [];
  const frames = [];
  const window = {
    addEventListener(type, fn) { (listeners[type] ||= []).push(fn); },
    setInterval() { return 0; },
  };
  window.document = {
    title,
    querySelectorAll(sel) {
      if (sel.includes('iframe')) return frames.slice();
      return media.filter((m) => m.isConnected);
    },
  };
  const fire = (target, type) => (listeners[type] || []).forEach((fn) => fn({type, target}));
  return {window, media, frames, fire};
}

function page() {
  const top = fakeWindow('Lyssna på svenska');
  const messages = [];
  top.window.TabMedia = {postMessage: (m) => messages.push(JSON.parse(m))};
  const context = vm.createContext({window: top.window, document: top.window.document});
  const run = (js) => vm.runInContext(js, context);
  function addMedia(win, opts = {}) {
    const el = {
      tagName: 'VIDEO', paused: true, ended: false, muted: false, volume: 1,
      currentTime: 0, duration: 100, isConnected: true, ...opts,
      play() { this.paused = false; win.fire(this, 'play'); win.fire(this, 'playing'); return Promise.resolve(); },
      pause() { this.paused = true; win.fire(this, 'pause'); },
      mute() { this.muted = true; win.fire(this, 'volumechange'); },
    };
    win.media.push(el);
    return el;
  }
  function addFrame({crossOrigin = false} = {}) {
    const child = fakeWindow('frame');
    const frame = crossOrigin
      ? {get contentDocument() { throw new Error('cross-origin'); }, get contentWindow() { throw new Error('cross-origin'); }}
      : {contentDocument: child.window.document, contentWindow: child.window};
    top.frames.push(frame);
    return child;
  }
  return {
    top, messages, run, addMedia, addFrame,
    last: () => messages[messages.length - 1],
    install: () => run(REPORTER),
    command: (name) => run(COMMAND.replace('__CUP_COMMAND__', name)),
    seek: (s) => run(SEEK.replace('__CUP_SECONDS__', String(s))),
  };
}

test('reports an audible play then a pause', () => {
  const p = page();
  const v = p.addMedia(p.top);
  p.install();
  v.play();
  assert.deepEqual(p.last(), {hasMedia: true, playing: true, title: 'Lyssna på svenska'});
  v.pause();
  assert.deepEqual(p.last(), {hasMedia: true, playing: false, title: 'Lyssna på svenska'});
});

test('muted autoplay is not media', () => {
  const p = page();
  const v = p.addMedia(p.top, {muted: true});
  p.install();
  v.play();
  const last = p.last() || {hasMedia: false, playing: false};
  assert.equal(last.hasMedia, false);
  assert.equal(last.playing, false);
});

test('media muted by the user still counts', () => {
  const p = page();
  const v = p.addMedia(p.top);
  p.install();
  v.play();
  v.mute();
  assert.equal(p.last().hasMedia, true);
  assert.equal(p.last().playing, true);
});

test('media in a same-site iframe is reported', () => {
  const p = page();
  const frame = p.addFrame();
  const v = p.addMedia(frame);
  p.addFrame({crossOrigin: true});
  p.install();
  p.run('window.__cupTabMedia.scan()');
  v.play();
  assert.equal(p.last().hasMedia, true);
  assert.equal(p.last().playing, true);
});

test('toggle pauses the last audible element and plays it again', () => {
  const p = page();
  const first = p.addMedia(p.top);
  const second = p.addMedia(p.top);
  p.install();
  second.play();
  p.command('toggle');
  assert.equal(second.paused, true);
  assert.equal(first.paused, true);
  p.command('toggle');
  assert.equal(second.paused, false);
  assert.equal(first.paused, true);
});

test('seek -10 clamps at 0 and +10 clamps at duration', () => {
  const p = page();
  const v = p.addMedia(p.top, {currentTime: 4, duration: 30});
  p.install();
  v.play();
  p.seek(-10);
  assert.equal(v.currentTime, 0);
  v.currentTime = 25;
  p.seek(10);
  assert.equal(v.currentTime, 30);
  v.currentTime = 15;
  p.seek(-10);
  assert.equal(v.currentTime, 5);
});

test('play clears __cupLookupHeld and sets __cupTabUserActed', () => {
  const p = page();
  const v = p.addMedia(p.top);
  v.__cupLookupHeld = true;
  p.install();
  p.command('play');
  assert.equal(v.paused, false);
  assert.equal(v.__cupLookupHeld, false);
  assert.equal(p.top.window.__cupTabUserActed, true);
});

test('no media: commands do nothing and throw nothing', () => {
  const p = page();
  p.install();
  p.command('toggle');
  p.command('pause');
  p.seek(-10);
  assert.equal(p.messages.length, 0);
});

test('installing twice keeps one set of listeners', () => {
  const p = page();
  const v = p.addMedia(p.top);
  p.install();
  p.install();
  v.play();
  assert.equal(p.messages.length, 1);
});

// A restored page waits for the user before playing. Android's web view rule
// holds ordinary pages, but a page that IS an audio or video file plays on load
// regardless; kQuietMediaFileJs pauses it until the user acts.
const QUIET = dartConst('tab_media.dart', 'kQuietMediaFileJs');
const WAKE = dartConst('tab_media.dart', 'kWakeMediaFileJs');

function mediaFilePage(contentType) {
  const win = fakeWindow('mov_bbb.mp4');
  win.window.document.contentType = contentType;
  const navigator = {userActivation: {isActive: false}};
  const context = vm.createContext({window: win.window, document: win.window.document, navigator});
  const run = (js) => vm.runInContext(js, context);
  const el = {
    tagName: 'VIDEO', paused: true, ended: false, muted: false, volume: 1, isConnected: true,
    play() { this.paused = false; win.fire(this, 'play'); },
    pause() { this.paused = true; win.fire(this, 'pause'); },
  };
  win.media.push(el);
  return {run, el, navigator};
}

test('a video file that starts by itself is paused', () => {
  const p = mediaFilePage('video/mp4');
  p.run(QUIET);
  p.el.play();
  assert.equal(p.el.paused, true);
});

test('an audio file playing before the script arrives is paused', () => {
  const p = mediaFilePage('audio/mpeg');
  p.el.play();
  p.run(QUIET);
  assert.equal(p.el.paused, true);
});

test('a play the user starts on the page plays and ends the hold', () => {
  const p = mediaFilePage('video/mp4');
  p.run(QUIET);
  p.navigator.userActivation.isActive = true;
  p.el.play();
  assert.equal(p.el.paused, false);
  p.el.pause();
  p.navigator.userActivation.isActive = false;
  p.el.play();
  assert.equal(p.el.paused, false);
});

test('after the wake script, a media file plays', () => {
  const p = mediaFilePage('video/mp4');
  p.run(QUIET);
  p.run(WAKE);
  p.el.play();
  assert.equal(p.el.paused, false);
});

test('an ordinary page is left alone', () => {
  const p = mediaFilePage('text/html');
  p.run(QUIET);
  p.el.play();
  assert.equal(p.el.paused, false);
});

test('running the hold again does not bring back a hold the user ended', () => {
  const p = mediaFilePage('video/mp4');
  p.run(QUIET);
  p.navigator.userActivation.isActive = true;
  p.el.play();
  p.navigator.userActivation.isActive = false;
  p.run(QUIET);
  assert.equal(p.el.paused, false);
});
