import 'filmot_capture.dart';

/// Configure the Cupitor-owned controller and its shared caption reader.
/// Playback stays in Filmot; no playlist or saved cards are created.
String filmotContextPlaybackJavaScript({
  required String captureScript,
  required String playbackScript,
  required int session,
  required int before,
  required int after,
}) => filmotLookupJavaScript('''
(function() {
  var options = {session: $session, before: ${before.clamp(0, 15)}, after: ${after.clamp(0, 15)}};
  function readCapture() { return $captureScript }
  return $playbackScript
})();
''');
