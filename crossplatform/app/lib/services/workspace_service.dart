import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/terminal_layout_provider.dart';
import '../models/host.dart';
import '../models/pane_tree.dart';
import '../models/ssh_session.dart';
import '../models/local_session.dart';
import '../models/terminal_session.dart';
import '../models/shell_profile.dart';
import '../util/terminal_split_actions.dart' show kMaxTerminalSessions;

class SavedPane {
  final String? hostId, endpoint, directory, profileId;
  const SavedPane({this.hostId, this.endpoint, this.directory, this.profileId});
  Map<String, dynamic> toJson() => {
    if (hostId != null) 'hostId': hostId,
    if (endpoint != null) 'endpoint': endpoint,
    if (directory != null) 'directory': directory,
    if (profileId != null) 'profileId': profileId,
  };

  factory SavedPane.fromJson(Map<String, dynamic> map) {
    final host = map['hostId'] as String?;
    final profile = map['profileId'] as String?;
    if ((host == null) == (profile == null) ||
        (host != null && map['endpoint'] is! String)) {
      throw const FormatException('Invalid workspace pane');
    }
    return SavedPane(
      hostId: host,
      endpoint: map['endpoint'] as String?,
      directory: SshSession.usableDirectory(map['directory'] as String?),
      profileId: profile,
    );
  }
  bool matches(Host? host) =>
      host != null &&
      host.protocol == HostProtocol.ssh &&
      host.id == hostId &&
      host.workspaceKey == endpoint;
}

class SavedTab {
  final PaneNode root;
  final String focus;
  const SavedTab(this.root, this.focus);
  Map<String, dynamic> toJson() => {'root': root.toJson(), 'focus': focus};
  factory SavedTab.fromJson(Map<String, dynamic> map) => SavedTab(
    PaneNode.fromJson(map['root'] as Map<String, dynamic>),
    map['focus'] as String,
  );

  /// Substitute new session ids, collapsing branches where a host was removed.
  static PaneNode? remap(PaneNode node, Map<String, String> ids) {
    if (node is PaneLeaf) {
      final id = ids[node.sessionId];
      return id == null ? null : node.copyWith(sessionId: id);
    }
    final branch = node as PaneBranch;
    final first = remap(branch.first, ids);
    final second = remap(branch.second, ids);
    if (first == null) return second;
    if (second == null) return first;
    return branch.copyWith(
      first: first,
      second: second,
      ratio: PaneTreeOps.clampRatio(branch.ratio),
    );
  }
}

class WorkspaceSnapshot {
  final List<String> hostIds;
  final String? activeHostId;
  final SplitLayout layout;
  final bool inputBarVisible;
  final List<SavedTab> tabs;
  final Map<String, SavedPane> panes;
  final String? activePane;
  final bool filesVisible, monitorVisible;
  final double filesWidth, monitorWidth;
  final bool legacy;

  const WorkspaceSnapshot({
    required this.hostIds,
    required this.activeHostId,
    required this.layout,
    required this.inputBarVisible,
    this.filesVisible = true,
    this.monitorVisible = true,
    this.filesWidth = 324,
    this.monitorWidth = 278,
    this.tabs = const [],
    this.panes = const {},
    this.activePane,
    this.legacy = true,
  });

  Map<String, dynamic> toJson() => {
    if (!legacy) ...{
      'version': 2,
      'tabs': [for (final tab in tabs) tab.toJson()],
      'panes': panes.map((id, pane) => MapEntry(id, pane.toJson())),
      'activePane': activePane,
      'filesVisible': filesVisible,
      'monitorVisible': monitorVisible,
      'filesWidth': filesWidth,
      'monitorWidth': monitorWidth,
    },
    'hostIds': hostIds,
    'activeHostId': activeHostId,
    'layout': layout.name,
    'inputBarVisible': inputBarVisible,
  };

  factory WorkspaceSnapshot.capture({
    required List<AppSession> sessions,
    required TerminalLayoutProvider layout,
    required String? activeId,
    required bool rememberPaths,
    required bool includeLocal,
  }) {
    final panes = <String, SavedPane>{};
    for (final session in sessions) {
      if (panes.length >= kMaxTerminalSessions) break;
      if (session is SshSession && !session.isWatch) {
        panes[session.id] = SavedPane(
          hostId: session.host.id,
          endpoint: session.host.workspaceKey,
          directory: rememberPaths ? session.resumeDirectory : null,
        );
      } else if (includeLocal &&
          session is LocalSession &&
          session.status == LocalSessionStatus.running) {
        panes[session.id] = SavedPane(
          profileId: session.profile?.id ?? kPlatformDefaultShellId,
        );
      }
    }
    final tabs = <SavedTab>[];
    final keep = {for (final id in panes.keys) id: id};
    // A hidden child can be the only restorable pane in a mixed local/SSH tab.
    final visited = <String>{};
    for (final session in sessions) {
      final id = session.id;
      final group = layout.groupForSession(id);
      if (!visited.add(group?.id ?? id)) continue;
      if (group == null && !panes.containsKey(id)) continue;
      final root = group == null
          ? PaneLeaf(id: id, sessionId: id)
          : SavedTab.remap(group.root, keep);
      if (root != null) {
        final focus = group?.focusedLeaf?.sessionId;
        tabs.add(SavedTab(root, keep[focus] ?? root.sessionIds.first));
      }
    }
    return WorkspaceSnapshot(
      legacy: false,
      hostIds: panes.values.map((p) => p.hostId).whereType<String>().toList(),
      activeHostId: panes[activeId]?.hostId,
      layout: layout.layout,
      inputBarVisible: layout.inputBarVisible,
      activePane: activeId,
      panes: panes,
      tabs: tabs,
      filesVisible: layout.filesVisible,
      monitorVisible: layout.monitorPanelVisible,
      filesWidth: layout.filesWidth,
      monitorWidth: layout.monitorWidth,
    );
  }

  void applyPanels(TerminalLayoutProvider layout) {
    if (inputBarVisible != layout.inputBarVisible) layout.toggleInputBar();
    if (legacy) return;
    if (filesVisible != layout.filesVisible) layout.toggleFiles();
    if (monitorVisible != layout.monitorPanelVisible) {
      layout.toggleSidePanel(SidePanel.monitor);
    }
    layout.resizeFiles(filesWidth);
    layout.resizeMonitor(monitorWidth);
  }

  String? restoreGroups(
    TerminalLayoutProvider layout,
    Map<String, String> fresh,
  ) {
    for (final tab in tabs) {
      final root = SavedTab.remap(tab.root, fresh);
      if (root != null) layout.restoreGroup(root, fresh[tab.focus]);
    }
    final target = fresh[activePane] ?? fresh.values.firstOrNull;
    if (target != null) layout.activateSession(target);
    return target;
  }

  factory WorkspaceSnapshot.fromJson(Map<String, dynamic> json) {
    final legacy = json['version'] == null;
    if (!legacy && json['version'] != 2) {
      throw const FormatException('Unknown workspace');
    }
    final raw = legacy
        ? <String, dynamic>{}
        : json['panes'] as Map<String, dynamic>;
    if (raw.length > kMaxTerminalSessions) {
      throw const FormatException('Too many panes');
    }
    final panes = raw.map(
      (id, value) =>
          MapEntry(id, SavedPane.fromJson(value as Map<String, dynamic>)),
    );
    final tabs = legacy
        ? <SavedTab>[]
        : [
            for (final item in json['tabs'] as List)
              SavedTab.fromJson(item as Map<String, dynamic>),
          ];
    final ids = tabs.expand((t) => t.root.sessionIds).toList();
    if (ids.length != panes.length ||
        !setEquals(ids.toSet(), panes.keys.toSet())) {
      throw const FormatException('Invalid workspace tree');
    }
    return WorkspaceSnapshot(
      legacy: legacy,
      activePane: json['activePane'] as String?,
      panes: panes,
      tabs: tabs,
      filesVisible: json['filesVisible'] as bool? ?? true,
      monitorVisible: json['monitorVisible'] as bool? ?? true,
      filesWidth: (json['filesWidth'] as num?)?.toDouble() ?? 324,
      monitorWidth: (json['monitorWidth'] as num?)?.toDouble() ?? 278,
      hostIds: List<String>.from(json['hostIds'] as List),
      activeHostId: json['activeHostId'] as String?,
      layout: SplitLayout.values.firstWhere(
        (e) => e.name == json['layout'],
        orElse: () => SplitLayout.single,
      ),
      inputBarVisible: (json['inputBarVisible'] as bool?) ?? false,
    );
  }
}

class WorkspaceService {
  static const _key = 'workspace_snapshot';

  Future<void> save(WorkspaceSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(snapshot.toJson()));
  }

  Future<WorkspaceSnapshot?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      return WorkspaceSnapshot.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (e) {
      debugPrint('[WorkspaceService] malformed snapshot, ignoring: $e');
      return null;
    }
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
