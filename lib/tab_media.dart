/// Media in a browser tab: what the page reports, and the commands the tab
/// chip and the headphone keys send it.
///
/// [kTabMediaReporterJs] runs in every tab page. It posts
/// `{hasMedia, playing, title}` over the [kTabMediaChannel] JavaScript channel
/// whenever that changes. Only audible media counts: a muted autoplay loop, a
/// muted ad or a feed preview is not media, but a video the user muted after
/// hearing it still is.
///
/// Page scripts can read:
///   * `window.__cupTabMediaLast`, the element that last played audibly, which
///     the commands act on;
///   * `window.__cupTabUserActed`, set when a command starts playback.
library;

import 'dart:convert';

import 'lookup_video_hold.dart' show kPageMediaElementsJs;

const String kTabMediaChannel = 'TabMedia';

/// Installs once per page. Media events don't bubble, so the listeners sit in
/// the capture phase on the page's window and on each same-site frame's
/// window; frames are re-checked as they appear.
const String kTabMediaReporterJs = '''
(function () {
  if (window.__cupTabMedia) return;
  $kPageMediaElementsJs
  var sent = '';
  function audible(el) {
    return !el.muted && (el.volume === undefined || el.volume > 0);
  }
  function counts(el) {
    return el.__cupWasAudible || (!el.paused && audible(el));
  }
  function report() {
    var media = __cupLookupVideos().filter(counts);
    var state = {
      hasMedia: media.length > 0,
      playing: media.some(function (el) { return !el.paused && !el.ended; }),
      title: String(document.title || '')
    };
    var json = JSON.stringify(state);
    if (json === sent) return;
    // Nothing to say until something has been media at least once.
    if (!sent && !state.hasMedia) return;
    sent = json;
    try { window.TabMedia.postMessage(json); } catch (e) {}
  }
  function onMedia(event) {
    var el = event.target;
    if (!el || (el.tagName !== 'VIDEO' && el.tagName !== 'AUDIO')) return;
    if (event.type === 'emptied') {
      el.__cupWasAudible = false;
    } else if (!el.paused && audible(el)) {
      el.__cupWasAudible = true;
      window.__cupTabMediaLast = el;
    }
    report();
  }
  var types = ['play', 'playing', 'pause', 'ended', 'emptied', 'volumechange'];
  function listen(win) {
    if (!win || win.__cupTabMediaListening) return;
    win.__cupTabMediaListening = true;
    for (var i = 0; i < types.length; i++) win.addEventListener(types[i], onMedia, true);
  }
  function scan() {
    listen(window);
    var frames = document.querySelectorAll('iframe');
    for (var i = 0; i < frames.length; i++) {
      try {
        if (frames[i].contentDocument) listen(frames[i].contentWindow);
      } catch (e) {}
    }
  }
  window.__cupTabMedia = { scan: scan, report: report };
  scan();
  try {
    if (typeof MutationObserver === 'function') {
      new MutationObserver(scan).observe(document, { childList: true, subtree: true });
    }
  } catch (e) {}
  window.setInterval(scan, 2000);
  report();
})()
''';

/// Run in a restored page that must wait for the user before playing. The
/// Android web view's "wait for a tap" rule holds ordinary pages, but a page
/// that is itself an audio or video file plays on load regardless, so this
/// pauses such a page's playback until the user starts it on the page or the
/// app runs [kWakeMediaFileJs]. Does nothing on any other page, and safe to
/// run more than once.
const String kQuietMediaFileJs = '''
(function () {
  var type = String(document.contentType || '');
  if (type.indexOf('audio/') !== 0 && type.indexOf('video/') !== 0) return;
  function hold(el) {
    if (!window.__cupQuietMediaFile || !el || !el.pause) return;
    // A play the user starts on the page is theirs, and ends the hold.
    if (navigator.userActivation && navigator.userActivation.isActive) {
      window.__cupQuietMediaFile = false;
      return;
    }
    try { el.pause(); } catch (e) {}
  }
  // A later run (as the load finishes) only catches a play the first run was
  // too late for; it never brings back a hold that has ended.
  if (window.__cupQuietMediaFile === undefined) {
    window.__cupQuietMediaFile = true;
    window.addEventListener('play', function (event) { hold(event.target); }, true);
  }
  var all = document.querySelectorAll('video,audio');
  for (var i = 0; i < all.length; i++) if (!all[i].paused) hold(all[i]);
})()
''';

/// Ends [kQuietMediaFileJs]'s hold: the user acted in the tab.
const String kWakeMediaFileJs = '''window.__cupQuietMediaFile = false;''';

/// Picks the element that last played audibly, else the first media element.
const String _targetJs = '''
  var list = __cupLookupVideos();
  var last = window.__cupTabMediaLast;
  var el = last && list.indexOf(last) >= 0 ? last : list[0];
''';

/// `__CUP_COMMAND__` is `toggle`, `play` or `pause`; see [tabMediaCommandJs].
const String kTabMediaCommandJs = '''
(function () {
  $kPageMediaElementsJs
  $_targetJs
  if (!el) return;
  var command = '__CUP_COMMAND__';
  if (command === 'toggle') command = el.paused ? 'play' : 'pause';
  if (command === 'play') {
    // A press on the chip or a headphone key is the user's own action, so a
    // pause the lookup dialog put on this element no longer applies.
    el.__cupLookupHeld = false;
    window.__cupTabUserActed = true;
    try {
      var started = el.play();
      if (started && started.catch) started.catch(function () {});
    } catch (e) {}
  } else {
    try { el.pause(); } catch (e) {}
  }
})()
''';

/// `__CUP_SECONDS__` is a signed number of seconds; see [tabMediaSeekJs].
const String kTabMediaSeekJs = '''
(function () {
  $kPageMediaElementsJs
  $_targetJs
  if (!el) return;
  var to = (el.currentTime || 0) + (__CUP_SECONDS__);
  if (to < 0) to = 0;
  if (isFinite(el.duration) && to > el.duration) to = el.duration;
  try { el.currentTime = to; } catch (e) {}
})()
''';

enum TabMediaCommand { toggle, play, pause }

String tabMediaCommandJs(TabMediaCommand command) =>
    kTabMediaCommandJs.replaceFirst('__CUP_COMMAND__', command.name);

String tabMediaSeekJs(int deltaSeconds) =>
    kTabMediaSeekJs.replaceFirst('__CUP_SECONDS__', '$deltaSeconds');

/// What a tab's page last reported about its media.
class TabMediaState {
  const TabMediaState({
    required this.hasMedia,
    required this.playing,
    this.title = '',
  });

  const TabMediaState.none()
      : hasMedia = false,
        playing = false,
        title = '';

  final bool hasMedia;
  final bool playing;
  final String title;

  /// Null when [message] is not a JSON object.
  static TabMediaState? parse(String message) {
    Object? decoded;
    try {
      decoded = jsonDecode(message);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    return TabMediaState(
      hasMedia: decoded['hasMedia'] == true,
      playing: decoded['playing'] == true,
      title: decoded['title'] is String ? decoded['title'] as String : '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TabMediaState &&
      other.hasMedia == hasMedia &&
      other.playing == playing &&
      other.title == title;

  @override
  int get hashCode => Object.hash(hasMedia, playing, title);
}
