import 'dart:io';
import 'dart:ui' as ui;
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waytty_l10n/waytty_l10n.dart';
import 'package:yourssh/models/app_session.dart';
import 'package:yourssh/models/host.dart';
import 'package:yourssh/models/ssh_session.dart';
import 'package:yourssh/providers/command_history_provider.dart';
import 'package:yourssh/providers/host_provider.dart';
import 'package:yourssh/providers/notification_center_provider.dart';
import 'package:yourssh/providers/plugin_provider.dart';
import 'package:yourssh/providers/recording_provider.dart';
import 'package:yourssh/providers/session_provider.dart';
import 'package:yourssh/providers/settings_provider.dart';
import 'package:yourssh/providers/shell_integration_provider.dart';
import 'package:yourssh/providers/sync_provider.dart';
import 'package:yourssh/providers/terminal_layout_provider.dart';
import 'package:yourssh/services/health_monitor_service.dart';
import 'package:yourssh/services/ssh_service.dart';
import 'package:yourssh/services/storage_service.dart';
import 'package:yourssh/theme/app_theme.dart';
import 'package:yourssh/widgets/keep_alive_offstage.dart';
import 'package:yourssh/widgets/server_monitor_sheet.dart';
import 'package:yourssh/widgets/sftp_panel.dart';
import 'package:yourssh/widgets/split_terminal_view.dart';
import 'package:yourssh/widgets/terminal_input_bar.dart';
import 'package:yourssh/widgets/workspace_tab_bar.dart';

class _Sessions extends ChangeNotifier implements SessionProvider {
  final session = SshSession(
    host: Host(
      label: 'Ubuntu 24 · Demo',
      host: '192.0.2.140',
      username: 'demo',
      detectedOs: 'ubuntu',
      workingDir: '/home/demo',
    ),
    status: SessionStatus.connected,
  );
  @override
  void reorderSessionItem(int oldIndex, int newIndex) {}

  void disconnect() {
    session.status = SessionStatus.disconnected;
    notifyListeners();
  }

  @override
  void setActive(String sessionId) {}
  @override
  AppSession get activeSession => session;
  @override
  List<AppSession> get sessions => [session];
  @override
  List<SshSession> get sshSessions => [session];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Recording extends ChangeNotifier implements RecordingProvider {
  @override
  bool isRecording(String sessionId) => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sftp extends Fake implements SftpClient {
  @override
  Future<List<SftpName>> listdir(String path) async {
    final nested = path.endsWith('/projects');
    final folders = nested
        ? ['api', 'frontend', 'worker']
        : [
            '.cache',
            '.config',
            '.local',
            '.npm',
            'apps',
            'archives',
            'Documents',
            'Downloads',
            'logs',
            'projects',
            'scripts',
            'shared',
            'workspace',
          ];
    final files = nested
        ? ['compose.yaml', 'README.md']
        : [
            '.bash_history',
            '.bash_logout',
            '.bashrc',
            '.profile',
            '.vimrc',
            'config.json',
            'deploy.sh',
            'notes.txt',
            'README.md',
          ];
    return [
      for (final name in [...folders, ...files])
        SftpName(
          filename: name,
          longname: name,
          attr: SftpFileAttrs(
            mode: SftpFileMode.value(folders.contains(name) ? 0x41ed : 0x81a4),
            size: 928,
          ),
        ),
    ];
  }

  @override
  void close() {}
}

class _Ssh extends Fake implements SshService {
  int listings = 0;
  int probes = 0;
  int seq = 0;
  int rx = 370000000, tx = 212000000;
  String sample() {
    seq++;
    const busy = [
      8,
      14,
      20,
      6,
      11,
      40,
      15,
      21,
      12,
      47,
      23,
      16,
      35,
      19,
      26,
      17,
      14,
      21,
      7,
      38,
    ];
    final cpu = busy[seq % busy.length];
    final cores = [cpu + 9, cpu - 4, cpu + 2, cpu - 7];
    rx += busy[(seq * 3) % busy.length] * 3200;
    tx += busy[(seq + 6) % busy.length] * 2600;
    return '''
__CPU1__
cpu 400 0 0 3600 0 0 0 0
${List.generate(4, (i) => 'cpu$i 100 0 0 900 0 0 0 0').join('\n')}
__CPU2__
cpu ${400 + cpu * 4} 0 0 ${4000 - cpu * 4} 0 0 0 0
${List.generate(4, (i) => 'cpu$i ${100 + cores[i]} 0 0 ${1000 - cores[i]} 0 0 0 0').join('\n')}
__MEM__
MemTotal: 8192000 kB
MemAvailable: ${5473000 + cpu * 3000} kB
MemFree: 3056000 kB
__LOAD__
0.18 0.23 0.21 1/381 42
__UPTIME__
${3900000 + 5 * seq}.0 0.0
__INFO__
PRETTY_NAME="Ubuntu 24.04 LTS"
CST +0800
__NET__
eth0: $rx 0 0 0 0 0 0 0 $tx 0 0 0 0 0 0 0
__DISK__
Filesystem 1024-blocks Used Available Capacity Mounted on
/dev/vda1 102400000 21932000 80468000 22% /
__MOUNTS__
/dev/vda1 / ext4
__IO__
252 1 vda1 100 0 ${4002 + 320 * seq} 0 120 0 ${2000 + 520 * seq} 0
__TASKS__
 5.3  2.8 node
 1.8  1.4 postgres
 0.5  0.6 nginx
 0.2  0.4 systemd
''';
  }

  @override
  Future<SftpClient> openSftp(Host host, {bool interactive = true}) async {
    listings++;
    return _Sftp();
  }

  @override
  Future<({String stdout, String stderr, int exitCode})> execForMonitoring(
    Host host,
    String command,
  ) async {
    probes++;
    return (
      stdout: command.contains('ufw') ? '__NO_FIREWALL__' : sample(),
      stderr: '',
      exitCode: 0,
    );
  }
}

void main() {
  testWidgets('three-column workspace survives navigation and panel toggles', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final sessions = _Sessions();
    final ssh = _Ssh();
    final layout = TerminalLayoutProvider()..toggleSidePanel(SidePanel.monitor);
    final settings = SettingsProvider();
    final shell = ShellIntegrationProvider();
    final recordings = _Recording();
    final plugins = PluginProvider(plugins: []);
    Widget app(bool visible) => MultiProvider(
      providers: [
        ChangeNotifierProvider<SessionProvider>.value(value: sessions),
        ChangeNotifierProvider.value(value: layout),
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: shell),
        ChangeNotifierProvider.value(value: plugins),
        ChangeNotifierProvider<RecordingProvider>.value(value: recordings),
        Provider<SshService>.value(value: ssh),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: KeepAliveOffstage(
            active: visible,
            child: const SplitTerminalView(),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(true));
    await tester.pump();
    await tester.pump();
    final files = tester.state(find.byType(SftpPanel));
    final monitor = tester.state(find.byType(ServerMonitorSheet));
    expect(ssh.listings, 1);
    expect(ssh.probes, 2);
    await tester.pumpWidget(app(false));
    await tester.pump(const Duration(seconds: 31));
    expect(ssh.listings, 1);
    expect(ssh.probes, 2);
    await tester.pumpWidget(app(true));
    expect(tester.state(find.byType(SftpPanel)), same(files));
    expect(tester.state(find.byType(ServerMonitorSheet)), same(monitor));
    layout.toggleFiles();
    layout.toggleSidePanel(SidePanel.monitor);
    await tester.pump();
    await tester.pump(const Duration(seconds: 31));
    expect(ssh.probes, 2);
    layout.toggleFiles();
    layout.toggleSidePanel(SidePanel.monitor);
    await tester.pump();
    expect(tester.state(find.byType(SftpPanel)), same(files));
    expect(tester.state(find.byType(ServerMonitorSheet)), same(monitor));
    expect(ssh.listings, 1);
    expect(ssh.probes, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    for (final provider in [
      sessions,
      layout,
      settings,
      shell,
      recordings,
      plugins,
    ]) {
      provider.dispose();
    }
  });

  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['WAYTTY_UX_PREVIEW'];
    if (directory == null) return;
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('ssh-preview')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'desktop SSH workspace navigates files, sends commands and restores both panels',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      if (Platform.environment.containsKey('WAYTTY_UX_PREVIEW')) {
        await tester.runAsync(() async {
          for (final entry in {
            'SF Pro Display': '/System/Library/Fonts/STHeiti Light.ttc',
            'MesloLGS NF': 'assets/fonts/nerd/MesloLGS NF Regular.ttf',
            'MaterialIcons':
                'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
          }.entries) {
            final loader = FontLoader(entry.key)
              ..addFont(
                File(entry.value).readAsBytes().then(ByteData.sublistView),
              );
            await loader.load();
          }
        });
      }

      final hosts = HostProvider(StorageService());
      await hosts.ready;
      final sessions = _Sessions();
      final session = sessions.session;
      await hosts.addHost(session.host);
      final shell = ShellIntegrationProvider();
      final layout = TerminalLayoutProvider.desktop();
      final health = HealthMonitorService(
        measure: (_) async => 18,
        connectedHostIds: () => [session.host.id],
        pollSeconds: () => 15,
      );
      await health.tick();
      final sent = <String>[];
      session.terminal.onOutput = sent.add;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionProvider>(create: (_) => sessions),
            ChangeNotifierProvider(create: (_) => hosts),
            ChangeNotifierProvider(create: (_) => health),
            ChangeNotifierProvider(create: (_) => shell),
            ChangeNotifierProvider(create: (_) => layout),
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider(create: (_) => CommandHistoryProvider()),
            ChangeNotifierProvider(create: (_) => PluginProvider(plugins: [])),
            ChangeNotifierProvider<RecordingProvider>(
              create: (_) => _Recording(),
            ),
            ChangeNotifierProvider(create: (_) => NotificationCenterProvider()),
            ChangeNotifierProvider(create: (_) => SyncProvider()),
            Provider<SshService>(create: (_) => _Ssh()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: WayttyStrings.delegates,
            supportedLocales: WayttyStrings.supportedLocales,
            home: RepaintBoundary(
              key: const ValueKey('ssh-preview'),
              child: Scaffold(
                body: Column(
                  children: [
                    WorkspaceTabBar(
                      sessions: sessions.sessions,
                      active: sessions.session,
                      nav: NavSection.hosts,
                      viewingTerminal: true,
                      onNavSelect: (_) {},
                      onSessionTap: (_) {},
                      onSearch: () {},
                      onAddSession: () {},
                      onAddLocalSession:
                          ({profile, platformDefault = false}) {},
                      onShowUpdateDetails: () {},
                      onOpenSession: (_) {},
                    ),

                    Expanded(
                      child: SplitTerminalView(onNavigateToSettings: () {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final files = tester.state(find.byType(SftpPanel));
      final monitor = tester.state(find.byType(ServerMonitorSheet));
      final terminal = session.terminal;
      void prompt([String? command, String? result]) {
        shell.handleOsc(session.id, '133', [
          'A',
        ], terminal.buffer.absoluteCursorY);
        terminal.write(
          '\x1b[1;32mdemo@ubuntu\x1b[0m:\x1b[1;34m~/projects\x1b[0m\$ ',
        );
        if (command != null) {
          terminal.write('$command\r\n$result\r\n');
          shell.handleOsc(session.id, '133', [
            'D',
            '0',
          ], terminal.buffer.absoluteCursorY);
        }
      }

      terminal.write(
        'Welcome to Ubuntu 24.04 LTS (GNU/Linux 6.8.0-31-generic x86_64)\r\n\r\n',
      );
      prompt('pwd', '/home/demo/projects');
      prompt(
        'ls --color=auto',
        '\x1b[1;34mapi\x1b[0m  compose.yaml  \x1b[1;34mfrontend\x1b[0m  README.md  \x1b[1;34mworker\x1b[0m',
      );
      prompt(
        'uptime',
        ' 10:42:18 up 45 days,  3:21,  1 user,  load average: 0.18, 0.23, 0.21',
      );
      prompt(
        'df -h /',
        'Filesystem      Size  Used Avail Use% Mounted on\r\n/dev/vda1        98G   21G   77G  22% /',
      );
      prompt();
      await tester.tap(
        find.byKey(const ValueKey('file-tree:/home/demo/projects')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
      }
      expect(
        find.byKey(const ValueKey('file-tree:/home/demo/projects/api')),
        findsOneWidget,
      );
      expect(find.text('Ubuntu 24.04 LTS'), findsOneWidget);
      expect(find.text('node'), findsOneWidget);
      expect(find.byKey(const ValueKey('command-bar')), findsOneWidget);
      await capture(tester, 'ssh-workspace-zh');
      final hidden = find.byKey(const ValueKey('file-tree:/home/demo/.cache'));
      expect(hidden, findsOneWidget);
      await tester.tap(find.byTooltip('隐藏点文件'));
      await tester.pump();
      expect(hidden, findsNothing);
      await tester.tap(find.byTooltip('显示点文件'));
      await tester.pump();
      expect(hidden, findsOneWidget);
      final processField = find.descendant(
        of: find.byType(ServerMonitorSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(processField, 'ngINx');
      await tester.pump();
      expect(find.text('node'), findsNothing);
      expect(find.text('nginx'), findsOneWidget);
      await tester.enterText(processField, '');
      await tester.pump();
      await tester.tap(find.byTooltip('监控卡片'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(CheckboxListTile, '进程'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '应用'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('node'), findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getStringList(
          'waytty.monitor.sections.v1',
        ),
        isNot(contains('processes')),
      );
      await tester.drag(
        find.byKey(const ValueKey('monitor-workspace-divider')),
        const Offset(-70, 0),
      );
      await tester.pump();
      expect(layout.monitorWidth, greaterThan(278));
      await tester.tap(find.byTooltip('重置监控栏宽度'));
      await tester.pump();
      expect(layout.monitorWidth, 278);
      await tester.drag(
        find.byKey(const ValueKey('file-workspace-divider')),
        const Offset(70, 0),
      );
      await tester.pump();
      expect(layout.filesWidth, greaterThan(324));
      await tester.tap(find.byTooltip('重置文件栏宽度'));
      await tester.pump();
      expect(layout.filesWidth, 324);
      await tester.tap(find.byTooltip('主机书签'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(find.text('收藏当前目录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      await tester.tap(find.byTooltip('列表视图'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('file-tree:/home/demo/projects')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('树形视图'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('file-tree:/home/demo/projects')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('最大化终端'));
      await tester.pump();
      expect(find.byType(SftpPanel), findsNothing);
      expect(find.byType(ServerMonitorSheet), findsNothing);
      await tester.tap(find.byTooltip('恢复面板'));
      await tester.pump();
      expect(tester.state(find.byType(SftpPanel)), same(files));
      expect(tester.state(find.byType(ServerMonitorSheet)), same(monitor));
      final field = find.descendant(
        of: find.byType(TerminalInputBar),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'pwd');
      await tester.tap(find.byTooltip('发送命令'));
      await tester.pump();
      expect(sent, ['pwd\n']);
      final rows = terminal.viewHeight;
      await tester.tap(
        find.descendant(
          of: find.byType(TerminalInputBar),
          matching: find.byIcon(Icons.history),
        ),
      );
      await tester.pump();
      expect(terminal.viewHeight, rows);
      await tester.tap(find.text('pwd'));
      await tester.pump();
      expect(sent, hasLength(1));
      expect(tester.widget<TextField>(field).controller!.text, 'pwd');
      for (final width in [1280.0, 960.0, 800.0]) {
        await tester.binding.setSurfaceSize(Size(width, 680));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byTooltip('关闭命令栏'));
      await tester.pump();
      expect(find.byType(TerminalInputBar), findsNothing);
      await tester.tap(find.byTooltip('命令栏'));
      await tester.pump();
      expect(find.byType(TerminalInputBar), findsOneWidget);
      sessions.disconnect();
      await tester.pump();
      expect(find.byType(TerminalInputBar), findsNothing);
      expect(find.byType(SftpPanel), findsNothing);
      expect(sent, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
