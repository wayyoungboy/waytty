import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:waytty_l10n/waytty_l10n.dart';
import 'package:window_manager/window_manager.dart';
import '../models/app_session.dart';
import '../models/local_session.dart';
import '../models/shell_profile.dart';
import '../providers/session_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/terminal_layout_provider.dart';
import '../theme/app_theme.dart';
import 'notification_bell.dart';
import 'session_tab.dart';

enum NavSection {
  mcp,
  hosts,
  keychain,
  portForwarding,
  sftp,
  knownHosts,
  recordings,
  audit,
  settings,
  plugins,
}

class WorkspaceTabBar extends StatelessWidget {
  final List<AppSession> sessions;
  final AppSession? active;
  final NavSection nav;
  final bool viewingTerminal;
  final ValueChanged<NavSection> onNavSelect;
  final ValueChanged<String> onSessionTap;
  final VoidCallback onSearch;
  final VoidCallback onAddSession;
  final void Function({ShellProfile? profile, bool platformDefault})
  onAddLocalSession;
  final VoidCallback onShowUpdateDetails;
  final ValueChanged<String> onOpenSession;

  const WorkspaceTabBar({
    super.key,
    required this.onSearch,
    required this.sessions,
    required this.active,
    required this.nav,
    required this.viewingTerminal,
    required this.onNavSelect,
    required this.onSessionTap,
    required this.onAddSession,
    required this.onAddLocalSession,
    required this.onShowUpdateDetails,
    required this.onOpenSession,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.read<SessionProvider>();
    return Container(
      height: 44,
      color: const Color(0xFF303030),
      child: Row(
        children: [
          if (Platform.isMacOS) const SizedBox(width: 78),
          _PinnedTab(
            icon: Icons.link,
            label: tr(context, "连接"),
            active: nav == NavSection.hosts && !viewingTerminal,
            onTap: () => onNavSelect(NavSection.hosts),
          ),
          _PinnedTab(
            icon: Icons.terminal,
            label: tr(context, "本地终端"),
            active: viewingTerminal && active is LocalSession,
            onTap: () => onAddLocalSession(),
          ),
          _PinnedTab(
            icon: Icons.folder_open_outlined,
            label: tr(context, "SFTP"),
            active: nav == NavSection.sftp && !viewingTerminal,
            onTap: () => onNavSelect(NavSection.sftp),
          ),
          _PinnedTab(
            icon: Icons.build_outlined,
            label: tr(context, "工具"),
            active: nav == NavSection.plugins && !viewingTerminal,
            onTap: () => onNavSelect(NavSection.plugins),
          ),
          if (sessions.isEmpty)
            _AddTabBtn(onNewSsh: onAddSession, onNewLocal: onAddLocalSession),
          // Session tabs (scrollable, drag-reorderable)
          Expanded(
            child: DragToMoveArea(
              child: ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                itemCount: sessions.length,
                onReorderItem: provider.reorderSessionItem,
                itemBuilder: (context, index) {
                  final s = sessions[index];
                  final layout = context.read<TerminalLayoutProvider>();
                  final activeSession = active;
                  final activeGroupId = activeSession == null
                      ? null
                      : layout.groupForSession(activeSession.id)?.id;
                  final tabActive =
                      viewingTerminal &&
                      (s.id == activeSession?.id || s.id == activeGroupId);
                  return ReorderableDragStartListener(
                    key: ValueKey(s.id),
                    index: index,
                    child: SessionTab(
                      session: s,
                      isActive: tabActive,
                      provider: provider,
                      onTap: () => onSessionTap(s.id),
                    ),
                  );
                },
              ),
            ),
          ),
          if (sessions.isNotEmpty)
            _AddTabBtn(onNewSsh: onAddSession, onNewLocal: onAddLocalSession),
          IconButton(
            tooltip: tr(context, 'Global search'),
            icon: const Icon(Icons.search, size: 17),
            onPressed: onSearch,
          ),
          IconButton(
            tooltip: tr(context, "设置"),
            icon: const Icon(Icons.settings_outlined, size: 17),
            onPressed: () => onNavSelect(NavSection.settings),
          ),
          NotificationBellBtn(
            onShowUpdateDetails: onShowUpdateDetails,
            onOpenSession: onOpenSession,
          ),
        ],
      ),
    );
  }
}

class _PinnedTab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _PinnedTab({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, right: 8),
    child: Material(
      color: active ? Colors.black : Colors.transparent,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
      child: Semantics(
        selected: active,
        child: IconButton(
          style: IconButton.styleFrom(
            minimumSize: const Size(32, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          tooltip: label,
          onPressed: onTap,
          iconSize: 17,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 34),
          color: active ? AppColors.accent : Colors.white,
          icon: Icon(icon),
        ),
      ),
    ),
  );
}

class _AddTabBtn extends StatefulWidget {
  final VoidCallback onNewSsh;
  final void Function({ShellProfile? profile, bool platformDefault}) onNewLocal;
  const _AddTabBtn({required this.onNewSsh, required this.onNewLocal});

  @override
  State<_AddTabBtn> createState() => _AddTabBtnState();
}

class _AddTabBtnState extends State<_AddTabBtn> {
  bool _hovered = false;

  Future<void> _showAddMenu() async {
    // Same set as the Settings dropdown: platform default + detected + custom.
    final profiles = context.read<SettingsProvider>().allShellProfiles;
    final box = context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset(0, box.size.height));
    final result = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        origin.dx + 1,
        origin.dy + 1,
      ),
      color: const Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      items: [
        const PopupMenuItem(
          value: 'ssh',
          child: Row(
            children: [
              Icon(Icons.dns_outlined, size: 14, color: Color(0xFFAAAAAA)),
              SizedBox(width: 8),
              LText(
                "新建 SSH 连接",
                style: TextStyle(color: Color(0xFFCCCCCC), fontSize: 13),
              ),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'local',
          child: Row(
            children: [
              Icon(Icons.laptop_mac, size: 14, color: Color(0xFFAAAAAA)),
              SizedBox(width: 8),
              LText(
                "新建本地终端",
                style: TextStyle(color: Color(0xFFCCCCCC), fontSize: 13),
              ),
            ],
          ),
        ),
        if (profiles.isNotEmpty) const PopupMenuDivider(height: 4),
        if (profiles.isNotEmpty)
          const PopupMenuItem(
            value: 'shell:$kPlatformDefaultShellId',
            child: Row(
              children: [
                Icon(Icons.terminal, size: 14, color: Color(0xFFAAAAAA)),
                SizedBox(width: 8),
                LText(
                  "Platform default shell",
                  style: TextStyle(color: Color(0xFFCCCCCC), fontSize: 13),
                ),
              ],
            ),
          ),
        for (final s in profiles)
          PopupMenuItem(
            value: 'shell:${s.id}',
            child: Row(
              children: [
                const Icon(Icons.terminal, size: 14, color: Color(0xFFAAAAAA)),
                const SizedBox(width: 8),
                Text(
                  s.name,
                  style: const TextStyle(
                    color: Color(0xFFCCCCCC),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (result == null || !mounted) return;
    if (result == 'ssh') {
      widget.onNewSsh();
    } else if (result == 'local') {
      widget.onNewLocal();
    } else if (result == 'shell:$kPlatformDefaultShellId') {
      widget.onNewLocal(platformDefault: true);
    } else if (result.startsWith('shell:')) {
      final id = result.substring('shell:'.length);
      widget.onNewLocal(profile: profiles.firstWhere((s) => s.id == id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(context, 'New tab'),
      child: Padding(
        padding: const EdgeInsets.only(top: 10, right: 4),
        child: Material(
          color: _hovered ? const Color(0xFF626262) : const Color(0xFF484848),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
          child: InkWell(
            onHover: (v) => setState(() => _hovered = v),
            onTap: _showAddMenu,
            child: const SizedBox(
              width: 32,
              height: 34,
              child: Icon(Icons.add, size: 18, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
