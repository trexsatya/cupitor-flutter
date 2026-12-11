// "Tell me about this app", offered once on the first launch after install:
// an AI chat explains Cupitor from the app guide published with the study
// page, or the intro video plays. The video link is `introVideoUrl` in
// cupitor-users' config.json. The study page offers the same choices in
// Cupitor help (public/language/about-app.js); keep the prompt the same,
// except that the study page names the reply language in words.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'browser_tabs.dart';

const String kAppConfigUrl =
    'https://raw.githubusercontent.com/trexsatya/cupitor-users/main/config.json';
const String kAppGuideUrl =
    'https://trexsatya.github.io/language/skills/cupitor-app-guide/SKILL.md';

/// Set once the first-launch offer has been decided, shown or not.
const String kAboutAppOfferedPref = 'aboutApp:offered';

/// The line that tells the AI which language to talk in, chosen as the study
/// page chooses it: the familiar ("I know well") language when it is not
/// English, since English is also its default; else the phone's language;
/// else the AI asks first. Languages are given as codes such as `hi` or
/// `hi-IN`, which an AI reads.
String aiReplyLanguageLine({String? familiar, String? locale}) {
  String primary(String tag) => tag.split(RegExp('[-_]')).first.toLowerCase();
  bool known(String tag) => RegExp(r'^[a-z]{2,3}$').hasMatch(primary(tag)) && primary(tag) != 'und';
  final chosen = (familiar ?? '').trim();
  final device = (locale ?? '').trim();
  final tag = known(chosen) && primary(chosen) != 'en' ? chosen : (known(device) ? device : '');
  if (tag.isEmpty) return 'Ask me first which language I prefer you to talk in. Until I answer, use English.';
  final name = primary(tag) == 'en' ? 'English' : 'the language with the code $tag';
  return "Talk to me in $name. If you're not sure that's the language I prefer, ask me first.";
}

String aboutAppPrompt(String guide, {String? familiar, String? locale}) => [
      "I've just started using the Cupitor app. Please tell me what it is for and how to use it.",
      aiReplyLanguageLine(familiar: familiar, locale: locale),
      '',
      'First read the Cupitor app guide: $guide',
      "If you can't open the link, tell me and I'll attach the guide.",
      '',
      'Start with a short overview. Then ask me what I want to use it for, such as learning a new '
          'language, enriching one I already know, or organising what I learn, and explain the features '
          'that fit, step by step.',
    ].join('\n');

/// Chats that open with [prompt] already typed in.
List<({String name, Uri url})> aiChats(String prompt) => [
      (name: 'ChatGPT', url: Uri.parse('https://chatgpt.com/?q=${Uri.encodeComponent(prompt)}')),
      (name: 'Claude', url: Uri.parse('https://claude.ai/new?q=${Uri.encodeComponent(prompt)}')),
    ];

/// The intro video in config.json [text]: an https link, or '' when it is
/// missing or anything else.
String introVideoUrlFrom(String? text) {
  if (text == null) return '';
  try {
    final config = jsonDecode(text);
    final value = config is Map ? config['introVideoUrl'] : null;
    if (value is! String) return '';
    final url = value.trim();
    final uri = Uri.tryParse(url);
    return uri != null && uri.isScheme('https') && uri.host.isNotEmpty ? url : '';
  } catch (_) {
    return '';
  }
}

/// The intro video link, or '' when none is set or it can't be read.
Future<String> fetchIntroVideoUrl({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final response =
        await c.get(Uri.parse(kAppConfigUrl)).timeout(const Duration(seconds: 10));
    return response.statusCode == 200 ? introVideoUrlFrom(response.body) : '';
  } catch (_) {
    return '';
  } finally {
    if (client == null) c.close();
  }
}

/// True only the first time it is asked on a new install. An install that
/// already has saved tabs was used before this offer existed: it is marked
/// as offered without showing anything.
Future<bool> takeFirstLaunchOffer(SharedPreferences prefs) async {
  if (prefs.getBool(kAboutAppOfferedPref) ?? false) return false;
  final usedBefore =
      prefs.containsKey(kBrowserTabsPref) || prefs.containsKey('lastUrl');
  await prefs.setBool(kAboutAppOfferedPref, true);
  return !usedBefore;
}

/// "Version 1.0.197 (build 197)" from what the native side reports; empty
/// when it reports nothing.
String appVersionLabel(Object? reply) {
  if (reply is! Map) return '';
  final version = reply['version']?.toString().trim() ?? '';
  final build = reply['build']?.toString().trim() ?? '';
  if (version.isEmpty) return '';
  return build.isEmpty || build == version ? 'Version $version' : 'Version $version (build $build)';
}

/// The installed app's version, read by the Android and macOS hosts; empty
/// elsewhere or if they cannot tell.
Future<String> fetchAppVersionLabel() async {
  final channel = Platform.isAndroid
      ? const MethodChannel('cupitor/browser')
      : Platform.isMacOS
          ? const MethodChannel('cupitor/webview')
          : null;
  if (channel == null) return '';
  try {
    return appVersionLabel(await channel.invokeMethod<Object?>('appVersion'));
  } catch (_) {
    return '';
  }
}

/// Shows "Tell me about this app". [openUrl] opens a chat or the video.
/// The first-launch offer welcomes; from Tools ([about]) it is "About
/// Cupitor" and shows the app version.
Future<void> showAboutAppDialog(
  BuildContext context, {
  required void Function(Uri url) openUrl,
  Future<String>? videoUrl,
  bool about = false,
  Future<String>? version,
  String? familiarLanguage,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => AboutAppDialog(
      openUrl: openUrl,
      familiarLanguage: familiarLanguage,
      videoUrl: videoUrl ?? fetchIntroVideoUrl(),
      version: about ? (version ?? fetchAppVersionLabel()) : null,
    ),
  );
}

class AboutAppDialog extends StatefulWidget {
  const AboutAppDialog(
      {super.key, required this.openUrl, required this.videoUrl, this.version, this.familiarLanguage});

  final void Function(Uri url) openUrl;

  /// The "I know well" language the study page last reported, if any.
  final String? familiarLanguage;
  final Future<String> videoUrl;

  /// Set when opened from Tools: the dialog is "About Cupitor" and shows it.
  final Future<String>? version;

  @override
  State<AboutAppDialog> createState() => _AboutAppDialogState();
}

class _AboutAppDialogState extends State<AboutAppDialog> {
  late final String _prompt = aboutAppPrompt(kAppGuideUrl,
      familiar: widget.familiarLanguage, locale: WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag());
  bool _askingAi = false;
  String _status = '';

  void _open(Uri url) {
    Navigator.of(context).pop();
    widget.openUrl(url);
  }

  Future<void> _copyPrompt() async {
    await Clipboard.setData(ClipboardData(text: _prompt));
    if (mounted) setState(() => _status = 'Copied. Paste it into any AI chat.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final about = widget.version != null;
    return AlertDialog(
      title: Text(about ? 'About Cupitor' : 'Welcome to Cupitor'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (about)
              FutureBuilder<String>(
                future: widget.version,
                builder: (context, snapshot) {
                  final label = snapshot.data ?? '';
                  if (label.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SelectableText(label, style: theme.textTheme.bodyMedium),
                  );
                },
              ),
            Text('Tell me about this app', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
                'Let an AI explain what Cupitor is for and how to use it, or watch a short video.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Ask AI'),
                  onPressed: () => setState(() => _askingAi = !_askingAi),
                ),
                FutureBuilder<String>(
                  future: widget.videoUrl,
                  builder: (context, snapshot) {
                    final url = snapshot.data ?? '';
                    if (url.isEmpty) return const SizedBox.shrink();
                    return OutlinedButton.icon(
                      icon: const Icon(Icons.play_circle_outline),
                      label: const Text('Watch a video'),
                      onPressed: () => _open(Uri.parse(url)),
                    );
                  },
                ),
              ],
            ),
            if (_askingAi) ...[
              const Divider(height: 24),
              const Text(
                  'Opens the chat with the question already written. Sign in there if it asks.'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final chat in aiChats(_prompt))
                    OutlinedButton(
                      onPressed: () => _open(chat.url),
                      child: Text('Open in ${chat.name}'),
                    ),
                  OutlinedButton(
                    onPressed: _copyPrompt,
                    child: const Text('Copy question for another AI'),
                  ),
                ],
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_status, style: theme.textTheme.bodySmall),
              ],
            ],
            const SizedBox(height: 12),
            Text(
              about
                  ? 'Also under the ? button on the study page.'
                  : 'You can find this again in Tools → About Cupitor, or under the ? button on the study page.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(about ? 'Close' : 'Not now'),
        ),
      ],
    );
  }
}
