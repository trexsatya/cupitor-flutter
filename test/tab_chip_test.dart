import 'package:cupitor/tab_chip.dart';
import 'package:cupitor/tab_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const portrait = Size(430, 932);
  const landscape = Size(932, 430);
  const label = ValueKey('tab-chip-label');
  const rewind = ValueKey('tab-chip-rewind');
  const toggle = ValueKey('tab-chip-toggle');
  const close = ValueKey('tab-chip-close');
  final calls = <String>[];
  final moved = <Offset>[];

  Future<void> pump(
    WidgetTester tester, {
    Size size = portrait,
    TabMediaState media = const TabMediaState.none(),
    Offset start = const Offset(100, 600),
  }) async {
    calls.clear();
    moved.clear();
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          BrowserTabChip(
            label: 'youtube.com',
            media: media,
            startPosition: start,
            screenSize: size,
            onSwitch: () => calls.add('switch'),
            onTogglePlay: () => calls.add('toggle'),
            onRewind: () => calls.add('rewind'),
            onClose: () => calls.add('close'),
            onPositionChanged: moved.add,
          ),
        ]),
      ),
    ));
    await tester.pump();
  }

  Rect chipRect(WidgetTester tester) =>
      tester.getRect(find.byKey(const ValueKey('tab-chip')));

  void expectOnScreen(WidgetTester tester, Size size) {
    final r = chipRect(tester);
    expect(r.left, greaterThanOrEqualTo(0));
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.right, lessThanOrEqualTo(size.width));
    expect(r.bottom, lessThanOrEqualTo(size.height));
  }

  testWidgets('shows the other tab\'s site name', (tester) async {
    await pump(tester);
    expect(find.text('youtube.com'), findsOneWidget);
    expect(find.byTooltip('Switch to youtube.com'), findsOneWidget);
  });

  testWidgets('no media buttons without media', (tester) async {
    await pump(tester);
    expect(find.byKey(rewind), findsNothing);
    expect(find.byKey(toggle), findsNothing);
    expect(find.byKey(close), findsOneWidget);
  });

  testWidgets('media buttons with media; pause while playing', (tester) async {
    await pump(tester, media: const TabMediaState(hasMedia: true, playing: true));
    expect(find.byKey(rewind), findsOneWidget);
    expect(find.byTooltip('Back 10 seconds'), findsOneWidget);
    expect(find.descendant(of: find.byKey(toggle), matching: find.byIcon(Icons.pause)), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('play while paused', (tester) async {
    await pump(tester, media: const TabMediaState(hasMedia: true, playing: false));
    expect(find.descendant(of: find.byKey(toggle), matching: find.byIcon(Icons.play_arrow)), findsOneWidget);
    expect(find.byTooltip('Play'), findsOneWidget);
  });

  testWidgets('each button calls only its own action', (tester) async {
    await pump(tester, media: const TabMediaState(hasMedia: true, playing: true));
    for (final (key, call) in [(label, 'switch'), (rewind, 'rewind'), (toggle, 'toggle'), (close, 'close')]) {
      calls.clear();
      await tester.tap(find.byKey(key));
      await tester.pump();
      expect(calls, [call], reason: '$key');
    }
  });

  testWidgets('a start position off screen is pulled back on screen', (tester) async {
    for (final size in [portrait, landscape]) {
      await pump(tester, size: size, start: const Offset(5000, 5000),
          media: const TabMediaState(hasMedia: true, playing: true));
      expectOnScreen(tester, size);
    }
  });

  testWidgets('dragging reports the position and stays on screen', (tester) async {
    for (final size in [portrait, landscape]) {
      await pump(tester, size: size, media: const TabMediaState(hasMedia: true, playing: false));
      await tester.drag(find.byKey(label), const Offset(3000, 3000));
      await tester.pump();
      expect(moved, isNotEmpty);
      expectOnScreen(tester, size);
      await tester.drag(find.byKey(label), const Offset(-6000, -6000));
      await tester.pump();
      expectOnScreen(tester, size);
    }
  });
}
