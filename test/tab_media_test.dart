import 'package:cupitor/tab_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parse reads what the page script posts', () {
    expect(
      TabMediaState.parse('{"hasMedia":true,"playing":true,"title":"x"}'),
      const TabMediaState(hasMedia: true, playing: true, title: 'x'),
    );
  });

  test('parse rejects text that is not a JSON object', () {
    expect(TabMediaState.parse('nope'), isNull);
    expect(TabMediaState.parse('[1]'), isNull);
  });

  test('missing fields read as no media', () {
    expect(TabMediaState.parse('{}'), const TabMediaState.none());
  });

  test('commands and seeks fill their placeholders', () {
    expect(tabMediaCommandJs(TabMediaCommand.toggle), contains("'toggle'"));
    expect(tabMediaCommandJs(TabMediaCommand.toggle), isNot(contains('__CUP_COMMAND__')));
    expect(tabMediaSeekJs(-10), contains('(-10)'));
    expect(tabMediaSeekJs(10), isNot(contains('__CUP_SECONDS__')));
  });
}
