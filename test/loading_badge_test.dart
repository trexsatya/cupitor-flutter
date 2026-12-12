import 'package:cupitor/loading_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows a spinner and the message', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LoadingBadge())));

    expect(find.text('Loading…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('lets taps through to the page under it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(fit: StackFit.expand, children: [
          GestureDetector(onTap: () => taps++, child: const ColoredBox(color: Colors.white)),
          const LoadingBadge(),
        ]),
      ),
    ));

    await tester.tap(find.text('Loading…'), warnIfMissed: false);

    expect(taps, 1);
  });
}
