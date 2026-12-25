import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waytty_l10n/waytty_l10n.dart';
import 'package:yourssh/models/host.dart';
import 'package:yourssh/models/system_snapshot.dart';
import 'package:yourssh/providers/host_provider.dart';
import 'package:yourssh/providers/notification_center_provider.dart';
import 'package:yourssh/providers/session_provider.dart';
import 'package:yourssh/providers/sync_provider.dart';
import 'package:yourssh/services/health_monitor_service.dart';
import 'package:yourssh/services/ssh_service.dart';
import 'package:yourssh/services/tab_metadata_service.dart';
import 'package:yourssh/services/storage_service.dart';
import 'package:yourssh/theme/app_theme.dart';
import 'package:yourssh/widgets/connection_center.dart';

import 'package:yourssh/widgets/connection_layout.dart';
import 'package:yourssh/widgets/workspace_tab_bar.dart';

SystemSnapshot _snapshot(int cores) => SystemSnapshot(
  cpuPercent: 12,
  cpuCorePercent: {for (var i = 0; i < cores; i++) i: 12},
  totalMemBytes: (cores * 2) << 30,
  usedMemBytes: 1,
  disks: [
    DiskMount(
      source: 'demo',
      mountPoint: '/',
      totalKb: (cores * 16) << 20,
      usedKb: 1,
    ),
  ],
  uptime: const Duration(days: 1),
  ports: const [],
  timestamp: DateTime.utc(2026),
);

void main() {
  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['WAYTTY_UX_PREVIEW'];
    if (directory == null) return;
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('connection-preview')),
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

  Future<void> pump(
    WidgetTester tester, {
    List<Host> data = const [],
    VoidCallback? onImport,
    ValueChanged<Host>? onConnect,
    Locale locale = const Locale('en'),
    double width = 1280,
    bool desktop = false,
    VoidCallback? onSearch,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final hosts = HostProvider(StorageService());
    await hosts.ready;
    for (final host in data) {
      await hosts.addHost(host);
    }
    addTearDown(hosts.dispose);
    final health = HealthMonitorService(
      measure: (id) async => 22 + data.indexWhere((h) => h.id == id) * 7,
      connectedHostIds: () => data.map((h) => h.id),
      pollSeconds: () => 15,
    );
    addTearDown(health.dispose);
    if (desktop) {
      for (var i = 0; i < data.length; i++) {
        hosts.rememberCapacity(data[i], _snapshot([8, 4, 2, 4][i % 4]));
      }
      await health.tick();
    }
    await tester.binding.setSurfaceSize(Size(width, desktop ? 900 : 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    if (Platform.environment.containsKey('WAYTTY_UX_PREVIEW')) {
      await tester.runAsync(() async {
        for (final entry in {
          'SF Pro Display': '/System/Library/Fonts/STHeiti Light.ttc',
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
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: hosts),
          if (desktop) ...[
            ChangeNotifierProvider.value(value: health),
            ChangeNotifierProvider(
              create: (_) => SessionProvider(
                SshService(StorageService()),
                TabMetadataService(),
              ),
            ),
            ChangeNotifierProvider(create: (_) => NotificationCenterProvider()),
            ChangeNotifierProvider(create: (_) => SyncProvider()),
          ],
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          locale: locale,
          localizationsDelegates: WayttyStrings.delegates,
          supportedLocales: WayttyStrings.supportedLocales,
          home: RepaintBoundary(
            key: const ValueKey('connection-preview'),
            child: Scaffold(
              body: Column(
                children: [
                  if (desktop)
                    WorkspaceTabBar(
                      sessions: const [],
                      active: null,
                      nav: NavSection.hosts,
                      viewingTerminal: false,
                      onNavSelect: (_) {},
                      onSessionTap: (_) {},
                      onSearch: onSearch ?? () {},
                      onAddSession: () {},
                      onAddLocalSession:
                          ({profile, platformDefault = false}) {},
                      onShowUpdateDetails: () {},
                      onOpenSession: (_) {},
                    ),
                  Expanded(
                    child: ConnectionCenter(
                      onSerialConnect: desktop ? (d, c, b) async {} : null,
                      onAdd: (_, _) {},
                      onEdit: (_) {},
                      onConnect: (host) async => onConnect?.call(host),
                      onImport: onImport ?? () {},
                      onNewGroup: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final web = Host(
    label: 'Web North',
    host: '2001:db8::1',
    username: 'deploy',
    group: 'Production',
    note: 'customer portal',
    tags: ['env:prod'],
  );
  final db = Host(
    label: 'Database South',
    host: 'db.example',
    username: 'reader',
  );

  testWidgets('Enter only opens a unique nonempty search result', (
    tester,
  ) async {
    final opened = <String>[];
    await pump(tester, data: [web, db], onConnect: (h) => opened.add(h.id));
    for (final query in ['', 'missing', '  south ']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    expect(opened, [db.id]);
  });

  testWidgets('search combines fields and ignores case and whitespace', (
    tester,
  ) async {
    await pump(tester, data: [web, db]);
    for (final query in [
      '  WEB   deploy  ',
      'production portal',
      '2001:db8::1',
      'env:prod north',
    ]) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text('Web North'), findsOneWidget);
      expect(find.text('Database South'), findsNothing);
    }
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pumpAndSettle();
    expect(find.text('Database South'), findsOneWidget);
  });

  testWidgets('no results can clear search and reset an empty filter', (
    tester,
  ) async {
    await pump(tester, data: [web]);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pumpAndSettle();
    expect(find.text('No matching connections'), findsOneWidget);
    await capture(tester, 'connections-no-results-en');
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Web North'), findsOneWidget);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset filters'));
    await tester.pumpAndSettle();
    expect(find.text('Web North'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bulk action counts and connects only visible selected hosts', (
    tester,
  ) async {
    final connected = <String>[];
    await pump(
      tester,
      data: [web, db],
      onConnect: (host) => connected.add(host.id),
    );
    await tester.tap(find.text('Web North'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Connect selected (1)'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(find.text('Database South'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Connect selected (2)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'north');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect selected (1)'));
    await tester.pumpAndSettle();
    expect(connected, [web.id]);
    await capture(tester, 'connections-search-en');
  });

  testWidgets('Shift selects the range while a plain click replaces it', (
    tester,
  ) async {
    final third = Host(label: 'Middle', host: 'example.test', username: 'demo');
    await pump(tester, data: [web, db, third]);
    final rows = ['Web North', 'Database South', 'Middle']
      ..sort(
        (a, b) => tester
            .getCenter(find.text(a))
            .dy
            .compareTo(tester.getCenter(find.text(b)).dy),
      );
    Future<void> select(String row, {bool range = false}) async {
      if (range) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text(row));
      if (range) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }

    await select(rows.first);
    await select(rows.last, range: true);
    expect(find.text('Connect selected (3)'), findsOneWidget);
    await select(rows[1]);
    expect(find.text('Connect selected (1)'), findsOneWidget);
  });

  testWidgets('new workspace offers import in Chinese', (tester) async {
    var imported = false;
    await pump(
      tester,
      locale: const Locale('zh', 'CN'),
      onImport: () => imported = true,
    );
    await tester.tap(find.text('导入连接'));
    expect(imported, isTrue);
    expect(find.text('添加连接'), findsOneWidget);
    await capture(tester, 'connections-first-use-zh');
    expect(tester.takeException(), isNull);
  });

  testWidgets('English actions fit a compact connection list', (tester) async {
    await pump(tester, data: [web, db], width: 760);
    await tester.tap(find.text('Web North'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Connect selected (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, 'connections-compact-en');
  });

  testWidgets('sort toggles and masking hides copy actions', (tester) async {
    await pump(tester, data: [web, db]);
    double y(Host h) => tester.getTopLeft(find.byKey(ValueKey(h.id))).dy;
    expect(y(web), lessThan(y(db)));
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(y(db), lessThan(y(web)));
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(y(web), lessThan(y(db)));
    expect(find.text('[2001:db8::1]:22'), findsOneWidget);
    expect(find.byTooltip('Copy address'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Hide addresses'));
    await tester.pumpAndSettle();
    expect(find.text('[2001:db8::1]:22'), findsNothing);
    expect(find.byTooltip('Copy address'), findsNothing);
    expect(find.text('••••••••'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Show addresses'));
    await tester.pumpAndSettle();
    expect(find.text('db.example:22'), findsOneWidget);
  });

  testWidgets('group search can reach all groups and select visible rows', (
    tester,
  ) async {
    final connected = <String>[];
    await pump(tester, data: [web, db], onConnect: (h) => connected.add(h.id));
    await tester.tap(find.text('Production'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'south');
    await tester.pumpAndSettle();
    expect(find.text('No matching connections'), findsOneWidget);
    await tester.tap(find.byTooltip('Search scope'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All groups'));
    await tester.pumpAndSettle();
    expect(find.text('Database South'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect selected (1)'));
    await tester.pumpAndSettle();
    expect(connected, [db.id]);
  });

  testWidgets('protocol and column visibility persist independently', (
    tester,
  ) async {
    await pump(tester, data: [db]);
    await tester.tap(find.byTooltip('Column settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(HostColumn.address)));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('db.example:22'), findsNothing);
    await tester.tap(find.byTooltip('Manage protocols'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(ConnectionPage.telnet)));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Telnet'), findsNothing);
    final layout = await ConnectionLayout.load();
    expect(layout.columns, isNot(contains(HostColumn.address)));
    expect(layout.pages, [ConnectionPage.ssh, ConnectionPage.tunnels]);
  });

  testWidgets('dragging a column persists until an applied reset', (
    tester,
  ) async {
    await pump(tester, data: [web]);
    final grip = find.byKey(const ValueKey('resize-address'));
    final x = tester.getCenter(grip).dx;
    await tester.drag(grip, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(grip).dx, greaterThan(x));
    expect(
      (await ConnectionLayout.load()).widthOffsets[HostColumn.address],
      greaterThan(0),
    );
    for (final action in ['Cancel', 'Apply']) {
      await tester.tap(find.byTooltip('Column settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore defaults'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(
        (await ConnectionLayout.load()).widthOffsets,
        action == 'Apply' ? isEmpty : isNotEmpty,
      );
    }
    expect(tester.getCenter(grip).dx, closeTo(x, 0.1));
  });

  testWidgets('tree selects the correct host even when labels match', (
    tester,
  ) async {
    final other = db.copyWith(label: web.label, group: web.group);
    await pump(tester, data: [web, other]);
    await tester.tap(find.text('Production'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(web.label, findRichText: true).first);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(web.id)), findsOneWidget);
    expect(find.byKey(ValueKey(other.id)), findsNothing);
    await tester.tap(find.text('Production').first);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(other.id)), findsOneWidget);
  });

  test(
    'capacity from an old session never attaches to a new endpoint',
    () async {
      SharedPreferences.setMockInitialValues({});
      final hosts = HostProvider(StorageService());
      addTearDown(hosts.dispose);
      await hosts.addHost(web);
      hosts.rememberCapacity(web, _snapshot(8));
      expect(hosts.capacityFor(web.id), (
        cores: 8,
        memory: 16 << 30,
        rootBytes: 128 << 30,
      ));
      await hosts.updateHost(web.copyWith(host: 'new.example'));
      hosts.rememberCapacity(web, _snapshot(4));
      expect(hosts.capacityFor(web.id), isNull);
    },
  );

  testWidgets('desktop keeps toolbar and selection usable while resizing', (
    tester,
  ) async {
    var searched = false;
    await pump(
      tester,
      desktop: true,
      data: [web, db],
      onSearch: () => searched = true,
    );
    await tester.tap(find.byTooltip('Global search'));
    expect(searched, isTrue);
    for (final w in [460, 610, 760, 960, 1120, 1280, 1440]) {
      await tester.binding.setSurfaceSize(Size(w.toDouble(), 750));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $w');
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'toggle at $w');
    }
  });

  testWidgets('desktop shows group, live measurements and capacity together', (
    tester,
  ) async {
    const labels = [
      '应用网关',
      'Web 节点 01',
      'Web 节点 02',
      '任务调度',
      '日志服务',
      '数据备份',
      '数据库主节点',
      '消息队列',
      '集成测试',
      '开发环境',
      '演示环境',
    ];
    final demo = [
      for (var i = 0; i < labels.length; i++)
        Host(
          label: labels[i],
          host: '192.0.2.${10 + i}',
          username: 'demo',
          group: i < 8 ? '生产环境' : ['测试环境', '开发环境', ''][i - 8],
          favorite: i == 1 || i == 3,
          lastUsedAt: i < 5 ? DateTime.utc(2026, 1, i + 1) : null,
          connectionCount: i < 5 ? 8 - i : 0,
          detectedOs: ['ubuntu', 'debian', 'ubuntu', 'centos'][i % 4],
        ),
    ];
    await pump(
      tester,
      desktop: true,
      data: demo,
      width: 1440,
      locale: const Locale('zh', 'CN'),
    );
    await tester.tap(find.text('生产环境'));
    await tester.pumpAndSettle();
    expect(find.text('22 ms'), findsOneWidget);
    expect(find.text('Ubuntu'), findsWidgets);
    expect(find.text('192.0.2.18:22'), findsNothing);
    await capture(tester, 'connections-desktop-zh');
    expect(tester.takeException(), isNull);
  });
}
