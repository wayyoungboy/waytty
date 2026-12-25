import 'package:waytty_l10n/waytty_l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:yourssh_snippets/yourssh_snippets.dart';
import '../models/audit_event.dart';
import '../models/local_session.dart';
import '../models/pane_tree.dart';
import '../util/terminal_split_actions.dart';
import '../models/telnet_session.dart';
import 'telnet_terminal_pane.dart';
import '../models/ssh_session.dart';
import '../models/terminal_session.dart';
import '../providers/plugin_provider.dart';
import '../providers/terminal_layout_provider.dart';
import '../providers/session_provider.dart';
import '../providers/shell_integration_provider.dart';
import '../services/audit_service.dart';
import '../services/ssh_service.dart';
import '../providers/share_provider.dart';
import 'local_terminal_pane.dart';
import 'terminal_view.dart';
import 'terminal_input_bar.dart';
import 'broadcast_toolbar.dart';
import 'terminal_config_panel.dart';
import 'terminal_snippets_panel.dart';
import 'terminal_monitor_panel.dart';
import 'terminal_file_workspace.dart';
import 'workspace_side_panel.dart';
import 'workspace_chrome.dart';
import 'record_button.dart';
import 'keep_alive_offstage.dart';

class SplitTerminalView extends StatefulWidget {
  static const _dividerColor = Color(0xFF808080);
  static const _dividerThickness = 4.0;
  static const _focusBorder = Color(0xFF22C55E);

  final VoidCallback? onNavigateToSettings;
  final List<Widget> toolbarActions;
  const SplitTerminalView({
    super.key,
    this.onNavigateToSettings,
    this.toolbarActions = const [],
  });

  @override
  State<SplitTerminalView> createState() => _SplitTerminalViewState();
}

class _SplitTerminalViewState extends State<SplitTerminalView> {
  bool _maximized = false;
  // Drafts never leave this workspace or follow a different session.
  final _drafts=<String,String>{};

  void _sendCommand(TerminalSession session, String command) {
    session.terminal.textInput(command);
  }

  void _broadcastCommand(
    BuildContext context,
    List<TerminalSession> sessions,
    String command,
    TerminalLayoutProvider layout, {
    required String sourceSessionId,
  }) {
    if (!layout.broadcastEnabled) return;
    for (final s in sessions) {
      s.terminal.textInput(command);
    }
    try {
      final audit = context.read<AuditService>();
      final cmd = command.endsWith('\n')
          ? command.substring(0, command.length - 1)
          : command;
      for (final s in sessions) {
        if (s.id == sourceSessionId) continue;
        audit.record(
          AuditEvent.now(
            type: AuditEventType.input,
            host: s is SshSession ? s.host : null,
            sessionId: s.id,
            command: cmd,
            meta: const {'source': 'input-bar-broadcast'},
          ),
        );
      }
    } on ProviderNotFoundException {
      // Tests pumped without audit wiring.
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.watch<TerminalLayoutProvider>();
    final snippetsEnabled = context.watch<PluginProvider>().isEnabled(
      YourSSHSnippetsPlugin.pluginId,
    );
    final sessionProvider = context.watch<SessionProvider>();
    final termSessions = sessionProvider.sessions
        .whereType<TerminalSession>()
        .toList();
    _drafts.removeWhere((id,_)=>!termSessions.any((s)=>s.id==id && _writable(s)));
    final activeRaw = sessionProvider.activeSession;
    final active = activeRaw is TerminalSession
        ? activeRaw
        : (termSessions.isNotEmpty ? termSessions[0] : null);

    if (termSessions.isEmpty || active == null) {
      return const Center(
        child: LText(
          "No active sessions",
          style: TextStyle(color: Color(0xFF555555)),
        ),
      );
    }

    // Bind the active terminal session into a pane group (singleton until split).
    // Defer provider writes out of build to avoid notifyListeners-during-build.
    final activeId = active.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final lp = context.read<TerminalLayoutProvider>();
      lp.ensureGroup(activeId);
      lp.activateSession(activeId);
    });
    layout.ensureGroup(
      activeId,
      notify: false,
    ); // first-frame bind without notify
    final group = layout.groupForSession(activeId) ?? layout.activeGroup;
    if (group == null) {
      return const Center(
        child: LText(
          "No active sessions",
          style: TextStyle(color: Color(0xFF555555)),
        ),
      );
    }

    final groupSessions = <TerminalSession>[
      for (final id in group.sessionIds)
        ...termSessions.where((s) => s.id == id),
    ];

    final ssh = active is SshSession && !active.isWatch;
    final showInput = layout.inputBarVisible && _canRunSnippetTarget(context);
    final showFiles = layout.filesVisible && !_maximized;
    final showMonitor = layout.monitorPanelVisible && ssh && !_maximized;
    final showSnippets =
        snippetsEnabled && layout.snippetsPanelVisible && !_maximized;
    final showConfig = layout.configPanelVisible && !_maximized;
    final center = Column(
      children: [
        BroadcastToolbar(
          onSplitRight: () => _split(context, SplitAxis.horizontal),
          onSplitDown: () => _split(context, SplitAxis.vertical),
          onClosePane: () => _closePane(context),
          onMaximize: () => setState(() => _maximized = !_maximized),
          maximized: _maximized,
          actions: [
            if (ssh && active.status == SessionStatus.connected)
              RecordButton(session: active),
            ...widget.toolbarActions,
          ],
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  bottom: showInput ? TerminalInputBar.barHeight : 0,
                ),
                child: _buildNode(
                  context,
                  group.root,
                  group,
                  groupSessions,
                  layout,
                ),
              ),
              if (showInput)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: TerminalInputBar(
                    key: ValueKey(active.id),
                    sessionId: active.id,
                    draft:_drafts[active.id]??'',
                    onDraftChanged:(text)=>_drafts[active.id]=text,
                    autofocus: false,
                    broadcast:
                        layout.broadcastEnabled && groupSessions.length > 1,
                    cwd: context.select<ShellIntegrationProvider, String?>(
                      (p) => p.cwdFor(active.id),
                    ),
                    listDir: ssh
                        ? (dir) => context.read<SshService>().listDirectory(
                            active.host,
                            dir,
                          )
                        : null,
                    onSubmit: (command) {
                      final current = context
                          .read<SessionProvider>()
                          .activeSession;
                      if (current?.id != active.id || !_writable(current)) {
                        return;
                      }
                      if (layout.broadcastEnabled && groupSessions.length > 1) {
                        _broadcastCommand(
                          context,
                          groupSessions.where(_writable).toList(),
                          command,
                          layout,
                          sourceSessionId: active.id,
                        );
                      } else {
                        _sendCommand(active, command);
                      }
                    },
                    onDismiss: layout.toggleInputBar,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return ColoredBox(
      color: workspaceSurface,
      child: Row(
        children: [
          if (!_maximized)
            WorkspaceRail(left: true, onSettings: widget.onNavigateToSettings),
          Expanded(
            key: const ValueKey('workspace-body'),
            child: LayoutBuilder(
              builder: (context, box) {
                final terminalMin = (box.maxWidth - 498).clamp(234.0, 282.0);
                final fixedRight = showConfig || showSnippets
                    ? WorkspaceSidePanel.panelWidth
                    : 0.0;
                final maxMonitor =
                    (box.maxWidth - terminalMin - (showFiles ? 245 : 0) - 5)
                        .clamp(248.0, 520.0);
                final monitorWidth = layout.monitorWidth.clamp(
                  248.0,
                  maxMonitor,
                );
                final right = showMonitor ? monitorWidth + 5 : fixedRight;
                final maxFiles = (box.maxWidth - right - terminalMin - 5).clamp(
                  240.0,
                  520.0,
                );
                final filesWidth = layout.filesWidth.clamp(240.0, maxFiles);
                final minWidth =
                    (showFiles ? filesWidth + 5 : 0) + right + terminalMin;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: box.maxWidth < minWidth ? minWidth : box.maxWidth,
                    height: box.maxHeight,
                    child: Row(
                      children: [
                        Offstage(
                          key: const ValueKey('terminal-files'),
                          offstage: !showFiles,
                          child: SizedBox(
                            width: filesWidth,
                            child: TerminalFileWorkspace(visible: showFiles),
                          ),
                        ),
                        if (showFiles)
                          WorkspaceDividerHandle(
                            key: const ValueKey('file-workspace-divider'),
                            onDrag: (delta) => layout.resizeFiles(
                              (filesWidth + delta).clamp(240.0, maxFiles),
                            ),
                          ),
                        Expanded(
                          key: const ValueKey('terminal-center'),
                          child: center,
                        ),
                        if (showSnippets)
                          TerminalSnippetsPanel(
                            canRun: _canRunSnippetTarget(context),
                            onRunSnippet: (snippet) =>
                                _runSnippetOnActive(context, snippet.command),
                            onClose: layout.toggleSnippetsPanel,
                          ),
                        if (showConfig)
                          TerminalConfigPanel(
                            onClose: () => layout.toggleSidePanel(
                              SidePanel.terminalConfig,
                            ),
                            onOpenSettings: widget.onNavigateToSettings,
                          ),
                        if (showMonitor)
                          WorkspaceDividerHandle(
                            key: const ValueKey('monitor-workspace-divider'),
                            onDrag: (delta) => layout.resizeMonitor(
                              (monitorWidth - delta).clamp(248.0, maxMonitor),
                            ),
                          ),
                        KeepAliveOffstage(
                          key: const ValueKey('terminal-monitor'),
                          active: showMonitor,
                          child: SizedBox(
                            width: monitorWidth,
                            child: const TerminalMonitorPanel(),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (!_maximized) WorkspaceRail(left: false, monitorAvailable: ssh),
        ],
      ),
    );
  }

  Future<void> _split(BuildContext context, SplitAxis axis) async {
    await TerminalSplitActions.splitFocused(context, axis);
  }

  void _closePane(BuildContext context) {
    if (TerminalSplitActions.closeFocusedPane(context)) return;
    final layout = context.read<TerminalLayoutProvider>();
    final sessions = context.read<SessionProvider>();
    final group = layout.activeGroup;
    if (group == null) {
      sessions.closeActive();
      return;
    }
    final ids = layout.removeGroup(group.id);
    sessions.closeSessions(ids.isEmpty ? [group.id] : ids);
  }

  bool _canRunSnippetTarget(BuildContext context) {
    return _writable(context.read<SessionProvider>().activeSession);
  }

  bool _writable(Object? active) {
    return switch (active) {
      SshSession s => !s.isWatch && s.status == SessionStatus.connected,
      LocalSession s => s.status == LocalSessionStatus.running,
      TelnetSession s => s.status == TelnetStatus.connected,
      _ => false,
    };
  }

  void _runSnippetOnActive(BuildContext context, String command) {
    if (!_canRunSnippetTarget(context)) return;
    (context.read<SessionProvider>().activeSession! as TerminalSession).terminal
        .textInput('$command\n');
  }

  Widget _buildNode(
    BuildContext context,
    PaneNode node,
    TerminalGroup group,
    List<TerminalSession> groupSessions,
    TerminalLayoutProvider layout,
  ) {
    return switch (node) {
      PaneLeaf leaf => _buildPane(context, leaf, group, groupSessions, layout),
      PaneBranch branch => _buildBranch(
        context,
        branch,
        group,
        groupSessions,
        layout,
      ),
    };
  }

  Widget _buildBranch(
    BuildContext context,
    PaneBranch branch,
    TerminalGroup group,
    List<TerminalSession> groupSessions,
    TerminalLayoutProvider layout,
  ) {
    return _BranchLayout(
      axis: branch.axis,
      ratio: branch.ratio,
      thickness: SplitTerminalView._dividerThickness,
      color: SplitTerminalView._dividerColor,
      onResize: (newRatio) => layout.resizeBranch(branch.id, newRatio),
      first: _buildNode(context, branch.first, group, groupSessions, layout),
      second: _buildNode(context, branch.second, group, groupSessions, layout),
    );
  }

  Widget _buildPane(
    BuildContext context,
    PaneLeaf leaf,
    TerminalGroup group,
    List<TerminalSession> groupSessions,
    TerminalLayoutProvider layout,
  ) {
    final session = groupSessions
        .where((s) => s.id == leaf.sessionId)
        .firstOrNull;
    if (session == null) return _buildEmptyPane();

    final focused = group.focusedPaneId == leaf.id;
    final multi = group.paneCount > 1;
    return Container(
      key: ValueKey('pane-${leaf.id}'),
      decoration: !multi
          ? null
          : BoxDecoration(
              border: Border.all(
                color: focused
                    ? SplitTerminalView._focusBorder
                    : const Color(0xFF2A2A2A),
                width: focused ? 2 : 1,
              ),
            ),
      child: Column(
        children: [
          if (multi)
            _PaneChrome(
              title: session.tabLabel,
              focused: focused,
              onFocus: () {
                layout.focusPane(leaf.id);
                context.read<SessionProvider>().setActive(session.id);
              },
              onClose: () {
                layout.focusPane(leaf.id);
                context.read<SessionProvider>().setActive(session.id);
                final closed = layout.closePane(leaf.id);
                if (closed != null) {
                  context.read<SessionProvider>().closeSession(closed);
                  final focus = layout.activeGroup?.focusedLeaf;
                  if (focus != null) {
                    context.read<SessionProvider>().setActive(focus.sessionId);
                  }
                } else {
                  _closePane(context);
                }
              },
            ),
          if (session is SshSession && session.isWatch)
            _WatchBanner(session: session),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                layout.focusPane(leaf.id);
                context.read<SessionProvider>().setActive(session.id);
              },
              child: _paneContent(context, session),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyPane() {
    return const Center(
      child: LText(
        "No session",
        style: TextStyle(color: Color(0xFF555555), fontSize: 13),
      ),
    );
  }

  Widget _paneContent(BuildContext context, TerminalSession session) {
    return switch (session) {
      TelnetSession() => TelnetTerminalPane(
        key: ValueKey(session.id),
        session: session,
      ),
      LocalSession() => LocalTerminalPane(
        key: ValueKey(session.id),
        session: session,
        onRestart: () =>
            context.read<SessionProvider>().restartLocalSession(session.id),
      ),
      SshSession() => SessionTerminalView(
        key: ValueKey(session.id),
        session: session,
      ),
      _ => throw UnsupportedError(
        'Unknown TerminalSession type: ${session.runtimeType}',
      ),
    };
  }
}

/// Renders a split with a draggable divider; reports ratio changes.
class _BranchLayout extends StatelessWidget {
  final SplitAxis axis;
  final double ratio;
  final double thickness;
  final Color color;
  final ValueChanged<double> onResize;
  final Widget first;
  final Widget second;

  const _BranchLayout({
    required this.axis,
    required this.ratio,
    required this.thickness,
    required this.color,
    required this.onResize,
    required this.first,
    required this.second,
  });

  @override
  Widget build(BuildContext context) {
    final isRow = axis == SplitAxis.horizontal;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxExtent =
            (isRow ? constraints.maxWidth : constraints.maxHeight) - thickness;
        final firstExtent = (maxExtent * ratio).clamp(
          maxExtent * 0.1,
          maxExtent * 0.9,
        );
        final secondExtent = maxExtent - firstExtent;

        Widget divider = MouseRegion(
          cursor: isRow
              ? SystemMouseCursors.resizeColumn
              : SystemMouseCursors.resizeRow,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: isRow
                ? (d) {
                    final next = (firstExtent + d.delta.dx) / maxExtent;
                    onResize(next);
                  }
                : null,
            onVerticalDragUpdate: !isRow
                ? (d) {
                    final next = (firstExtent + d.delta.dy) / maxExtent;
                    onResize(next);
                  }
                : null,
            child: ColoredBox(
              color: color.withValues(alpha: 0.35),
              child: SizedBox(
                width: isRow ? thickness : double.infinity,
                height: isRow ? double.infinity : thickness,
              ),
            ),
          ),
        );

        if (isRow) {
          return Row(
            children: [
              SizedBox(width: firstExtent, child: first),
              divider,
              SizedBox(width: secondExtent, child: second),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(height: firstExtent, child: first),
            divider,
            SizedBox(height: secondExtent, child: second),
          ],
        );
      },
    );
  }
}

class _PaneChrome extends StatelessWidget {
  final String title;
  final bool focused;
  final VoidCallback onFocus;
  final VoidCallback onClose;
  const _PaneChrome({
    required this.title,
    required this.focused,
    required this.onFocus,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final fg = focused ? const Color(0xFF22C55E) : const Color(0xFF888888);
    return GestureDetector(
      onTap: onFocus,
      child: Container(
        height: 24,
        color: focused ? const Color(0xFF1A2A1A) : const Color(0xFF141414),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Icon(Icons.terminal, size: 12, color: fg),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontSize: 11),
              ),
            ),
            Tooltip(
              message: tr(context, 'Close Pane'),
              child: InkWell(
                onTap: onClose,
                child: Icon(Icons.close, size: 14, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WatchBanner extends StatelessWidget {
  final SshSession session;
  const _WatchBanner({required this.session});

  @override
  Widget build(BuildContext context) {
    final share = context.watch<ShareProvider>();
    final hasControl = share.isGuest && share.hasControl;
    final sessionEnded = share.isGuest && share.sessionEnded;

    Color bg;
    Color fg;
    String label;

    if (sessionEnded) {
      bg = const Color(0xFF2A1A1A);
      fg = const Color(0xFFCC4444);
      label = 'Session ended by host';
    } else if (hasControl) {
      bg = const Color(0xFF1A2A1A);
      fg = const Color(0xFF22C55E);
      label = 'You have control';
    } else {
      bg = const Color(0xFF1A1A2A);
      fg = const Color(0xFF6699CC);
      label = 'Watching: ${session.watchedTitle ?? ''} · Read-only';
    }

    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
      child: Row(
        children: [
          Icon(Icons.screen_share_outlined, size: 12, color: fg),
          const SizedBox(width: 6),
          LText(label, style: TextStyle(color: fg, fontSize: 11)),
          const Spacer(),
          if (!sessionEnded)
            GestureDetector(
              onTap: () => context.read<ShareProvider>().leaveSession(),
              child: LText(
                "Leave",
                style: TextStyle(
                  color: fg.withValues(alpha: 0.7),
                  fontSize: 11,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
