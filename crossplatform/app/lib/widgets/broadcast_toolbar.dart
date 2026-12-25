import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:yourssh_snippets/yourssh_snippets.dart';
import '../providers/plugin_provider.dart';
import '../providers/terminal_layout_provider.dart';
import 'workspace_chrome.dart';

class WorkspaceRail extends StatelessWidget {
  const WorkspaceRail({
    super.key,
    required this.left,
    this.onSettings,
    this.monitorAvailable = true,
  });
  final bool left;
  final VoidCallback? onSettings;
  final bool monitorAvailable;

  @override
  Widget build(BuildContext context) {
    final layout = context.watch<TerminalLayoutProvider>();
    final snippets = context.watch<PluginProvider>().isEnabled(
      YourSSHSnippetsPlugin.pluginId,
    );
    return Container(
      width: 34,
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF101010),
        border: left
            ? const Border(right: workspaceDivider)
            : const Border(left: workspaceDivider),
      ),
      child: Column(
        children: [
          if (left) ...[
            WorkspaceButton(
              Icons.folder_open,
              'File workspace',
              layout.toggleFiles,
              selected: layout.filesVisible,
              extent: 32,
            ),
            WorkspaceButton(
              Icons.terminal,
              'Command bar',
              layout.toggleInputBar,
              selected: layout.inputBarVisible,
              extent: 32,
            ),
            if (snippets)
              WorkspaceButton(
                Icons.code,
                'Toggle Snippets Panel',
                layout.toggleSnippetsPanel,
                selected: layout.snippetsPanelVisible,
                extent: 32,
              ),
            const Spacer(),
            if (onSettings != null)
              WorkspaceButton(
                Icons.settings_outlined,
                'Settings',
                onSettings,
                extent: 32,
              ),
          ] else ...[
            if (monitorAvailable)
              WorkspaceButton(
                Icons.speed_outlined,
                'Monitor',
                () => layout.toggleSidePanel(SidePanel.monitor),
                selected: layout.monitorPanelVisible,
                extent: 32,
              ),
            WorkspaceButton(
              Icons.tune,
              'Toggle Terminal Settings',
              () => layout.toggleSidePanel(SidePanel.terminalConfig),
              selected: layout.configPanelVisible,
              extent: 32,
            ),
          ],
        ],
      ),
    );
  }
}

class BroadcastToolbar extends StatelessWidget {
  final VoidCallback? onSplitRight, onSplitDown, onClosePane, onMaximize;
  final bool maximized;
  final List<Widget> actions;
  const BroadcastToolbar({
    super.key,
    this.onSplitRight,
    this.onSplitDown,
    this.onClosePane,
    this.onMaximize,
    this.maximized = false,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final layout = context.watch<TerminalLayoutProvider>();
    return WorkspaceHeader(
      'Terminal',
      actions: [
        WorkspaceButton(
          Icons.vertical_split_outlined,
          'Split Right',
          onSplitRight,
        ),
        WorkspaceButton(
          Icons.horizontal_split_outlined,
          'Split Down',
          onSplitDown,
        ),
        if (layout.paneCount > 1)
          WorkspaceButton(
            Icons.cell_tower,
            'Broadcast',
            layout.toggleBroadcast,
            selected: layout.broadcastEnabled,
          ),
        ...actions,
      ],
      trailing: [
        if (onMaximize != null)
          WorkspaceButton(
            maximized ? Icons.fullscreen_exit : Icons.fullscreen,
            maximized ? 'Restore panels' : 'Maximize terminal',
            onMaximize,
            size: 17,
            extent: 22,
          ),
        if (onClosePane != null)
          WorkspaceButton(
            Icons.close,
            'Close Pane',
            onClosePane,
            size: 14,
            extent: 22,
          ),
      ],
    );
  }
}
