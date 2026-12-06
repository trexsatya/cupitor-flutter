import 'dart:convert';

/// The study page's `FileSaveBridge`: the page asks the app to save a text
/// file (such as a file for an AI chat) and the app shows its own save
/// dialog, since the web view cannot save downloads.
///
/// Message: `{"id": "…", "name": "file.json", "text": "…"}`.
/// Reply: `window.cupitorFileSaved(id, status)` with status `saved`,
/// `cancelled` or `failed`.
class StudyFileSaveRequest {
  StudyFileSaveRequest(this.id, this.fileName, this.text);

  final String id;
  final String fileName;
  final String text;

  /// Larger than any file the page hands over for an AI chat.
  static const maxBytes = 5 * 1000 * 1000;

  /// The request in [message], or null when it is not a usable one.
  static StudyFileSaveRequest? parse(String message) {
    Object? body;
    try {
      body = jsonDecode(message);
    } catch (_) {
      return null;
    }
    if (body is! Map) return null;
    final id = body['id'], name = body['name'], text = body['text'];
    if (id is! String || id.isEmpty || id.length > 64) return null;
    if (name is! String || text is! String) return null;
    if (utf8.encode(text).length > maxBytes) return null;
    return StudyFileSaveRequest(id, safeFileName(name), text);
  }

  /// The page names the file, but only the name: no folders, no control
  /// characters, nothing that could point the save dialog elsewhere.
  static String safeFileName(String name) {
    final last = name.split(RegExp(r'[/\\]')).last;
    final cleaned = last
        .replaceAll(RegExp(r'[\x00-\x1F\x7F:*?"<>|]'), '')
        .trim()
        .replaceFirst(RegExp(r'^\.+'), '');
    if (cleaned.isEmpty) return 'Cupitor file.txt';
    return cleaned.length > 120 ? cleaned.substring(cleaned.length - 120) : cleaned;
  }

  /// The script that tells the page how the save went.
  String replyScript(String status) =>
      'window.cupitorFileSaved && window.cupitorFileSaved(${jsonEncode(id)}, ${jsonEncode(status)})';
}
