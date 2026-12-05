/// The browser tab list as it is saved between launches, and the tab chip's
/// label for a tab.
library;

import 'dart:convert';

/// The main browser holds at most this many tabs.
const int kMaxBrowserTabs = 2;

/// SharedPreferences key holding [SavedTabs.encode].
const String kBrowserTabsPref = 'browserTabs';

/// Each tab's address, in tab order, and which tab was showing.
class SavedTabs {
  const SavedTabs(this.urls, this.active);

  final List<String> urls;
  final int active;

  String encode() => jsonEncode({'urls': urls, 'active': active});

  /// Whether [url] is an address a page can be loaded from: it parses and
  /// has a scheme.
  static bool _loadable(String? url) =>
      url != null && url.isNotEmpty && (Uri.tryParse(url)?.hasScheme ?? false);

  /// What to save for tabs at [addresses], with tab [active] shown. A tab
  /// with no address yet (an untouched New tab) has nothing to reopen and is
  /// left out; when it is the shown one, the first saved tab comes back shown.
  /// Null when no tab has an address.
  static SavedTabs? fromAddresses(List<String> addresses, int active) {
    final urls = <String>[];
    var shown = 0;
    for (var i = 0; i < addresses.length; i++) {
      if (addresses[i].isEmpty) continue;
      if (i == active) shown = urls.length;
      urls.add(addresses[i]);
    }
    return urls.isEmpty ? null : SavedTabs(urls, shown);
  }

  /// Reads [json] as saved by [encode]. Anything unusable, an address the
  /// app couldn't load included, falls back to one tab at [legacyLastUrl]
  /// (the single page saved before tabs existed), or [fallbackUrl] when that
  /// is missing or unusable too. Extra tabs beyond [kMaxBrowserTabs] are
  /// dropped, and a shown-tab index out of range becomes the first tab.
  static SavedTabs decode(
    String? json, {
    String? legacyLastUrl,
    required String fallbackUrl,
  }) {
    final fallback = SavedTabs([
      _loadable(legacyLastUrl) ? legacyLastUrl! : fallbackUrl,
    ], 0);
    if (json == null) return fallback;
    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } catch (_) {
      return fallback;
    }
    if (decoded is! Map) return fallback;
    final rawUrls = decoded['urls'];
    if (rawUrls is! List || rawUrls.isEmpty) return fallback;
    if (rawUrls.any((u) => u is! String || !_loadable(u))) return fallback;
    final urls = rawUrls.cast<String>().take(kMaxBrowserTabs).toList();
    final rawActive = decoded['active'];
    final active = rawActive is int && rawActive >= 0 && rawActive < urls.length ? rawActive : 0;
    return SavedTabs(urls, active);
  }
}

/// The site name the tab chip shows for [url]: its host without `www.`, cut
/// to 14 characters like the other-site pop-up chips.
String tabChipLabel(String url) {
  var host = Uri.tryParse(url)?.host ?? '';
  if (host.startsWith('www.')) host = host.substring(4);
  if (host.isEmpty) return 'New tab';
  return host.length > 14 ? host.substring(0, 14) : host;
}
