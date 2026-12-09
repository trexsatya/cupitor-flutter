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

  // Checked in a real browser against a mock Filmot page: it reports the
  // frame, video, clip parameters, player time/state, cards, the advance
  // function and caption lines, and the frame number changes when Filmot
  // replaces the player frame. These guard the parts the trace relies on.
  test('given the trace snapshot, then it tags the player frame so a replaced frame shows', () {
    expect(filmotTraceSnapshotJs, contains('f.__cupTrace'));
    expect(filmotTraceSnapshotJs, contains("['start', 'end', 'autoplay', 'enablejsapi']"));
    expect(filmotTraceSnapshotJs, contains('out.captionLines'));
    expect(filmotTraceSnapshotJs, isNot(contains('.click(')));
  });

  group('FilmotContextRun', () {
    FilmotContextRun run() => FilmotContextRun(session: 3, before: 1, after: 2,
        unit: FilmotContextUnit.lines, secondsBefore: 3, secondsAfter: 6);

    test('given an opened result page, then only that page counts as expected, whatever its query', () {
      final r = run()..nextPage = 'https://filmot.org/search/bespisa/F7QU1yrOYi0/1?hideDeleted=1&';
      expect(r.expects('https://filmot.org/search/bespisa/F7QU1yrOYi0/1'), isTrue);
      expect(r.expects('https://filmot.org/search/bespisa/F7QU1yrOYi0/1/?x=1'), isTrue);
      expect(r.expects('https://filmot.org/search/bespisa/SuMMw0oMQns/1?hideDeleted=1&'), isFalse);
      expect(r.expects('https://filmot.org/captcha-verify'), isFalse);
      expect(r.expects('https://evil.example/search/bespisa/F7QU1yrOYi0/1'), isFalse);
    });

    test('given no page is being opened, then no page is expected', () {
      expect(run().expects('https://filmot.org/search/bespisa/F7QU1yrOYi0/1'), isFalse);
    });

    test('given clips have played, then the next page\'s script is told how many', () {
      final r = run()..played = 4;
      final js = r.javaScript(captureScript: 'null', playbackScript: 'null');
      expect(js, contains('session: 3, before: 1, after: 2'));
      expect(js, contains('played: 4'));
    });
  });
}
