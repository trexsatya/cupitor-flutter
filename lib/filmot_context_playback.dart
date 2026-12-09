import 'filmot_capture.dart';

/// How much of each result plays: caption lines around the match, or seconds
/// around Filmot's timestamp. Lines fall back to seconds when a result has no
/// usable captions.
enum FilmotContextUnit { lines, seconds }

/// Seconds offered before and after the match.
const filmotContextSecondChoices = [0, 1, 2, 3, 5, 8, 10, 15, 20, 30];

/// Configure the Cupitor-owned controller and its shared caption reader.
/// Playback stays in Filmot; no playlist or saved cards are created.
String filmotContextPlaybackJavaScript({
  required String captureScript,
  required String playbackScript,
  required int session,
  required int before,
  required int after,
  FilmotContextUnit unit = FilmotContextUnit.lines,
  int secondsBefore = 3,
  int secondsAfter = 6,
  int played = 0,
}) => filmotLookupJavaScript('''
(function() {
  var options = {session: $session, before: ${before.clamp(0, 15)}, after: ${after.clamp(0, 15)},
    unit: '${unit.name}', secondsBefore: ${secondsBefore.clamp(0, 60)}, secondsAfter: ${secondsAfter.clamp(1, 60)},
    played: ${played < 0 ? 0 : played}};
  function readCapture() { return $captureScript }
  return $playbackScript
})();
''');

/// One Play with context run. Filmot opens every result as its own page, so
/// a run spans several pages: the page script plays the clip on its page and
/// reports 'advancing' with the next result's address; the app opens that
/// page ([nextPage]) and runs the script there again, passing on [played].
class FilmotContextRun {
  FilmotContextRun({
    required this.session,
    required this.before,
    required this.after,
    required this.unit,
    required this.secondsBefore,
    required this.secondsAfter,
  });

  final int session;
  final int before;
  final int after;
  final FilmotContextUnit unit;
  final int secondsBefore;
  final int secondsAfter;
  int played = 0;

  /// The result page this run asked to open, until it has loaded.
  String? nextPage;

  String javaScript({required String captureScript, required String playbackScript}) =>
      filmotContextPlaybackJavaScript(
        captureScript: captureScript,
        playbackScript: playbackScript,
        session: session,
        before: before,
        after: after,
        unit: unit,
        secondsBefore: secondsBefore,
        secondsAfter: secondsAfter,
        played: played,
      );

  /// Whether [url] is the result page this run is opening. Only the page
  /// counts, not its query, which Filmot may rewrite.
  bool expects(String? url) {
    final want = Uri.tryParse(nextPage ?? '');
    final got = Uri.tryParse(url ?? '');
    if (want == null || got == null || !isFilmotUrl(url)) return false;
    String path(Uri u) => u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
    return want.host == got.host && path(want) == path(got);
  }
}

/// Log level the Play with context trace posts under in Snippet logs.
const kFilmotTraceLogLevel = 'filmot';

/// Snapshot of what Play with context depends on in a Filmot page: the player
/// frame (with a number that changes if Filmot replaces the frame), its
/// video and clip parameters, Filmot's player object and its time and state,
/// the result cards, Filmot's advance function and the caption panel.
/// Read-only apart from tagging the frame; returns JSON text.
const String filmotTraceSnapshotJs = r'''
(function() {
  var out = {};
  try {
    var frames = document.querySelectorAll('iframe#player');
    out.players = frames.length;
    var f = frames[0];
    if (f) {
      if (!f.__cupTrace) f.__cupTrace = (window.__cupTraceSeq = (window.__cupTraceSeq || 0) + 1);
      out.frame = f.__cupTrace;
      var u = new URL(f.src, location.href);
      var m = u.pathname.match(/\/embed\/([^/?]+)/);
      out.video = m ? m[1] : u.hostname + u.pathname;
      out.params = ['start', 'end', 'autoplay', 'enablejsapi'].map(function(k) {
        return k + '=' + u.searchParams.get(k);
      }).join('&');
    }
  } catch (e) { out.frameError = String(e); }
  try {
    var p = window.player;
    out.api = !p ? 'none' : typeof p.seekTo === 'function' ? 'ready' : 'partial';
    if (p && typeof p.getVideoData === 'function') out.apiVideo = p.getVideoData().video_id;
    if (p && typeof p.getCurrentTime === 'function') out.time = Math.round(p.getCurrentTime() * 10) / 10;
    if (p && typeof p.getPlayerState === 'function') out.state = p.getPlayerState();
  } catch (e) { out.apiError = String(e); }
  try {
    out.cards = document.querySelectorAll('[id^="vcard_"]').length;
    out.advance = typeof window.playNextVideo !== 'function' ? 'none'
      : (window.playNextVideo.name || 'anonymous');
    var panel = document.querySelector('#subtitlesIn, .scroll-subtitles');
    out.captionLines = panel ? panel.children.length : 'no panel';
    out.page = location.pathname;
    out.loadedAt = Math.round(performance.timeOrigin);
  } catch (e) { out.pageError = String(e); }
  return JSON.stringify(out);
})()
''';

/// Where the player, Cupitor's player bar and Filmot's subtitle panel sit:
/// size, display and the chain of boxes around each. Read-only; returns JSON.
const String filmotTraceLayoutJs = r'''
(function() {
  function box(el) {
    var cs = getComputedStyle(el), r = el.getBoundingClientRect();
    var name = el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') +
      (typeof el.className === 'string' && el.className.trim()
        ? '.' + el.className.trim().split(/\s+/).slice(0, 4).join('.') : '');
    return name + ' {' + cs.display + (cs.display.indexOf('flex') >= 0 ? ' ' + cs.flexDirection + ' ' + cs.flexWrap : '') +
      ' vis:' + cs.visibility + ' at:' + Math.round(r.left) + ',' + Math.round(r.top) +
      ' size:' + Math.round(r.width) + 'x' + Math.round(r.height) + '}';
  }
  function chain(el) {
    var out = [], n = 0;
    while (el && el !== document.body && n++ < 6) { out.push(box(el)); el = el.parentElement; }
    return out.join(' < ');
  }
  var out = {width: innerWidth, ua: navigator.userAgent, loadedAt: Math.round(performance.timeOrigin)};
  [['player', '#player'], ['bar', '.__cup_player_bar'], ['subtitles', '#subtitlesIn, .scroll-subtitles']]
    .forEach(function(pair) {
      var el = document.querySelector(pair[1]);
      out[pair[0]] = el ? chain(el) : 'missing';
    });
  var line = document.querySelector('#subtitlesIn > *, .scroll-subtitles > *');
  out.firstLine = line ? box(line) + ' "' + (line.textContent || '').trim().slice(0, 40) + '"' : 'missing';
  return JSON.stringify(out);
})()
''';
