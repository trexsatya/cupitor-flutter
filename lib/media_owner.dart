/// Which page the headphone and lock-screen keys control: the language page
/// or one of the browser tabs.
///
/// The owner is the source that most recently STARTED audible playback. A
/// source that keeps reporting that it is playing doesn't take the keys back
/// from a newer one, and pausing or muting the owner keeps it the owner, so
/// the play key can start it again.
library;

import 'tab_media.dart';

/// The language page (dialog1) as a media source.
const String kLanguagePageSource = 'language';

/// A browser tab as a media source.
String tabMediaSource(int tabId) => 'tab:$tabId';

/// The tab id in a [tabMediaSource], or null for the language page, nobody,
/// or anything else.
int? tabIdOfMediaSource(String? source) {
  if (source == null || !source.startsWith('tab:')) return null;
  return int.tryParse(source.substring(4));
}

class MediaOwnerTracker {
  final Map<String, bool> _playing = {};
  final Map<String, int> _startedAt = {};
  int _starts = 0;
  String? _owner;

  String? get owner => _owner;

  /// Records what [source] says it is doing now. Only a change from not
  /// playing to playing audibly counts as a start.
  void report(String source, {required bool audiblePlaying}) {
    final wasPlaying = _playing[source] ?? false;
    _playing[source] = audiblePlaying;
    if (audiblePlaying && !wasPlaying) {
      _startedAt[source] = ++_starts;
      _owner = source;
    }
  }

  /// [source] is gone, for example a closed tab. If it owned the keys, they
  /// go to the most recently started source that is still playing, or to
  /// nobody.
  void remove(String source) {
    _playing.remove(source);
    _startedAt.remove(source);
    if (_owner != source) return;
    String? next;
    var latest = -1;
    _playing.forEach((s, playing) {
      final at = _startedAt[s] ?? -1;
      if (playing && at > latest) {
        latest = at;
        next = s;
      }
    });
    _owner = next;
  }
}

/// The page script a headphone or lock-screen [key] runs in a tab that owns
/// the keys, or null for a key tabs ignore. Key names are the ones
/// MainActivity.kt sends over the media keys channel.
String? tabMediaJsForKey(String key) {
  switch (key) {
    case 'play_pause':
      return tabMediaCommandJs(TabMediaCommand.toggle);
    case 'play':
      return tabMediaCommandJs(TabMediaCommand.play);
    case 'pause':
    case 'stop':
      return tabMediaCommandJs(TabMediaCommand.pause);
    case 'previous':
    case 'rewind':
      return tabMediaSeekJs(-10);
    case 'next':
    case 'fast_forward':
      return tabMediaSeekJs(10);
  }
  return null;
}
