import 'package:cupitor/tag_capture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The playlist button hands the sentence to the Cupitor webapp, which opens
/// its own dialog on top of the sheet. These pin what the sheet does when the
/// send comes back while something else is on top of it.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // The sheet keeps a loading indicator of its own while it reads the
  // database, so pumpAndSettle never returns; step the clock instead.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openSheet(
    WidgetTester tester,
    Future<String?> Function(BuildContext, String) send,
  ) async {
    // The test font is wider than a real one, so a hint row in the sheet
    // overflows here. That is not what these tests are about.
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    tester.view.physicalSize = const Size(1400, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    late BuildContext appCtx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) {
          appCtx = c;
          return const SizedBox();
        }),
      ),
    ));
    showTagCaptureSheet(
      context: appCtx,
      initial: const CapturePayload(
          sentenceId: 's1', text: 'Hello there.', prevFp: '', nextFp: ''),
      profileId: 1,
      surface: 'epub',
      locator: 'epub:abc:1',
      onExtendRequested: (_) async =>
          const ExtendResult(text: null, prevFp: '', nextFp: ''),
      onSendToPlaylist: (t) => send(appCtx, t),
    );
    await settle(tester);
    expect(find.text('Tag this sentence'), findsOneWidget);
  }

  final dialog = find.text('webapp dialog');
  // The send's own spinner, in the sheet's title row.
  final spinner = find.byWidgetPredicate((w) =>
      w is SizedBox &&
      w.width == 18 &&
      w.height == 18 &&
      w.child is CircularProgressIndicator);

  testWidgets('success: sheet closes, the dialog pushed over it stays',
      (tester) async {
    await openSheet(tester, (ctx, _) async {
      // Like dialog1: a route pushed over the sheet, still open on return.
      Navigator.of(ctx).push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('webapp dialog')),
      ));
      return null;
    });
    await tester.tap(find.byIcon(Icons.playlist_add));
    await settle(tester);

    expect(dialog, findsOneWidget);
    expect(find.text('Tag this sentence'), findsNothing);
    expect(spinner, findsNothing);
  });

  testWidgets('error: sheet stays, spinner gone, snackbar shown',
      (tester) async {
    await openSheet(tester, (ctx, _) async => 'Could not reach Cupitor');
    await tester.tap(find.byIcon(Icons.playlist_add));
    await settle(tester);

    expect(find.text('Tag this sentence'), findsOneWidget);
    expect(find.byIcon(Icons.playlist_add), findsOneWidget);
    expect(spinner, findsNothing);
    expect(find.text('Could not reach Cupitor'), findsOneWidget);
  });
}
