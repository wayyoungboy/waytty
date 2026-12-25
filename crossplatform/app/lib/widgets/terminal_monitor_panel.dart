import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:waytty_l10n/waytty_l10n.dart';
import '../models/ssh_session.dart';
import '../providers/session_provider.dart';
import '../providers/terminal_layout_provider.dart';
import 'server_monitor_sheet.dart';
import 'workspace_chrome.dart';
import 'keep_alive_offstage.dart';

class TerminalMonitorPanel extends StatelessWidget {
  const TerminalMonitorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final sessions = context.watch<SessionProvider>();
    final active = sessions.activeSession;
    final layout = context.read<TerminalLayoutProvider>();
    return ColoredBox(
      color: workspaceSurface,
      child: Column(
        children: [
          WorkspaceHeader(
            'Monitor',
            closeTitle: 'Close monitor',
            close: () => layout.toggleSidePanel(SidePanel.monitor),
            trailing: [
              WorkspaceButton(
                Icons.compress,
                'Reset monitor width',
                () => layout.resizeMonitor(278),
                size: 15,
              ),
            ],
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final session in sessions.sshSessions.where(
                  (s) => !s.isWatch,
                ))
                  KeepAliveOffstage(
                    key: ValueKey(session.id),
                    active: active?.id == session.id,
                    child: ServerMonitorSheet(
                      host: session.host,
                      sessionId: session.id,
                      embedded: true,
                    ),
                  ),
                if (active is! SshSession || active.isWatch)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: LText(
                        'Select a connected SSH session to monitor',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFFAAAAAA)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
