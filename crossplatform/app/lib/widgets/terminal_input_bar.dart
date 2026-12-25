import 'package:waytty_l10n/waytty_l10n.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/audit_event.dart';
import '../providers/command_history_provider.dart';
import '../providers/session_provider.dart';
import '../services/audit_service.dart';
import '../services/path_completion.dart';
import 'suggestion_popup.dart';
import 'workspace_chrome.dart';

class TerminalInputBar extends StatefulWidget {
  static const barHeight = 40.0;
  final String sessionId;
  final String draft;
  final ValueChanged<String>? onDraftChanged;
  final void Function(String command) onSubmit;
  final VoidCallback onDismiss;
  final bool autofocus, broadcast;

  /// Current shell-integration cwd (null when unknown) — enables cwd-aware
  /// path completion.
  final String? cwd;

  /// Lists a remote directory for path completion. null disables it.
  final Future<List<String>> Function(String dir)? listDir;

  const TerminalInputBar({
    super.key,
    required this.sessionId,
    required this.onSubmit,
    required this.onDismiss,
    this.draft = '',
    this.onDraftChanged,
    this.autofocus = true,
    this.broadcast = false,
    this.cwd,
    this.listDir,
  });

  @override
  State<TerminalInputBar> createState() => _TerminalInputBarState();
}

class _TerminalInputBarState extends State<TerminalInputBar> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<String> _suggestions = [];
  int _selectedIndex = -1;
  Timer? _debounce;
  int _completionSeq = 0;
  bool _filling = false;
  String? _beforeHistory;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.draft;
    _controller.selection = TextSelection.collapsed(
      offset: widget.draft.length,
    );
    context.read<CommandHistoryProvider>().resetCursor(widget.sessionId);
    if (widget.autofocus) _focus.requestFocus();
    _controller.addListener(_onTextChanged);
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) {
      _debounce?.cancel();
      _completionSeq++;
      setState(() {
        _suggestions = [];
        _selectedIndex = -1;
      });
    }
  }

  void _onTextChanged() {
    final text = _controller.text;
    widget.onDraftChanged?.call(text);
    if (_filling) return;
    _beforeHistory = null;
    final history = context.read<CommandHistoryProvider>();
    history.resetCursor(widget.sessionId);
    final plan = planPathCompletion(text, widget.cwd);
    if (plan == null || widget.listDir == null) {
      // Invalidate any in-flight path-completion timer so a late result can't
      // overwrite these history suggestions.
      _debounce?.cancel();
      _completionSeq++;
      setState(() {
        _suggestions = history
            .suggestions(widget.sessionId, text)
            .take(8)
            .toList();
        _selectedIndex = -1;
      });
      return;
    }
    // Path completion: list the remote dir (debounced + stale-guarded).
    _debounce?.cancel();
    setState(() {
      _suggestions = [];
      _selectedIndex = -1;
    });
    final seq = ++_completionSeq;
    _debounce = Timer(const Duration(milliseconds: 120), () async {
      List<String> entries;
      try {
        entries = await widget.listDir!(plan.dir);
      } catch (_) {
        entries = const [];
      }
      if (!mounted || seq != _completionSeq) return; // stale keystroke
      setState(() {
        _suggestions = mergePathSuggestions(
          text,
          plan,
          entries,
        ).take(8).toList();
        _selectedIndex = -1;
      });
    });
  }

  void _submit(String command) {
    if (command.trim().isEmpty) return;
    context.read<CommandHistoryProvider>().recordCommand(
      widget.sessionId,
      command,
    );
    try {
      final audit = context.read<AuditService>();
      final host = context.read<SessionProvider>().hostForSession(
        widget.sessionId,
      );
      audit.record(
        AuditEvent.now(
          type: AuditEventType.input,
          host: host,
          sessionId: widget.sessionId,
          command: command,
          meta: const {'source': 'input-bar'},
        ),
      );
    } on ProviderNotFoundException {
      // Panes pumped without audit wiring (tests).
    }
    widget.onSubmit('$command\n');
    _controller.clear();
    _focus.requestFocus();
    setState(() {
      _suggestions = [];
      _selectedIndex = -1;
    });
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || !_controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final provider = context.read<CommandHistoryProvider>();

    if (event.logicalKey == LogicalKeyboardKey.tab) {
      if (_suggestions.isNotEmpty) {
        _fill(_suggestions[max(0, _selectedIndex)]);
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (_suggestions.isNotEmpty) {
        setState(() {
          _selectedIndex = (_selectedIndex - 1).clamp(
            -1,
            _suggestions.length - 1,
          );
        });
      } else {
        _beforeHistory ??= _controller.text;
        final cmd = provider.navigateUp(widget.sessionId);
        if (cmd != null) _fill(cmd);
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (_suggestions.isNotEmpty) {
        setState(() {
          _selectedIndex = (_selectedIndex + 1).clamp(
            -1,
            _suggestions.length - 1,
          );
        });
      } else {
        if (_beforeHistory != null) {
          final cmd = provider.navigateDown(widget.sessionId);
          _fill(cmd ?? _beforeHistory!);
          if (cmd == null) _beforeHistory = null;
        }
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (_selectedIndex >= 0 && _suggestions.isNotEmpty) {
        _submit(_suggestions[_selectedIndex]);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_suggestions.isNotEmpty) {
        setState(() {
          _suggestions = [];
          _selectedIndex = -1;
        });
        return KeyEventResult.handled;
      }
      provider.resetCursor(widget.sessionId);
      widget.onDismiss();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    super.dispose();
  }

  void _fill(String command) {
    _filling = true;
    _controller.value = TextEditingValue(
      text: command,
      selection: TextSelection.collapsed(offset: command.length),
    );
    _filling = false;
    _debounce?.cancel();
    _completionSeq++;
    setState(() {
      _suggestions = [];
      _selectedIndex = -1;
    });
    _focus.requestFocus();
  }

  void _history() {
    final commands = context
        .read<CommandHistoryProvider>()
        .historyFor(widget.sessionId)
        .entries;
    if (commands.isEmpty && _suggestions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LText('No command history yet'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() {
      _debounce?.cancel();
      _completionSeq++;
      _selectedIndex = -1;
      _suggestions = _suggestions.isEmpty ? commands.take(8).toList() : [];
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.broadcast ? Colors.amber : workspaceGreen;
    return TextFieldTapRegion(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_suggestions.isNotEmpty)
            SuggestionPopup(
              suggestions: _suggestions,
              selectedIndex: _selectedIndex,
              onSelect: _fill,
            ),
          Container(
            key: const ValueKey('command-bar'),
            height: TerminalInputBar.barHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: const BoxDecoration(
              color: Color(0xFF131313),
              border: Border(top: workspaceDivider),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: widget.broadcast
                      ? Colors.amber
                      : const Color(0xFF393939),
                ),
                color: const Color(0xFF191919),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  Icon(
                    widget.broadcast ? Icons.cell_tower : Icons.terminal,
                    size: 16,
                    color: accent,
                  ),
                  if (widget.broadcast)
                    const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: LText(
                        'Broadcast',
                        style: TextStyle(color: Colors.amber, fontSize: 11),
                      ),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Focus(
                      onKeyEvent: _handleKey,
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        style: const TextStyle(
                          color: Color(0xFFE3E3E3),
                          fontFamily: 'MesloLGS NF',
                          fontFamilyFallback: ['SF Pro Display'],
                          fontSize: 12,
                        ),
                        decoration: InputDecoration(
                          hintText: tr(
                            context,
                            widget.broadcast
                                ? 'Broadcast to writable panes'
                                : 'Enter command',
                          ),
                          hintStyle: const TextStyle(
                            fontFamily: 'SF Pro Display',
                            color: Color(0xFF929292),
                            fontSize: 12,
                          ),
                          isCollapsed: true,
                          border: InputBorder.none,
                        ),
                        onEditingComplete: () {},
                        onSubmitted: _submit,
                      ),
                    ),
                  ),
                  WorkspaceButton(Icons.history, 'History', _history, size: 15),
                  const VerticalDivider(width: 8, indent: 7, endIndent: 7),
                  WorkspaceButton(
                    Icons.send_outlined,
                    widget.broadcast ? 'Broadcast' : 'Send command',
                    () => _submit(_controller.text),
                    size: 15,
                    selected: true,
                  ),
                  WorkspaceButton(
                    Icons.close,
                    'Close command bar',
                    widget.onDismiss,
                    size: 14,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
