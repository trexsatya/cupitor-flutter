import 'package:cupitor/db.dart';
import 'package:cupitor/tag_media.dart';
import 'package:cupitor/tag_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MediaRow row(int id, String? url, {String kind = 'link', String name = 'f.pdf'}) =>
    MediaRow(
      id: id,
      sentenceId: 1,
      kind: kind,
      sha1: '',
      url: url,
      mimeType: null,
      filename: name,
      sizeBytes: null,
      createdAt: id,
    );

void main() {
  test('mode parsing: only "add" is add', () {
    expect(parseTagMediaMode('add'), TagMediaMode.add);
    expect(parseTagMediaMode('replace'), TagMediaMode.replace);
    expect(parseTagMediaMode(null), TagMediaMode.replace);
    expect(parseTagMediaMode('junk'), TagMediaMode.replace);
    expect(tagMediaModeKey('epub', 3), 'tagMediaMode:epub:3');
  });

  test('links payload keeps web links and labels them by host', () {
    final p = buildMediaLinksPayload({
      7: [
        row(1, 'https://www.example.com/a/b'),
        row(2, 'javascript:alert(1)'),
        row(3, 'ftp://x.test/f'),
        row(4, 'http://docs.test/x.pdf', name: 'x.pdf'),
      ],
      8: [row(5, 'file:///etc/passwd')],
    });
    expect(p.keys, ['7']);
    expect(p['7'], [
      {'url': 'https://www.example.com/a/b', 'label': 'example.com'},
      {'url': 'http://docs.test/x.pdf', 'label': 'docs.test'},
    ]);
  });

  test('openable urls are http and https only', () {
    expect(isOpenableWebUrl('https://a.test'), isTrue);
    expect(isOpenableWebUrl('http://a.test/x'), isTrue);
    expect(isOpenableWebUrl('mailto:a@b.test'), isFalse);
    expect(isOpenableWebUrl('https://'), isFalse);
    expect(isOpenableWebUrl(null), isFalse);
  });

  group('settings sheet', () {
    Future<List<TagMediaMode>> open(WidgetTester tester,
        {bool on = false, bool option = true, TagMediaMode mode = TagMediaMode.replace,
        List<bool>? switches}) async {
      final modes = <TagMediaMode>[];
      tester.view.physicalSize = const Size(1000, 3000);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showTagSettingsSheet(
              context: ctx,
              initial: TagSettingsValues(
                dbReady: true,
                captureChipVisible: false,
                masksVisible: false,
                filterTagIds: const {},
                segmentationScope: 'block',
                showSegmentation: false,
                showMaskImages: on,
                showMaskImagesOption: option,
                mediaMode: mode,
              ),
              callbacks: TagSettingsCallbacks(
                onSetCaptureChipVisible: (_) {},
                onSetMasksVisible: (_) {},
                onOpenFilterSheet: () async => null,
                onApplyFilter: (_) {},
                onSetSegmentationScope: (_) {},
                onOpenBrowser: () {},
                onSetShowMaskImages: switches?.add,
                onSetMediaMode: modes.add,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return modes;
    }


    testWidgets('choice appears only when the switch is on', (tester) async {
      final switches = <bool>[];
      await open(tester, switches: switches);
      expect(find.text('Show pictures and links'), findsOneWidget);
      expect(
          find.text('Shows the pictures and links attached to tagged sentences. '
              'A picture can take the place of its sentence; links always '
              'come after it.'),
          findsOneWidget);
      expect(find.text('Instead of the sentence'), findsNothing);
      await tester.tap(find.text('Show pictures and links'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(switches, [true]);
      expect(find.text('Instead of the sentence'), findsOneWidget);
      expect(find.text('After the sentence'), findsOneWidget);
    });

    testWidgets('picking "After the sentence" reports the mode', (tester) async {
      final modes = await open(tester, on: true);
      await tester.ensureVisible(find.text('After the sentence'));
      await tester.pump();
      await tester.tap(find.text('After the sentence'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(modes, [TagMediaMode.add]);
    });

    testWidgets('no switch where the option is off (web)', (tester) async {
      await open(tester, option: false);
      expect(find.text('Show pictures and links'), findsNothing);
    });
  });
}
