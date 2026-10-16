import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourssh/services/workspace_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('portable workspace round trip excludes machine credentials and paths', () async {
    SharedPreferences.setMockInitialValues({
      'waytty.notes.v1': '[{"title":"中文"}]',
      'yourssh.snippets': '[{"label":"查看文件","command":"ls -al"}]',
      'yourssh.pinned_groups': ['生产/数据库'],
      'recordingPath': '/private/machine/path',
      'ai_config_openai_key': 'not-a-real-key',
    });
    final snapshot = await WorkspaceSync.snapshot();
    expect(snapshot.keys, unorderedEquals(['groups', 'snippets']));
    expect(snapshot.containsKey('notes'), isFalse);
    SharedPreferences.setMockInitialValues({});
    await WorkspaceSync.restore(snapshot);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('yourssh.pinned_groups'), ['生产/数据库']);
    expect(prefs.getString('yourssh.snippets'), '[{"label":"查看文件","command":"ls -al"}]');
    expect(prefs.getString('waytty.notes.v1'), isNull);
  });
  test('older snapshots may still carry notes and those notes are ignored', () async {
    SharedPreferences.setMockInitialValues({});
    await WorkspaceSync.restore({
      'notes': '[{"id":"1","title":"旧笔记","body":"","modifiedAt":"2026-01-01T00:00:00.000"}]',
      'groups': ['生产/数据库'],
      'snippets': '[{"label":"查看文件","command":"ls -al"}]',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('yourssh.pinned_groups'), ['生产/数据库']);
    expect(prefs.getString('waytty.notes.v1'), isNull);
  });
  test('invalid snapshot is rejected before writing any keys', () async {
    SharedPreferences.setMockInitialValues({'yourssh.pinned_groups': ['keep']});
    await expectLater(WorkspaceSync.restore({'groups': [], 'snippets': '{}'}), throwsFormatException);
    expect((await SharedPreferences.getInstance()).getStringList('yourssh.pinned_groups'), ['keep']);
  });
}
