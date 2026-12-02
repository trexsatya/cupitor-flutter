import 'filmot_capture.dart';

/// Reuse the current Filmot caption reader, including same-origin transcripts.
/// Playback stays in Filmot; no playlist or saved cards are created.
String filmotContextPlaybackJavaScript({
  required String captureScript,
  required int session,
  required int before,
  required int after,
}) => filmotLookupJavaScript('''
(function() {
  var options = {session: $session, before: ${before.clamp(0, 15)}, after: ${after.clamp(0, 15)}};
  function readCapture() { return $captureScript }
  $kFilmotContextPlaybackJs
})();
''');

const kFilmotContextPlaybackJs = r'''
  if (window.__cupitorFilmotContextPlayback) window.__cupitorFilmotContextPlayback.stop();
  var active = true, timer = null, frame = null, frameOrigin = null, messageWindow = null;
  var videoId = '', range = null, observedTime = null, observedState = null;
  var position = -1, played = 0, lastSignature = '', stableSignature = '', lastCaptionNode = null;
  var loadingSince = 0, seekSince = 0, lastSeekAt = 0, seekConfirmed = false;
  var phase = 'loading', playbackStarted = false, playbackEnded = false;
  var listenedPlayer = null, navigationRetried = false;
  var listenerOwner = null, listenerName = '__cupitorFilmotContextState_' + options.session;
  var internalClick = false;
  var originalAdvance = typeof window.playNextVideo === 'function' ? window.playNextVideo : null;
  function controlledAdvance() {
    // Filmot's own end/countdown callbacks must not race the context clip.
    // A real user click stops this session before the normal handler runs.
    if (!active || internalClick || phase === 'loading') return originalAdvance.apply(this, arguments);
  }
  if (originalAdvance) window.playNextVideo = controlledAdvance;
  function report(state, message) {
    try { FilmotBridge.postMessage(JSON.stringify({
      action: 'contextPlayback', session: options.session, state: state,
      message: message || '', index: position + 1, total: results.length,
      start: range && range.start, end: range && range.end
    })); } catch (_) {}
  }
  function playerDocument() {
    var docs = [document];
    for (var i = 0; i < docs.length; i++) {
      if (docs[i].querySelector('iframe#player')) return docs[i];
      var frames = docs[i].querySelectorAll('iframe, frame');
      for (var j = 0; j < frames.length; j++) {
        try {
          var doc = frames[j].contentDocument;
          if (doc && /(^|\.)filmot\.(com|org)$/.test(doc.location.hostname) && docs.indexOf(doc) < 0) docs.push(doc);
        } catch (_) {}
      }
    }
    return document;
  }
  function identity() {
    var el = playerDocument().querySelector('iframe#player');
    try {
      var url = new URL(el.src, location.href);
      if (!/(^|\.)youtube(?:-nocookie)?\.com$/.test(url.hostname)) return null;
      var match = url.pathname.match(/^\/embed\/([A-Za-z0-9_-]+)$/);
      return match ? {frame: el, id: match[1], url: url} : null;
    } catch (_) { return null; }
  }
  function apiPlayer() {
    try {
      var p = playerDocument().defaultView.player;
      if (!p || typeof p.seekTo !== 'function') return null;
      if (typeof p.getVideoData === 'function' && p.getVideoData().video_id !== videoId) return null;
      return p;
    } catch (_) { return null; }
  }
  function command(name, args) {
    try {
      var p = apiPlayer();
      if (p && typeof p[name] === 'function') { p[name].apply(p, args || []); return; }
      if (frame && frame.contentWindow && frameOrigin) frame.contentWindow.postMessage(
        JSON.stringify({event: 'command', func: name, args: args || []}), frameOrigin);
    } catch (_) {}
  }
  function stop(state, message, pause) {
    if (!active) return;
    active = false;
    clearTimeout(timer);
    detachPlayerState();
    if (window.playNextVideo === controlledAdvance) window.playNextVideo = originalAdvance;
    var current = identity();
    if (pause !== false && current && current.id === videoId && current.frame === frame) command('pauseVideo');
    window.removeEventListener('message', onMessage);
    if (messageWindow && messageWindow !== window) messageWindow.removeEventListener('message', onMessage);
    window.removeEventListener('beforeunload', onUnload);
    document.removeEventListener('click', onManualClick, true);
    ['mouseover', 'mouseenter', 'pointerover', 'pointerenter'].forEach(function(type) {
      window.removeEventListener(type, blockHover, true);
    });
    report(state || 'stopped', message);
  }
  function onUnload() { stop('stopped', '', false); }
  function onManualClick(event) {
    if (event.isTrusted && !internalClick && event.target.closest && event.target.closest(
      '[id^="vcard_"], #nextVideoButton, #prevVideoButton, a[href*="jtt"], [onclick*="jtt"]')) {
      stop('stopped', '', false);
    }
  }
  function blockHover(event) {
    if (event.target.closest && event.target.closest('[id^="vcard_"]')) event.stopImmediatePropagation();
  }
  function onMessage(event) {
    if (!active || !frame || event.source !== frame.contentWindow || event.origin !== frameOrigin) return;
    var data = event.data;
    try { if (typeof data === 'string') data = JSON.parse(data); } catch (_) { return; }
    if (!data || typeof data !== 'object') return;
    if (data.event === 'infoDelivery' && data.info) {
      if (Number.isFinite(data.info.currentTime)) observedTime = data.info.currentTime;
      recordPlayerState(data.info.playerState);
    }
    if (data.event === 'onStateChange') recordPlayerState(data.info);
  }
  function recordPlayerState(state) {
    if (!Number.isFinite(state)) return;
    observedState = state;
    if (phase !== 'playing' || !lastSeekAt) return;
    if (state === 1) playbackStarted = true;
    // Ended is terminal even if the last time sample is missing or YouTube
    // resets it to zero. A prior playing event filters stale load-time ends.
    if (state === 0 && playbackStarted) playbackEnded = true;
  }
  function onPlayerState(event) {
    if (!active || phase !== 'playing') return;
    var current = identity();
    if (!current || current.frame !== frame || current.id !== videoId) return;
    recordPlayerState(typeof event === 'number' ? event : event && event.data);
  }
  function detachPlayerState() {
    var previous = listenedPlayer;
    listenedPlayer = null;
    try { if (previous && typeof previous.removeEventListener === 'function') previous.removeEventListener('onStateChange', listenerName); } catch (_) {}
    try { if (listenerOwner && listenerOwner[listenerName] === onPlayerState) delete listenerOwner[listenerName]; } catch (_) {}
    listenerOwner = null;
  }
  function listenToPlayer(p) {
    if (!p || p === listenedPlayer || typeof p.addEventListener !== 'function') return;
    detachPlayerState();
    // The documented IFrame API accepts a global function name here, not
    // the callback form used by DOM EventTarget.addEventListener.
    try {
      listenerOwner = playerDocument().defaultView;
      listenerOwner[listenerName] = onPlayerState;
      p.addEventListener('onStateChange', listenerName);
      listenedPlayer = p;
    } catch (_) { detachPlayerState(); }
  }
  function schedule(fn) { if (active) timer = setTimeout(fn, 120); }
  function visible(card) { return !card.hidden && !card.classList.contains('d-none') && getComputedStyle(card).display !== 'none'; }
  var cards = document.querySelectorAll('[id^="vcard_"]');
  var results = Array.prototype.filter.call(cards, visible).map(function(card) {
    var index = card.className.match(/(?:^|\s)vcard(\d+)(?:\s|$)/);
    return {id: card.id.slice(6), card: card, index: index ? Number(index[1]) : null};
  });
  var initial = identity();
  if (initial) { videoId = initial.id; frame = initial.frame; frameOrigin = initial.url.origin; }
  if (!cards.length && initial) results = [{id: initial.id, card: null, index: null}];
  var initialIndex = initial ? results.findIndex(function(result) { return result.id === initial.id; }) : -1;
  if (initialIndex > 0) results = results.slice(initialIndex);
  window.__cupitorFilmotContextPlayback = {stop: function() { stop('stopped'); }};
  window.addEventListener('message', onMessage);
  window.addEventListener('beforeunload', onUnload);
  document.addEventListener('click', onManualClick, true);
  ['mouseover', 'mouseenter', 'pointerover', 'pointerenter'].forEach(function(type) {
    window.addEventListener(type, blockHover, true);
  });
  function snapshot() {
    try {
      var value = readCapture();
      return typeof value === 'string' ? JSON.parse(value) : value;
    } catch (_) { return null; }
  }
  function signature(data) { return JSON.stringify(data && data.lines); }
  function captionNode() {
    var panel = playerDocument().querySelector('#subtitlesIn, .scroll-subtitles') ||
      document.querySelector('#subtitlesIn, .scroll-subtitles');
    return panel && panel.firstElementChild;
  }
  function contextRange(data, current) {
    var lines = data.lines;
    if (!Array.isArray(lines) || !lines.length) return null;
    var match = data.matchIdx;
    if (!Number.isInteger(match) || match < 0 || match >= lines.length ||
        data.matchReason === 'firstNonEmpty' || data.matchReason === 'no-query') return null;
    // A video can contain the word several times. Prefer the match nearest
    // the timestamp Filmot selected, rather than always replaying its first hit.
    var hint = Number(current.url.searchParams.get('start'));
    var query = (data.query || '').toLocaleLowerCase();
    if (current.url.searchParams.has('start') && Number.isFinite(hint) && query) {
      var bestDistance = Infinity;
      lines.forEach(function(line, index) {
        if ((line.t || '').toLocaleLowerCase().indexOf(query) < 0) return;
        var distance = Math.abs(line.ts - hint);
        if (distance < bestDistance) { bestDistance = distance; match = index; }
      });
    }
    var first = Math.max(0, match - options.before);
    var last = Math.min(lines.length - 1, match + options.after);
    var start = Number(lines[first].ts);
    // The following cue marks the end of the final included line. This is
    // the same 3-second final-cue fallback used by subtitle capture.
    var end = last + 1 < lines.length ? Number(lines[last + 1].ts) : Number(lines[last].ts) + 3;
    if (!Number.isFinite(start) || !Number.isFinite(end) || start < 0 || end <= start) return null;
    return {start: start, end: end};
  }
  function selectResult(result, direct) {
    internalClick = true;
    try {
      // Filmot's button owns the current result index and skip rules. Prefer
      // its actual handler to reconstructing those arguments ourselves.
      var next = playerDocument().getElementById('nextVideoButton') || document.getElementById('nextVideoButton');
      if (!direct && position > 0 && next && !next.disabled && !next.classList.contains('d-none')) { next.click(); return true; }
      if (result.index !== null && typeof window.playNextVideo === 'function') {
        window.playNextVideo(result.index - 1, 1);
        return true;
      }
      if (position > 0 && next && !next.classList.contains('d-none')) { next.click(); return true; }
      var thumb = result.card && result.card.querySelector('img[id^="thumb"], [id^="vlink"] img');
      if (thumb) { thumb.click(); return true; }
    } catch (_) {} finally { internalClick = false; }
    return false;
  }
  function next() {
    if (!active) return;
    phase = 'loading';
    detachPlayerState();
    playbackStarted = playbackEnded = false;
    navigationRetried = false;
    command('pauseVideo');
    var old = snapshot();
    lastSignature = signature(old);
    lastCaptionNode = captionNode();
    position++;
    while (position < results.length && results[position].card && !visible(results[position].card)) position++;
    if (position >= results.length) {
      stop(played ? 'done' : 'error', played ? 'Finished playing Filmot results with context.' : 'No playable matches with timed context were found.');
      return;
    }
    range = null;
    observedTime = observedState = null;
    stableSignature = '';
    loadingSince = Date.now();
    var current = identity();
    var alreadySelected = current && current.id === results[position].id;
    if (alreadySelected) lastSignature = '';
    else if (!selectResult(results[position])) { stop('error', 'Select a Filmot video, then try Play with context again.'); return; }
    report('loading', 'Loading result ' + (position + 1) + ' of ' + results.length + '…');
    schedule(waitForCaptions);
  }
  function waitForCaptions() {
    if (!active) return;
    var current = identity();
    if (current && current.id === results[position].id) {
      videoId = current.id; frame = current.frame; frameOrigin = current.url.origin;
      var owner = frame.ownerDocument.defaultView;
      if (messageWindow !== owner) {
        if (messageWindow && messageWindow !== window) messageWindow.removeEventListener('message', onMessage);
        messageWindow = owner;
        if (owner !== window) owner.addEventListener('message', onMessage);
      }
      command('pauseVideo');
      var data = snapshot();
      var key = signature(data);
      // The iframe often changes before the previous video's captions are
      // replaced. Require fresh, stable rows belonging to the selected video.
      var fresh = key !== lastSignature || (captionNode() && captionNode() !== lastCaptionNode);
      if (data && data.videoId === videoId && data.lines && data.lines.length && fresh) {
        if (key === stableSignature) {
          range = contextRange(data, current);
          if (!range) { next(); return; }
          var p = apiPlayer();
          if (!p) {
            // Enable the standard YouTube command/event channel when Filmot
            // hasn't exposed a YT.Player object. The embed also has a native
            // end bound while the command/event channel initializes.
            current.url.searchParams.set('enablejsapi', '1');
            current.url.searchParams.set('autoplay', '1');
            current.url.searchParams.set('start', String(Math.floor(range.start)));
            current.url.searchParams.set('end', String(Math.ceil(range.end)));
            if (frame.src !== current.url.href) frame.src = current.url.href;
          }
          observedTime = observedState = null;
          seekConfirmed = false; seekSince = Date.now(); lastSeekAt = 0;
          phase = 'playing';
          listenToPlayer(p);
          report('playing', 'Playing result ' + (position + 1) + ' of ' + results.length + ' with context');
          schedule(playTick);
          return;
        }
        stableSignature = key;
      }
    }
    if ((!current || current.id !== results[position].id) && !navigationRetried && Date.now() - loadingSince > 1000) {
      navigationRetried = true;
      selectResult(results[position], true);
    }
    if (Date.now() - loadingSince > 15000) { next(); return; }
    schedule(waitForCaptions);
  }
  function playTick() {
    if (!active) return;
    if (results[position].card && !visible(results[position].card)) { next(); return; }
    var current = identity();
    if (!current || current.id !== videoId || current.frame !== frame) { stop('stopped', '', false); return; }
    try { if (typeof window.stopDownTimer === 'function') window.stopDownTimer(); } catch (_) {}
    var p = apiPlayer(), time = observedTime, state = observedState;
    listenToPlayer(p);
    try {
      if (p && typeof p.getCurrentTime === 'function') time = p.getCurrentTime();
      if (p && typeof p.getPlayerState === 'function') state = p.getPlayerState();
    } catch (_) {}
    recordPlayerState(state);
    if (playbackEnded) { played++; next(); return; }
    if (!seekConfirmed) {
      // YouTube may land on the preceding keyframe (about two seconds
      // early). Repeatedly seeking that legitimate position would never let
      // playback settle. Still reject an old playhead beyond this clip.
      if (lastSeekAt && Number.isFinite(time) && time >= Math.max(0, range.start - 2.5) && time <= Math.min(range.end, range.start + 2)) {
        seekConfirmed = true;
      } else {
        if (Date.now() - seekSince > 20000) { stop('error', 'Video did not start at the context timestamp. Tap Play in the video and try again.'); return; }
        // A ready YT.Player accepts the request once. Reloading it while it
        // buffers can keep resetting startup on a slow connection. Only
        // retry an iframe transport that has not delivered any time sample.
        if (!lastSeekAt || (!p && observedTime === null && Date.now() - lastSeekAt > 1500)) {
          lastSeekAt = Date.now();
          if (!p && frame.contentWindow) {
            frame.contentWindow.postMessage(JSON.stringify({event: 'listening', id: 'cupitor-context', channel: 'widget'}), frameOrigin);
            command('addEventListener', ['onStateChange']);
          }
          if (!p || typeof p.loadVideoById === 'function') {
            // The official object form preserves a fractional end boundary
            // inside YouTube itself, even if polling is throttled/minimized.
            command('loadVideoById', [{videoId: videoId, startSeconds: range.start, endSeconds: range.end}]);
          } else {
            command('seekTo', [range.start, true]);
            command('playVideo');
          }
        }
        schedule(playTick); return;
      }
    }
    if (Number.isFinite(time) && (time >= range.end || (state === 0 && time >= range.start))) {
      played++;
      next(); return;
    }
    schedule(playTick);
  }
  next();
  return JSON.stringify({started: active});
''';
