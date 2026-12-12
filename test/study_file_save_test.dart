import 'dart:convert';

import 'package:cupitor/study_file_save.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String message(Map<String, Object?> body) => jsonEncode(body);

  test('a request from the study page names the file and carries its text', () {
    final request = StudyFileSaveRequest.parse(
        message({'id': '1', 'name': 'Food - Cupitor playlist.json', 'text': '{"cards":[]}'}))!;
    expect(request.id, '1');
    expect(request.fileName, 'Food - Cupitor playlist.json');
    expect(request.text, '{"cards":[]}');
  });

  test('anything else is not a request', () {
    for (final bad in [
      'not json',
      '[]',
      message({'name': 'a.json', 'text': 'x'}),
      message({'id': '', 'name': 'a.json', 'text': 'x'}),
      message({'id': '1', 'name': 7, 'text': 'x'}),
      message({'id': '1', 'name': 'a.json'}),
      message({'id': '1', 'name': 'a.json', 'text': 'x' * (StudyFileSaveRequest.maxBytes + 1)}),
    ]) {
      expect(StudyFileSaveRequest.parse(bad), isNull, reason: bad.length > 80 ? 'too big' : bad);
    }
  });

  test('the file name is only a name: no folders or odd characters', () {
    expect(StudyFileSaveRequest.safeFileName('../../etc/passwd'), 'passwd');
    expect(StudyFileSaveRequest.safeFileName(r'C:\Users\x\notes.txt'), 'notes.txt');
    expect(StudyFileSaveRequest.safeFileName('a:b*c?"<>|\n.json'), 'abc.json');
    expect(StudyFileSaveRequest.safeFileName('...hidden'), 'hidden');
    expect(StudyFileSaveRequest.safeFileName('  '), 'Cupitor file.txt');
    expect(StudyFileSaveRequest.safeFileName('${'n' * 200}.json').length, 120);
  });

  test('the reply tells the page how the save went, with values quoted safely', () {
    final request = StudyFileSaveRequest('a"b', 'x.json', '');
    expect(request.replyScript('saved'),
        r'window.cupitorFileSaved && window.cupitorFileSaved("a\"b", "saved")');
  });

  test('the page can ask how much one save may carry', () {
    expect(StudyFileSaveRequest.limitsReplyScript(message({'id': 'q1', 'op': 'limits'})),
        'window.cupitorFileSaveLimit && window.cupitorFileSaveLimit("q1", ${StudyFileSaveRequest.maxBytes})');
    expect(StudyFileSaveRequest.maxBytes, greaterThanOrEqualTo(50 * 1000 * 1000));
    for (final other in ['not json', message({'op': 'limits'}), message({'id': '1', 'name': 'a', 'text': 'b'})]) {
      expect(StudyFileSaveRequest.limitsReplyScript(other), isNull);
    }
  });
}
