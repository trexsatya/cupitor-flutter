import 'package:cupitor/browser_tabs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fallback = 'https://google.com';
  const article = 'https://sv.wikipedia.org/wiki/Stockholm';
  const video = 'https://m.youtube.com/watch?v=1';

  group('SavedTabs', () {
    test('round-trips two tabs and the shown one', () {
      const saved = SavedTabs(['https://a.se/x', video], 1);
      final back = SavedTabs.decode(saved.encode(), fallbackUrl: fallback);
      expect(back.urls, ['https://a.se/x', video]);
      expect(back.active, 1);
    });

    test('a first launch takes the old last page as tab 1', () {
      final saved = SavedTabs.decode(null, legacyLastUrl: article, fallbackUrl: fallback);
      expect(saved.urls, [article]);
      expect(saved.active, 0);
    });

    test('nothing saved at all opens the fallback page', () {
      final saved = SavedTabs.decode(null, fallbackUrl: fallback);
      expect(saved.urls, [fallback]);
      expect(saved.active, 0);
    });

    test('bad saved data falls back to the old last page', () {
      for (final bad in ['{', '[]', '{"urls":[]}', '{"urls":[1,2]}', '{"urls":"x"}', '{"urls":[""]}']) {
        final saved = SavedTabs.decode(bad, legacyLastUrl: article, fallbackUrl: fallback);
        expect(saved.urls, [article], reason: bad);
        expect(saved.active, 0, reason: bad);
      }
    });

    test('a saved address the app cannot load falls back', () {
      // Uri.parse throws on the first; the second has no scheme to load.
      for (final bad in ['{"urls":["http://[::1"]}', '{"urls":["$article","no scheme"]}']) {
        final saved = SavedTabs.decode(bad, legacyLastUrl: article, fallbackUrl: fallback);
        expect(saved.urls, [article], reason: bad);
      }
      expect(SavedTabs.decode(null, legacyLastUrl: 'http://[::1', fallbackUrl: fallback).urls, [fallback]);
    });

    test('an out-of-range or missing shown tab becomes the first', () {
      for (final json in ['{"urls":["$article","$video"],"active":5}', '{"urls":["$article","$video"],"active":-1}', '{"urls":["$article","$video"]}', '{"urls":["$article"],"active":"1"}']) {
        expect(SavedTabs.decode(json, fallbackUrl: fallback).active, 0, reason: json);
      }
    });

    test('more than two saved tabs keeps the first two', () {
      final saved = SavedTabs.decode('{"urls":["$article","$video","https://c.se"],"active":1}', fallbackUrl: fallback);
      expect(saved.urls, [article, video]);
      expect(saved.active, 1);
    });

    test('saving keeps both tabs and the shown one', () {
      final saved = SavedTabs.fromAddresses([article, video], 1)!;
      expect(saved.urls, [article, video]);
      expect(saved.active, 1);
    });

    test('an empty New tab is left out of what is saved', () {
      final hiddenEmpty = SavedTabs.fromAddresses([article, ''], 0)!;
      expect(hiddenEmpty.urls, [article]);
      expect(hiddenEmpty.active, 0);
      // The shown tab is the empty one: the other tab comes back shown.
      final shownEmpty = SavedTabs.fromAddresses([article, ''], 1)!;
      expect(shownEmpty.urls, [article]);
      expect(shownEmpty.active, 0);
      final firstEmpty = SavedTabs.fromAddresses(['', video], 1)!;
      expect(firstEmpty.urls, [video]);
      expect(firstEmpty.active, 0);
    });

    test('nothing is saved when no tab has an address', () {
      expect(SavedTabs.fromAddresses([''], 0), isNull);
      expect(SavedTabs.fromAddresses(['', ''], 1), isNull);
    });

    test('at most two tabs', () {
      expect(kMaxBrowserTabs, 2);
      expect(kBrowserTabsPref, 'browserTabs');
    });
  });

  group('tabChipLabel', () {
    test('drops www. and keeps a short host whole', () {
      expect(tabChipLabel('https://www.youtube.com/watch?v=1'), 'youtube.com');
    });

    test('cuts a long host to 14 characters', () {
      expect(tabChipLabel(article), 'sv.wikipedia.o');
    });

    test('an empty or unparseable address reads New tab', () {
      expect(tabChipLabel(''), 'New tab');
      expect(tabChipLabel('not a url'), 'New tab');
    });
  });
}
