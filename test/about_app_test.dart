import 'package:cupitor/about_app.dart';
import 'package:cupitor/browser_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the prompt links the app guide and asks what the user wants first', () {
    final prompt = aboutAppPrompt(kAppGuideUrl);
    expect(prompt, contains(kAppGuideUrl));
    expect(prompt, contains('what it is for and how to use it'));
    expect(prompt, contains('ask me what I want to use it for'));
  });

  group('reply language line', () {
    String line({String? familiar, String? locale}) =>
        aboutAppPrompt(kAppGuideUrl, familiar: familiar, locale: locale).split('\n')[1];
    const talk = "If you're not sure that's the language I prefer, ask me first.";
    const ask = 'Ask me first which language I prefer you to talk in. Until I answer, use English.';

    test('given a familiar language other than English, then the AI talks in it', () {
      expect(line(familiar: 'th', locale: 'en-US'), 'Talk to me in the language with the code th. $talk');
    });

    test('given the familiar language is English or unset, then the phone language decides', () {
      expect(line(familiar: 'en', locale: 'hi-IN'), 'Talk to me in the language with the code hi-IN. $talk');
      expect(line(locale: 'en-GB'), 'Talk to me in English. $talk');
    });

    test('given no usable language, then the AI asks first', () {
      for (final tag in [null, '', 'und', '1x']) {
        expect(line(familiar: tag, locale: tag), ask);
      }
    });
  });

  test('chat links carry the prompt the way the study page writes them', () {
    final chats = aiChats("It's a test\nline two");
    expect(chats.map((c) => c.name), ['ChatGPT', 'Claude']);
    expect(chats[0].url.toString(),
        "https://chatgpt.com/?q=It's%20a%20test%0Aline%20two");
    expect(chats[1].url.toString(),
        "https://claude.ai/new?q=It's%20a%20test%0Aline%20two");
    for (final chat in chats) {
      expect(chat.url.queryParameters['q'], "It's a test\nline two");
    }
  });

  test('the intro video is an https link from config.json, or empty', () {
    expect(introVideoUrlFrom('{"introVideoUrl": " https://youtu.be/abc "}'),
        'https://youtu.be/abc');
    for (final text in [
      null,
      '{}',
      'not json',
      '[]',
      '{"introVideoUrl": 5}',
      '{"introVideoUrl": "http://youtu.be/abc"}',
      '{"introVideoUrl": "javascript:alert(1)"}',
      '{"introVideoUrl": "https://"}',
    ]) {
      expect(introVideoUrlFrom(text), '', reason: '$text');
    }
  });

  test('fetching the video link gives empty on errors', () async {
    final ok = MockClient((r) async {
      expect(r.url.toString(), kAppConfigUrl);
      return http.Response('{"introVideoUrl": "https://youtu.be/abc"}', 200);
    });
    expect(await fetchIntroVideoUrl(client: ok), 'https://youtu.be/abc');
    final missing = MockClient((_) async => http.Response('nope', 404));
    expect(await fetchIntroVideoUrl(client: missing), '');
    final offline = MockClient((_) async => throw Exception('offline'));
    expect(await fetchIntroVideoUrl(client: offline), '');
  });

  group('first launch', () {
    test('given a new install, the offer is taken once', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(await takeFirstLaunchOffer(prefs), isTrue);
      expect(await takeFirstLaunchOffer(prefs), isFalse);
    });

    test('given an install used before, nothing is shown and it is marked', () async {
      for (final key in [kBrowserTabsPref, 'lastUrl']) {
        SharedPreferences.setMockInitialValues({key: 'x'});
        final prefs = await SharedPreferences.getInstance();
        expect(await takeFirstLaunchOffer(prefs), isFalse, reason: key);
        expect(prefs.getBool(kAboutAppOfferedPref), isTrue);
      }
    });
  });

  group('dialog', () {
    Future<List<Uri>> pump(WidgetTester tester, Future<String> videoUrl,
        {bool about = false, Future<String>? version}) async {
      final opened = <Uri>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAboutAppDialog(context,
                openUrl: opened.add, videoUrl: videoUrl, about: about, version: version),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return opened;
    }

    testWidgets('Ask AI shows the chats; choosing one closes and opens it',
        (tester) async {
      final opened = await pump(tester, Future.value(''));
      expect(find.text('Tell me about this app'), findsOneWidget);
      expect(find.text('Open in Claude'), findsNothing);
      await tester.tap(find.text('Ask AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open in Claude'));
      await tester.pumpAndSettle();
      expect(find.text('Tell me about this app'), findsNothing);
      expect(opened.single.host, 'claude.ai');
      expect(opened.single.queryParameters['q'],
          aboutAppPrompt(kAppGuideUrl, locale: tester.binding.platformDispatcher.locale.toLanguageTag()));
    });

    testWidgets('Copy question puts the prompt on the clipboard', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      await pump(tester, Future.value(''));
      await tester.tap(find.text('Ask AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy question for another AI'));
      await tester.pumpAndSettle();
      expect(copied,
          aboutAppPrompt(kAppGuideUrl, locale: tester.binding.platformDispatcher.locale.toLanguageTag()));
      expect(find.text('Copied. Paste it into any AI chat.'), findsOneWidget);
    });

    testWidgets('Watch a video shows only with a configured link', (tester) async {
      await pump(tester, Future.value(''));
      expect(find.text('Watch a video'), findsNothing);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      final opened = await pump(tester, Future.value('https://youtu.be/abc'));
      await tester.tap(find.text('Watch a video'));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('https://youtu.be/abc')]);
    });

    testWidgets('given the first launch, then it welcomes and shows no version', (tester) async {
      await pump(tester, Future.value(''));
      expect(find.text('Welcome to Cupitor'), findsOneWidget);
      expect(find.textContaining('Version'), findsNothing);
      expect(find.text('Not now'), findsOneWidget);
      expect(find.textContaining('Tools → About Cupitor'), findsOneWidget);
    });

    testWidgets('given Tools → About Cupitor, then it shows the app version and the same choices', (tester) async {
      await pump(tester, Future.value(''), about: true, version: Future.value('Version 1.0.197 (build 197)'));
      expect(find.text('About Cupitor'), findsOneWidget);
      expect(find.text('Version 1.0.197 (build 197)'), findsOneWidget);
      expect(find.text('Ask AI'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('About Cupitor'), findsNothing);
    });

    testWidgets('given the version cannot be read, then About still opens without it', (tester) async {
      await pump(tester, Future.value(''), about: true, version: Future.value(''));
      expect(find.text('About Cupitor'), findsOneWidget);
      expect(find.textContaining('Version'), findsNothing);
    });
  });

  test('the version label reads what Android and macOS report', () {
    expect(appVersionLabel({'version': '1.0.197', 'build': '197'}), 'Version 1.0.197 (build 197)');
    expect(appVersionLabel({'version': '1.0.197', 'build': ''}), 'Version 1.0.197');
    expect(appVersionLabel({'version': '', 'build': '197'}), '');
    expect(appVersionLabel(null), '');
  });
}
