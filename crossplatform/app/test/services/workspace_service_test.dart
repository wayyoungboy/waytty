import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourssh/providers/terminal_layout_provider.dart';
import 'package:yourssh/services/workspace_service.dart';

import 'package:yourssh/models/host.dart';
import 'package:yourssh/models/pane_tree.dart';
import 'package:yourssh/models/ssh_session.dart';
import 'package:yourssh/models/local_session.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('WorkspaceSnapshot.toJson / fromJson', () {
    test('round-trips all fields', () {
      const snap = WorkspaceSnapshot(
        hostIds: ['id-1', 'id-2'],
        activeHostId: 'id-1',
        layout: SplitLayout.horizontal,
        inputBarVisible: true,
      );
      final restored = WorkspaceSnapshot.fromJson(snap.toJson());
      expect(restored.hostIds, snap.hostIds);
      expect(restored.activeHostId, snap.activeHostId);
      expect(restored.layout, snap.layout);
      expect(restored.inputBarVisible, snap.inputBarVisible);
    });

    test('fromJson: missing activeHostId → null', () {
      final snap = WorkspaceSnapshot.fromJson({
        'hostIds': <String>[],
        'layout': 'single',
        'inputBarVisible': false,
      });
      expect(snap.activeHostId, isNull);
    });

    test('fromJson: unknown layout → SplitLayout.single', () {
      final snap = WorkspaceSnapshot.fromJson({
        'hostIds': <String>[],
        'activeHostId': null,
        'layout': 'unknown_value',
        'inputBarVisible': false,
      });
      expect(snap.layout, SplitLayout.single);
    });

    test('fromJson: missing inputBarVisible → false', () {
      final snap = WorkspaceSnapshot.fromJson({
        'hostIds': <String>[],
        'activeHostId': null,
        'layout': 'single',
      });
      expect(snap.inputBarVisible, isFalse);
    });
  });

  test(
    'nested panes retain focus, distinct directories and panel sizes',
    () async {
      final host = Host(label: 'demo', host: 'example.org', username: 'a');
      final sessions = [
        for (final id in ['a', 'b', 'c'])
          SshSession(host: host, id: id)..lastDirectory = '/$id',
      ];
      final layout = TerminalLayoutProvider.desktop()
        ..activateSession('a')
        ..splitFocused(axis: SplitAxis.horizontal, newSessionId: 'b')
        ..activateSession('b')
        ..splitFocused(axis: SplitAxis.vertical, newSessionId: 'c')
        ..resizeFiles(372)
        ..resizeMonitor(321)
        ..toggleFiles();
      final snapshot = WorkspaceSnapshot.capture(
        sessions: sessions,
        layout: layout,
        activeId: 'c',
        rememberPaths: true,
        includeLocal: false,
      );
      await WorkspaceService().save(snapshot);
      final loaded = (await WorkspaceService().load())!;
      expect(loaded.tabs.single.root.sessionIds, ['a', 'b', 'c']);
      expect(loaded.panes['b']!.directory, '/b');
      expect(loaded.panes['c']!.matches(host.copyWith(port: 2222)), isFalse);
      expect(loaded.panes['c']!.matches(host.copyWith(label: 'new')), isTrue);
      final restored = TerminalLayoutProvider.desktop();
      loaded.applyPanels(restored);
      expect(restored.filesWidth, 372);
      expect(restored.filesVisible, isFalse);
      expect(restored.monitorWidth, 321);
      expect(
        loaded.restoreGroups(restored, {'a': '1', 'b': '2', 'c': '3'}),
        '3',
      );
      expect(restored.activeGroup!.focusedLeaf!.sessionId, '3');
      restored.detachSession('1');
      expect(restored.isTabVisible('2'), isTrue);
      expect(restored.isTabVisible('3'), isFalse);
      expect(restored.activeGroup!.paneCount, 2);
      final partial = TerminalLayoutProvider();
      loaded.restoreGroups(partial, {'c': '4'});
      expect(partial.activeGroup!.paneCount, 1);
      expect(partial.isTabVisible('4'), isTrue);
    },
  );

  test(
    'local root is opt-in and can be dropped without losing an SSH child',
    () {
      final ssh = SshSession(
        host: Host(label: 'demo', host: 'example.org', username: 'demo'),
      )..lastDirectory = '/app';
      final local = LocalSession(terminal: ssh.terminal);
      final layout = TerminalLayoutProvider()
        ..activateSession(local.id)
        ..splitFocused(axis: SplitAxis.horizontal, newSessionId: ssh.id);
      WorkspaceSnapshot capture(bool localEnabled) => WorkspaceSnapshot.capture(
        sessions: [local, ssh],
        layout: layout,
        activeId: local.id,
        rememberPaths: false,
        includeLocal: localEnabled,
      );
      final filtered = WorkspaceSnapshot.fromJson(capture(false).toJson());
      expect(filtered.tabs.single.root.sessionIds, [ssh.id]);
      expect(filtered.panes[ssh.id]!.directory, isNull);
      expect(capture(true).panes[local.id]!.profileId, isNotNull);
      expect(
        () => WorkspaceSnapshot.fromJson({...filtered.toJson(), 'tabs': []}),
        throwsFormatException,
      );
      expect(SshSession.usableDirectory('relative'), isNull);
      expect(SshSession.usableDirectory('/tmp\nexit'), isNull);
    },
  );

  group('WorkspaceService', () {
    test('load returns null when key absent', () async {
      expect(await WorkspaceService().load(), isNull);
    });

    test('save then load round-trips snapshot', () async {
      const snap = WorkspaceSnapshot(
        hostIds: ['a', 'b'],
        activeHostId: 'a',
        layout: SplitLayout.vertical,
        inputBarVisible: false,
      );
      await WorkspaceService().save(snap);
      final loaded = await WorkspaceService().load();
      expect(loaded?.hostIds, ['a', 'b']);
      expect(loaded?.layout, SplitLayout.vertical);
      expect(loaded?.activeHostId, 'a');
    });

    test('clear makes load return null', () async {
      await WorkspaceService().save(
        const WorkspaceSnapshot(
          hostIds: ['x'],
          activeHostId: null,
          layout: SplitLayout.single,
          inputBarVisible: false,
        ),
      );
      await WorkspaceService().clear();
      expect(await WorkspaceService().load(), isNull);
    });

    test('load returns null for malformed JSON', () async {
      SharedPreferences.setMockInitialValues({
        'workspace_snapshot': 'not-valid-json{{',
      });
      expect(await WorkspaceService().load(), isNull);
    });
  });
}
