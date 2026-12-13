import 'db.dart';

/// How pictures and links attached to a tagged sentence sit in the EPUB
/// reader: in place of the sentence, or after it.
enum TagMediaMode {
  replace,
  add;

  /// The value stored in preferences and handed to the page.
  String get wire => name;
}

/// Reads the stored mode. Anything unknown means [TagMediaMode.replace].
TagMediaMode parseTagMediaMode(String? raw) =>
    raw == 'add' ? TagMediaMode.add : TagMediaMode.replace;

/// Preference key for the mode, per profile.
String tagMediaModeKey(String surface, int profileId) =>
    'tagMediaMode:$surface:$profileId';

/// True for a web address the reader may hand to the system browser.
bool isOpenableWebUrl(String? url) {
  final u = Uri.tryParse((url ?? '').trim());
  return u != null &&
      (u.scheme == 'http' || u.scheme == 'https') &&
      u.host.isNotEmpty;
}

/// Short text for a link chip: the host, else the file name.
String linkChipLabel(MediaRow m) {
  final host = Uri.tryParse((m.url ?? '').trim())?.host ?? '';
  if (host.isNotEmpty) return host.startsWith('www.') ? host.substring(4) : host;
  return m.filename;
}

/// The `{dbid: [{url, label}]}` map the page reads. Rows that are not
/// web links are left out.
Map<String, List<Map<String, String>>> buildMediaLinksPayload(
  Map<int, List<MediaRow>> linksByDbid,
) {
  final out = <String, List<Map<String, String>>>{};
  linksByDbid.forEach((dbid, rows) {
    final items = <Map<String, String>>[
      for (final m in rows)
        if (isOpenableWebUrl(m.url))
          {'url': m.url!.trim(), 'label': linkChipLabel(m)},
    ];
    if (items.isNotEmpty) out[dbid.toString()] = items;
  });
  return out;
}
