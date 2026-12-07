import 'package:cupitor/filmot_context_playback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String script({FilmotContextUnit unit = FilmotContextUnit.lines, int secondsBefore = 3, int secondsAfter = 6}) =>
      filmotContextPlaybackJavaScript(captureScript: 'null', playbackScript: 'null', session: 7,
          before: 2, after: 20, unit: unit, secondsBefore: secondsBefore, secondsAfter: secondsAfter);

  test('given lines, when the script is built, then it asks for lines with the seconds fallback', () {
    final js = script();
    expect(js, contains("before: 2, after: 15"));
    expect(js, contains("unit: 'lines', secondsBefore: 3, secondsAfter: 6"));
  });

  test('given seconds, when the script is built, then it asks for seconds within bounds', () {
    final js = script(unit: FilmotContextUnit.seconds, secondsBefore: 99, secondsAfter: 0);
    expect(js, contains("unit: 'seconds', secondsBefore: 60, secondsAfter: 1"));
  });
}
