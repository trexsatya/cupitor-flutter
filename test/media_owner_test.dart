import 'package:cupitor/media_owner.dart';
import 'package:cupitor/tab_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tab1 = tabMediaSource(1);
  final tab2 = tabMediaSource(2);

  group('MediaOwnerTracker', () {
    test('first audible start takes ownership', () {
      final t = MediaOwnerTracker();
      expect(t.owner, isNull);
      t.report(tab2, audiblePlaying: true);
      expect(t.owner, tab2);
    });

    test('a second source starting audibly takes it', () {
      final t = MediaOwnerTracker()..report(tab2, audiblePlaying: true);
      t.report(kLanguagePageSource, audiblePlaying: true);
      expect(t.owner, kLanguagePageSource);
    });

    test('pause or a non-audible report keeps the owner', () {
      final t = MediaOwnerTracker()..report(tab2, audiblePlaying: true);
      t.report(tab2, audiblePlaying: false);
      expect(t.owner, tab2);
      t.report(tab1, audiblePlaying: false);
      expect(t.owner, tab2);
    });

    test('a source that keeps reporting playing does not take it back from a newer one', () {
      final t = MediaOwnerTracker()
        ..report(tab2, audiblePlaying: true)
        ..report(tab1, audiblePlaying: true);
      t.report(tab2, audiblePlaying: true);
      expect(t.owner, tab1);
    });

    test('a paused owner that starts again takes it back', () {
      final t = MediaOwnerTracker()
        ..report(tab2, audiblePlaying: true)
        ..report(tab1, audiblePlaying: true)
        ..report(tab2, audiblePlaying: false);
      t.report(tab2, audiblePlaying: true);
      expect(t.owner, tab2);
    });

    test('remove(owner) falls back to the most recently started source still playing', () {
      final t = MediaOwnerTracker()
        ..report(kLanguagePageSource, audiblePlaying: true)
        ..report(tab1, audiblePlaying: true)
        ..report(tab2, audiblePlaying: true);
      t.remove(tab2);
      expect(t.owner, tab1);
    });

    test('remove(owner) with nothing else playing leaves no owner', () {
      final t = MediaOwnerTracker()
        ..report(tab1, audiblePlaying: true)
        ..report(tab1, audiblePlaying: false)
        ..report(tab2, audiblePlaying: true);
      t.remove(tab2);
      expect(t.owner, isNull);
    });

    test('removing a source that is not the owner keeps the owner', () {
      final t = MediaOwnerTracker()
        ..report(tab1, audiblePlaying: true)
        ..report(tab2, audiblePlaying: true);
      t.remove(tab1);
      expect(t.owner, tab2);
    });
  });

  group('tabIdOfMediaSource', () {
    test('reads the tab id back from a tab source', () {
      expect(tabIdOfMediaSource(tabMediaSource(2)), 2);
    });

    test('the language page, nobody and junk are not tabs', () {
      expect(tabIdOfMediaSource(kLanguagePageSource), isNull);
      expect(tabIdOfMediaSource(null), isNull);
      expect(tabIdOfMediaSource('tab:'), isNull);
      expect(tabIdOfMediaSource('tab:x'), isNull);
    });
  });

  group('tabMediaJsForKey', () {
    test('play and pause keys', () {
      expect(tabMediaJsForKey('play_pause'), tabMediaCommandJs(TabMediaCommand.toggle));
      expect(tabMediaJsForKey('play'), tabMediaCommandJs(TabMediaCommand.play));
      expect(tabMediaJsForKey('pause'), tabMediaCommandJs(TabMediaCommand.pause));
      expect(tabMediaJsForKey('stop'), tabMediaCommandJs(TabMediaCommand.pause));
    });

    test('previous and next seek 10 seconds', () {
      expect(tabMediaJsForKey('previous'), tabMediaSeekJs(-10));
      expect(tabMediaJsForKey('rewind'), tabMediaSeekJs(-10));
      expect(tabMediaJsForKey('next'), tabMediaSeekJs(10));
      expect(tabMediaJsForKey('fast_forward'), tabMediaSeekJs(10));
    });

    test('unknown keys do nothing', () {
      expect(tabMediaJsForKey('volume_up'), isNull);
    });
  });
}
