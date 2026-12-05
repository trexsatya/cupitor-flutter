import 'package:cupitor/tab_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for a tab's web page: records each time a page is created, so a
/// test can tell a kept page from a rebuilt one.
class _Page extends StatefulWidget {
  const _Page(this.id, this.created, this.taps, this.focus);
  final int id;
  final List<int> created;
  final Map<int, int> taps;
  final FocusNode focus;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    widget.created.add(widget.id);
  }

  @override
  Widget build(BuildContext context) => Focus(
        focusNode: widget.focus,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              widget.taps[widget.id] = (widget.taps[widget.id] ?? 0) + 1,
          child: Center(child: Text('page ${widget.id}')),
        ),
      );
}

void main() {
  final created = <int>[];
  final taps = <int, int>{};
  late Map<int, FocusNode> focus;

  Future<void> pump(WidgetTester tester, List<int> ids, int shownId) =>
      tester.pumpWidget(MaterialApp(
        home: TabPages(
          ids: ids,
          shownId: shownId,
          builder: (id) => _Page(id, created, taps, focus[id]!),
        ),
      ));

  setUp(() {
    created.clear();
    taps.clear();
    focus = {1: FocusNode(), 2: FocusNode()};
  });

  tearDown(() {
    for (final node in focus.values) {
      node.dispose();
    }
  });

  testWidgets('closing the tab before the shown one keeps the shown page',
      (tester) async {
    await pump(tester, [1, 2], 2);
    await pump(tester, [2], 2);
    expect(created, [1, 2]);
    expect(find.text('page 2'), findsOneWidget);
  });

  testWidgets('switching back and forth never rebuilds a page', (tester) async {
    await pump(tester, [1, 2], 1);
    await pump(tester, [1, 2], 2);
    await pump(tester, [1, 2], 1);
    expect(created, [1, 2]);
  });

  testWidgets('opening a second tab keeps the first page', (tester) async {
    await pump(tester, [1], 1);
    await pump(tester, [1, 2], 1);
    expect(created, [1, 2]);
  });

  testWidgets('only the shown page takes taps, whichever tab it is',
      (tester) async {
    for (final shown in [1, 2]) {
      taps.clear();
      await pump(tester, [1, 2], shown);
      final hidden = 3 - shown;
      expect(find.text('page $hidden').hitTestable(), findsNothing);
      expect(find.text('page $shown').hitTestable(), findsOneWidget);
      await tester.tapAt(tester.getCenter(find.byType(TabPages)));
      expect(taps, {shown: 1}, reason: 'tab $shown shown');
    }
  });

  testWidgets('a hidden page is left out of what screen readers see',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, [1, 2], 1);
    expect(find.bySemanticsLabel('page 1'), findsOneWidget);
    expect(find.bySemanticsLabel('page 2'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a page loses keyboard focus when its tab is hidden',
      (tester) async {
    await pump(tester, [1, 2], 2);
    focus[2]!.requestFocus();
    await tester.pump();
    expect(focus[2]!.hasFocus, isTrue);
    await pump(tester, [1, 2], 1);
    expect(focus[2]!.hasFocus, isFalse);
    focus[2]!.requestFocus();
    await tester.pump();
    expect(focus[2]!.hasFocus, isFalse, reason: 'hidden page took focus');
  });
}
