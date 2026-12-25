import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xterm/xterm.dart' as xterm;

import '../platform/runtime_platform.dart';
import '../models/keyword_highlight_rule.dart';
import '../models/shell_profile.dart';

/// Default audit-log retention — single source for the provider, its
/// loader, and the launch-time prune in main.dart.
const kDefaultAuditRetentionDays = 90;

/// TERM presets offered by Settings → Terminal and the per-host override.
const kTermTypes = ['xterm-256color', 'xterm', 'linux', 'vt100'];

class SettingsProvider extends ChangeNotifier {
  bool autoReconnect = true;
  bool restoreWorkspace = true;
  bool restoreLocalShells = false;
  bool rememberDirectories = true;
  late final Future<void> ready;
  Future<void> shellsReady = Future.value();
  int reconnectAttempts = 0;
  int keepAliveInterval = 10;
  double fontSize = 13;
  String terminalTheme = isMobilePlatform ? 'Dracula' : 'Midnight';
  bool networkStatsEnabled = false;
  bool tmuxEnabled = false;
  bool commandNotificationsEnabled = false;
  bool shellIntegrationEnabled = true;
  bool recordingRedactionEnabled = true;
  String terminalFont = 'MesloLGS NF';
  String terminalType = 'xterm-256color';
  String recordingPath = '';

  /// Audit log retention in days; 0 = keep forever.
  int auditRetentionDays = kDefaultAuditRetentionDays;

  /// Hosts dashboard layout: 'grid' (cards) or 'list' (compact rows).
  /// Anything else is treated as 'grid' at the point of use.
  String dashboardViewMode = 'grid';

  /// Hosts dashboard ordering; a HostSortMode key. Unknown values fall
  /// back to name_asc via HostSortMode.fromKey.
  String dashboardSort = 'name_asc';

  /// Default shell id for new local terminals; null = platform default
  /// (today's resolveShell behavior).
  String? defaultShellId;

  /// User-added shells; the only profiles that persist.
  List<ShellProfile> customShellProfiles = [];

  /// Shells found on this machine; re-detected each launch by main.dart via
  /// setDetectedShells, never persisted (ids are stable across launches).
  List<ShellProfile> detectedShellProfiles = [];

  bool keywordHighlightingEnabled = true;
  List<AppKeywordHighlightRule> keywordHighlightRules = kDefaultKeywordHighlightRules;

  List<xterm.KeywordHighlightRule>? _xtermRulesCache;
  List<AppKeywordHighlightRule>? _xtermRulesSource;
  bool _xtermRulesEnabled = false;

  /// The enabled rules compiled for xterm, shared by every terminal surface.
  /// Memoized: [keywordHighlightRules] is only ever replaced wholesale (load
  /// and updateSettings assign a new list, never mutate), so list identity +
  /// the enabled flag fully key the cache — without it each terminal build
  /// recompiled every rule's RegExp. The stable list identity also lets
  /// rebuild diffing treat the rules as unchanged.
  List<xterm.KeywordHighlightRule> get xtermKeywordRules {
    if (!identical(_xtermRulesSource, keywordHighlightRules) ||
        _xtermRulesEnabled != keywordHighlightingEnabled) {
      _xtermRulesSource = keywordHighlightRules;
      _xtermRulesEnabled = keywordHighlightingEnabled;
      _xtermRulesCache = keywordHighlightingEnabled
          ? keywordHighlightRules
              .where((r) => r.enabled)
              .map((r) => r.toXtermRule())
              .whereType<xterm.KeywordHighlightRule>()
              .toList(growable: false)
          : const [];
    }
    return _xtermRulesCache!;
  }

  List<ShellProfile> get allShellProfiles =>
      [...detectedShellProfiles, ...customShellProfiles];

  Map<String, String> hotkeys = {
    'new_session': 'ctrl+t',
    'close_session': 'ctrl+w',
    'next_session': 'ctrl+tab',
    'prev_session': 'ctrl+shift+tab',
    'toggle_input_bar': 'ctrl+shift+i',
    // iTerm-style: Cmd+D / Cmd+Shift+D on macOS. Elsewhere avoid bare
    // ctrl+d (EOF) — use ctrl+shift+d / ctrl+alt+d.
    'split_horizontal': Platform.isMacOS ? 'meta+d' : 'ctrl+shift+d',
    'split_vertical': Platform.isMacOS ? 'meta+shift+d' : 'ctrl+alt+d',
    'focus_pane_left': Platform.isMacOS ? 'meta+alt+left' : 'ctrl+alt+left',
    'focus_pane_right': Platform.isMacOS ? 'meta+alt+right' : 'ctrl+alt+right',
    'focus_pane_up': Platform.isMacOS ? 'meta+alt+up' : 'ctrl+alt+up',
    'focus_pane_down': Platform.isMacOS ? 'meta+alt+down' : 'ctrl+alt+down',
    'command_palette': Platform.isMacOS ? 'meta+k' : 'ctrl+k',
  };

  SettingsProvider() {
    ready = _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    restoreWorkspace = prefs.getBool('restoreWorkspace') ?? true;
    restoreLocalShells = prefs.getBool('restoreLocalShells') ?? false;
    rememberDirectories = prefs.getBool('rememberDirectories') ?? true;
    autoReconnect = prefs.getBool('autoReconnect') ?? true;
    reconnectAttempts = prefs.getInt('reconnectAttempts') ?? 0;
    keepAliveInterval = prefs.getInt('keepAliveInterval') ?? 10;
    fontSize = prefs.getDouble('fontSize') ?? 13;
    terminalTheme = prefs.getString('terminalTheme') ?? (isMobilePlatform ? 'Dracula' : 'Midnight');
    networkStatsEnabled = prefs.getBool('networkStatsEnabled') ?? false;
    tmuxEnabled = prefs.getBool('tmuxEnabled') ?? false;
    commandNotificationsEnabled = prefs.getBool('commandNotificationsEnabled') ?? false;
    shellIntegrationEnabled = prefs.getBool('shellIntegrationEnabled') ?? true;
    recordingRedactionEnabled = prefs.getBool('recordingRedactionEnabled') ?? true;
    terminalFont = prefs.getString('terminalFont') ?? 'MesloLGS NF';
    terminalType = prefs.getString('terminalType') ?? 'xterm-256color';
    auditRetentionDays =
        prefs.getInt('auditRetentionDays') ?? kDefaultAuditRetentionDays;
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final defaultPath = home != null
        ? p.join(home, 'Documents', 'waytty', 'Recordings')
        : p.join(Directory.current.path, 'waytty', 'Recordings');
    recordingPath = prefs.getString('recordingPath') ?? defaultPath;
    dashboardViewMode = prefs.getString('dashboardViewMode') ?? 'grid';
    dashboardSort = prefs.getString('dashboardSort') ?? 'name_asc';
    defaultShellId = prefs.getString('defaultShellId');
    final shellsJson = prefs.getString('customShellProfiles');
    if (shellsJson != null) {
      try {
        customShellProfiles = (jsonDecode(shellsJson) as List<dynamic>)
            .map((j) => ShellProfile.fromJson(j as Map<String, dynamic>))
            .toList();
      } catch (e) {
        // Corrupted prefs: keep defaults rather than crash boot.
        debugPrint(
            '[SettingsProvider] customShellProfiles JSON malformed: $e');
      }
    }
    final hotkeysJson = prefs.getString('hotkeys');
    if (hotkeysJson != null) {
      try {
        final decoded = jsonDecode(hotkeysJson) as Map<String, dynamic>;
        hotkeys = decoded.map((k, v) => MapEntry(k, v as String));
        // Migrate the old split_vertical default off ctrl+shift+v — hotkeys
        // now swallow their combo in terminal views, so leaving it would
        // shadow terminal paste on Windows/Linux (issues #43, #46).
        if (hotkeys['split_vertical'] == 'ctrl+shift+v') {
          hotkeys['split_vertical'] = Platform.isMacOS ? 'meta+shift+d' : 'ctrl+alt+d';
        }
        // Fill newly added pane-focus shortcuts for existing installs.
        final focusDefaults = {
          'focus_pane_left':
              Platform.isMacOS ? 'meta+alt+left' : 'ctrl+alt+left',
          'focus_pane_right':
              Platform.isMacOS ? 'meta+alt+right' : 'ctrl+alt+right',
          'focus_pane_up':
              Platform.isMacOS ? 'meta+alt+up' : 'ctrl+alt+up',
          'focus_pane_down':
              Platform.isMacOS ? 'meta+alt+down' : 'ctrl+alt+down',
        };
        for (final e in focusDefaults.entries) {
          hotkeys.putIfAbsent(e.key, () => e.value);
        }
        // Migrate previous built-in split combos to the new defaults only
        // when the user never customized them.
        if (hotkeys['split_horizontal'] == 'ctrl+shift+h') {
          hotkeys['split_horizontal'] =
              Platform.isMacOS ? 'meta+d' : 'ctrl+shift+d';
        }
        if (hotkeys['split_vertical'] == 'ctrl+shift+e') {
          hotkeys['split_vertical'] =
              Platform.isMacOS ? 'meta+shift+d' : 'ctrl+alt+d';
        }
      } catch (e) {
        // Corrupted prefs: keep the built-in defaults rather than crash boot.
        debugPrint('[SettingsProvider] hotkeys JSON malformed, using defaults: $e');
      }
    }
    keywordHighlightingEnabled =
        prefs.getBool('keywordHighlightingEnabled') ?? true;
    final rulesJson = prefs.getString('keywordHighlightRules');
    if (rulesJson != null) {
      try {
        keywordHighlightRules = (jsonDecode(rulesJson) as List<dynamic>)
            .map((j) => AppKeywordHighlightRule.fromJson(j as Map<String, dynamic>))
            .toList();
      } catch (_) {
        keywordHighlightRules = kDefaultKeywordHighlightRules;
      }
    }
    notifyListeners();
  }

  /// Live font-size preview while dragging the slider: updates listeners
  /// (terminals resize immediately) without writing SharedPreferences.
  /// Call [save] with the final value when the drag ends.
  void previewFontSize(double value) {
    fontSize = value;
    notifyListeners();
  }

  Future<void> save({
    bool? autoReconnect,
    bool? restoreWorkspace,
    bool? restoreLocalShells,
    bool? rememberDirectories,
    int? reconnectAttempts,
    int? keepAliveInterval,
    double? fontSize,
    String? terminalTheme,
    Map<String, String>? hotkeys,
    bool? networkStatsEnabled,
    bool? tmuxEnabled,
    String? terminalFont,
    String? terminalType,
    bool? commandNotificationsEnabled,
    bool? shellIntegrationEnabled,
    bool? recordingRedactionEnabled,
    String? recordingPath,
    String? dashboardViewMode,
    String? dashboardSort,
    int? auditRetentionDays,
    bool? keywordHighlightingEnabled,
    List<AppKeywordHighlightRule>? keywordHighlightRules,
  }) async {
    if (restoreWorkspace != null) this.restoreWorkspace = restoreWorkspace;
    if (restoreLocalShells != null) this.restoreLocalShells = restoreLocalShells;
    if (rememberDirectories != null) this.rememberDirectories = rememberDirectories;
    if (autoReconnect != null) this.autoReconnect = autoReconnect;
    if (reconnectAttempts != null) this.reconnectAttempts = reconnectAttempts;
    if (keepAliveInterval != null) this.keepAliveInterval = keepAliveInterval;
    if (fontSize != null) this.fontSize = fontSize;
    if (terminalTheme != null) this.terminalTheme = terminalTheme;
    if (hotkeys != null) this.hotkeys = hotkeys;
    if (networkStatsEnabled != null) this.networkStatsEnabled = networkStatsEnabled;
    if (tmuxEnabled != null) this.tmuxEnabled = tmuxEnabled;
    if (terminalFont != null) this.terminalFont = terminalFont;
    if (terminalType != null) this.terminalType = terminalType;
    if (commandNotificationsEnabled != null) this.commandNotificationsEnabled = commandNotificationsEnabled;
    if (shellIntegrationEnabled != null) this.shellIntegrationEnabled = shellIntegrationEnabled;
    if (recordingRedactionEnabled != null) this.recordingRedactionEnabled = recordingRedactionEnabled;
    if (recordingPath != null) this.recordingPath = recordingPath;
    if (dashboardViewMode != null) this.dashboardViewMode = dashboardViewMode;
    if (dashboardSort != null) this.dashboardSort = dashboardSort;
    if (auditRetentionDays != null) {
      this.auditRetentionDays = auditRetentionDays;
    }
    if (keywordHighlightingEnabled != null) this.keywordHighlightingEnabled = keywordHighlightingEnabled;
    if (keywordHighlightRules != null) this.keywordHighlightRules = keywordHighlightRules;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('restoreWorkspace', this.restoreWorkspace);
    await prefs.setBool('restoreLocalShells', this.restoreLocalShells);
    await prefs.setBool('rememberDirectories', this.rememberDirectories);
    await prefs.setBool('autoReconnect', this.autoReconnect);
    await prefs.setInt('reconnectAttempts', this.reconnectAttempts);
    await prefs.setInt('keepAliveInterval', this.keepAliveInterval);
    await prefs.setDouble('fontSize', this.fontSize);
    await prefs.setString('terminalTheme', this.terminalTheme);
    await prefs.setString('hotkeys', jsonEncode(this.hotkeys));
    await prefs.setBool('networkStatsEnabled', this.networkStatsEnabled);
    await prefs.setBool('tmuxEnabled', this.tmuxEnabled);
    await prefs.setString('terminalFont', this.terminalFont);
    await prefs.setString('terminalType', this.terminalType);
    await prefs.setBool('commandNotificationsEnabled', this.commandNotificationsEnabled);
    await prefs.setBool('shellIntegrationEnabled', this.shellIntegrationEnabled);
    await prefs.setBool('recordingRedactionEnabled', this.recordingRedactionEnabled);
    await prefs.setString('recordingPath', this.recordingPath);
    await prefs.setString('dashboardViewMode', this.dashboardViewMode);
    await prefs.setString('dashboardSort', this.dashboardSort);
    await prefs.setInt('auditRetentionDays', this.auditRetentionDays);
    await prefs.setBool('keywordHighlightingEnabled', this.keywordHighlightingEnabled);
    await prefs.setString('keywordHighlightRules', jsonEncode(this.keywordHighlightRules.map((r) => r.toJson()).toList()));
    notifyListeners();
  }

  void setDetectedShells(List<ShellProfile> shells) {
    detectedShellProfiles = shells;
    notifyListeners();
  }

  ShellResolution resolveDefaultShell() =>
      resolveShellProfile(allShellProfiles, defaultShellId);

  Future<void> setDefaultShellId(String? id) async {
    defaultShellId = id;
    await _persistShellSettings();
  }

  Future<void> addCustomShellProfile(ShellProfile profile) async {
    customShellProfiles = [...customShellProfiles, profile];
    await _persistShellSettings();
  }

  Future<void> removeCustomShellProfile(String id) async {
    customShellProfiles =
        customShellProfiles.where((s) => s.id != id).toList();
    if (defaultShellId == id) defaultShellId = null;
    await _persistShellSettings();
  }

  Future<void> _persistShellSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('customShellProfiles',
        jsonEncode([for (final s in customShellProfiles) s.toJson()]));
    if (defaultShellId == null) {
      await prefs.remove('defaultShellId');
    } else {
      await prefs.setString('defaultShellId', defaultShellId!);
    }
    notifyListeners();
  }
}
