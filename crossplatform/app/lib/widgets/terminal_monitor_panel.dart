import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:waytty_l10n/waytty_l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'connection_layout.dart';
import 'monitor_cards.dart';
import '../models/ssh_session.dart';
import '../providers/session_provider.dart';
import '../providers/terminal_layout_provider.dart';
import 'server_monitor_sheet.dart';
import 'workspace_chrome.dart';
import 'keep_alive_offstage.dart';

class TerminalMonitorPanel extends StatefulWidget {
  const TerminalMonitorPanel({super.key});

  @override
  State<TerminalMonitorPanel> createState() => _TerminalMonitorPanelState();
}

class _TerminalMonitorPanelState extends State<TerminalMonitorPanel> {
  static const _key = 'waytty.monitor.sections.v1';
  List<MonitorSection> _sections = MonitorSection.values;
  bool _edited = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).get(_key);
      if (!mounted || _edited || saved is! List) return;
      final options = MonitorSection.values.asNameMap();
      final restored = saved
          .map((v) => options[v])
          .whereType<MonitorSection>()
          .toSet();
      if (restored.isNotEmpty) setState(() => _sections = restored.toList());
    } catch (e) {
      debugPrint('Cannot load monitor preferences: $e');
    }
  }

  Future<void> _configure() async {
    final next = await editConnectionLayout(
      context,
      title: 'Monitor cards',
      selected: _sections,
      options: MonitorSection.values,
      defaults: MonitorSection.values,
      label: (item) => item.label,
    );
    if (next == null || !mounted) return;
    _edited = true;
    setState(() => _sections = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(
        _key,
        next.map((item) => item.name).toList(),
      )) {
        throw StateError('write failed');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: LText('Could not save monitor preferences')),
        );
      }
    }
  }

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
                Icons.tune,
                'Monitor cards',
                _configure,
                size: 16,
              ),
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
                      sections: _sections,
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
