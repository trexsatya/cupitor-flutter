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
}) => filmotLookupJavaScript('''
(function() {
  var options = {session: $session, before: ${before.clamp(0, 15)}, after: ${after.clamp(0, 15)},
    unit: '${unit.name}', secondsBefore: ${secondsBefore.clamp(0, 60)}, secondsAfter: ${secondsAfter.clamp(1, 60)}};
  function readCapture() { return $captureScript }
  return $playbackScript
})();
''');
