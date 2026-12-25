import 'dart:convert';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import 'package:waytty_l10n/waytty_l10n.dart';

import '../models/host.dart';
import '../models/serial_models.dart';
import '../models/session_health.dart';
import '../models/system_snapshot.dart';
import '../providers/host_provider.dart';
import '../providers/sync_provider.dart';
import '../services/health_monitor_service.dart';
import '../services/os_detection.dart';
import '../services/serial/serial_backend.dart';
import '../theme/app_theme.dart';
import '../util/host_sort.dart';
import '../util/connection_list.dart';
import 'account_vault_section.dart';
import 'connection_layout.dart';
import 'port_forwarding_screen.dart';
import 'serial/serial_connection_panel.dart';

part 'connection_table.dart';
part 'connection_tree.dart';

const _green = Color(0xFF45B57A);
const _line = BorderSide(color: Color(0xFF242424));
const _muted = Color(0xFFB8B8B8);
const _small = TextStyle(fontSize: 12, color: _muted);

/// Shared desktop/tablet connection browser. No desktop-only protocol code.
class ConnectionCenter extends StatefulWidget {
  const ConnectionCenter({
    super.key,
    required this.onAdd,
    required this.onEdit,
    required this.onConnect,
    required this.onImport,
    required this.onNewGroup,
    this.onSerialConnect,
  });
  final void Function(HostProtocol protocol, String? group) onAdd;
  final ValueChanged<Host> onEdit;
  final Future<void> Function(Host) onConnect;
  final VoidCallback onImport, onNewGroup;
  final Future<void> Function(SerialDeviceInfo, SerialConfig, SerialBackend)?
  onSerialConnect;
  @override
  State<ConnectionCenter> createState() => _ConnectionCenterState();
}

class _ConnectionCenterState extends State<ConnectionCenter> {
  var _page = ConnectionPage.ssh;
  var _layout = const ConnectionLayout();
  HostSortMode? _sort;
  bool _mask = false;
  bool _searchAll = false;
  final _expanded = <String>{};
  final _tableScroll = ScrollController();
  final _rowsScroll = ScrollController();
  HostProtocol? get _protocol => switch (_page) {
    ConnectionPage.ssh => HostProtocol.ssh,
    ConnectionPage.telnet => HostProtocol.telnet,
    _ => null,
  };
  List<ConnectionPage> get _available => [
    for (final page in ConnectionPage.values)
      if (page != ConnectionPage.serial || widget.onSerialConnect != null) page,
  ];
  List<ConnectionPage> get _visible {
    final pages = _layout.pages.where(_available.contains).toList();
    return pages.isEmpty ? _available : pages;
  }

  String _filter = '全部', _query = '';
  String? _group, _focusedId;
  final Set<String> _selected = {};
  String? _anchor;

  // InkWell defers single taps while it waits for a possible double click.
  // Use the modifiers held at pointer-down even if released before onTap.
  final _modifiers = <String, ({bool additive, bool range})>{};
  ({bool additive, bool range}) get _selectionKeys {
    final keys = HardwareKeyboard.instance;
    return (
      additive: keys.isMetaPressed || keys.isControlPressed,
      range: keys.isShiftPressed,
    );
  }

  void _selectRow(Host host, List<Host> rows, {bool checkbox = false}) {
    final keys = checkbox
        ? _selectionKeys
        : _modifiers.remove(host.id) ?? _selectionKeys;
    final start = rows.indexWhere((e) => e.id == _anchor);
    final end = rows.indexOf(host);
    if (keys.range && start >= 0 && end >= 0) {
      if (!keys.additive) _selected.clear();
      _selected.addAll(
        rows
            .getRange(math.min(start, end), math.max(start, end) + 1)
            .map((h) => h.id),
      );
      return;
    }
    _anchor = host.id;
    if (!checkbox && !keys.additive) _selected.clear();
    if (!_selected.add(host.id)) _selected.remove(host.id);
  }

  bool _showGroups = true;
  String? _error;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _restoreLayout();
  }

  Future<void> _restoreLayout() async {
    final layout = await ConnectionLayout.load();
    if (!mounted) return;
    setState(() {
      _layout = layout;
      if (!_visible.contains(_page)) _page = _visible.first;
    });
  }

  Future<void> _configure({required bool protocols}) async {
    final ConnectionLayout next;
    if (protocols) {
      final pages = await editConnectionLayout<ConnectionPage>(
        context,
        title: 'Manage protocols',
        options: _available,
        defaults: _available,
        selected: _visible,
        label: (p) => p.label,
      );
      if (pages == null || !mounted) return;
      next = _layout.copyWith(pages: pages);
    } else {
      var resetWidths = false;
      final columns = await editConnectionLayout<HostColumn>(
        onRestore: () => resetWidths = true,
        context,
        title: 'Column settings',
        options: HostColumn.values,
        defaults: ConnectionLayout.defaultColumns,
        fixed: HostColumn.name,
        selected: _layout.columns,
        label: (c) => c.label,
      );
      if (columns == null || !mounted) return;
      next = _layout.copyWith(
        columns: columns,
        widthOffsets: resetWidths ? {} : null,
      );
    }
    setState(() {
      _layout = next;
      if (!_visible.contains(_page)) _switchPage(_visible.first);
      if (_sort != null &&
          !next.columns.contains(HostColumn.address) &&
          (_sort == HostSortMode.hostAsc || _sort == HostSortMode.hostDesc)) {
        _sort = null;
      }
    });
    await _mutate(next.save);
  }

  void _switchPage(ConnectionPage page) {
    _page = page;
    _selected.clear();
    _anchor = null;
    _resetFields();
  }

  void _resetFields() {
    _searchController.clear();
    _query = '';
    _chooseFilter('全部');
  }

  void _chooseFilter(String filter, [String? group]) {
    _clearTreeFocus();
    _anchor = null;
    _group = group;
    _filter = filter;
    _sort = null;
    _searchAll = false;
    _scrollToTop();
  }

  void _scrollToTop() {
    if (_rowsScroll.hasClients) _rowsScroll.jumpTo(0);
  }

  @override
  void dispose() {
    _rowsScroll.dispose();
    _tableScroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearTreeFocus() {
    if (_focusedId == null) return;
    _focusedId = null;
    _searchController.clear();
    _query = '';
  }

  void _clearSearch() {
    _focusedId = null;
    _scrollToTop();
    _searchController.clear();
    setState(() => _query = '');
  }

  void _resetFilters() => setState(_resetFields);

  List<Host> _filtered(List<Host> protocolHosts) {
    final terms = _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final global = _searchAll && terms.isNotEmpty;
    final hosts = protocolHosts
        .where(
          (h) =>
              (_focusedId == null || h.id == _focusedId) &&
              (global ||
                  ((_group == null ||
                          h.group == _group ||
                          h.group.startsWith('$_group/')) &&
                      _matchesView(h, _filter))) &&
              terms.every(
                (term) => [
                  h.label,
                  h.host,
                  h.username,
                  h.group,
                  h.note,
                  ...h.tags,
                  _endpoint(h),
                  '${h.username}@${h.host}',
                ].any((s) => s.toLowerCase().contains(term)),
              ),
        )
        .toList();
    if (_sort != null) return sortHosts(hosts, _sort!);
    if (!global && _filter == '最近') {
      hosts.sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
    }
    if (!global && _filter == '常用') {
      hosts.sort((a, b) => b.connectionCount.compareTo(a.connectionCount));
    }
    return hosts;
  }

  static bool _matchesView(Host h, String view) => switch (view) {
    '收藏' => h.favorite,
    '最近' => h.lastUsedAt != null,
    '常用' => h.connectionCount > 0,
    _ => true,
  };

  Future<void> _connect(Host host) async {
    try {
      final provider = context.read<HostProvider>();
      final current = provider.byId(host.id);
      if (current == null) return;
      await provider.updateHost(
        current.copyWith(
          lastUsedAt: DateTime.now(),
          connectionCount: current.connectionCount + 1,
        ),
      );
      if (mounted) await widget.onConnect(current);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = tr(context, LMessage('Connection failed: {0}', [e])),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<HostProvider>();
    final protocolHosts = provider.allHosts
        .where((h) => h.protocol == _protocol)
        .toList();
    final hosts = _filtered(protocolHosts);
    final selected = hosts.where((h) => _selected.contains(h.id)).toList();
    return Material(
      color: Colors.black,
      child: Column(
        children: [
          _protocolBar(hosts),
          if (_page == ConnectionPage.serial && widget.onSerialConnect != null)
            Expanded(
              child: SerialConnectionPanel(onConnect: widget.onSerialConnect!),
            )
          else if (_page == ConnectionPage.tunnels)
            const Expanded(child: PortForwardingScreen())
          else
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final tree = _GroupTreeData(
                    protocolHosts,
                    provider.pinnedGroups,
                  );
                  final wide = box.maxWidth >= 960;
                  final sidebar = wide && _showGroups;
                  return Row(
                    children: [
                      if (sidebar)
                        _buildTree(
                          tree,
                          provider,
                          (box.maxWidth * .20).clamp(250, 320),
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            _searchBar(tree, selected, sidebar, wide),
                            if (_error != null || provider.loadError != null)
                              MaterialBanner(
                                content: Text(_error ?? provider.loadError!),
                                actions: [
                                  TextButton(
                                    onPressed: provider.loadError != null
                                        ? null
                                        : () => setState(() => _error = null),
                                    child: const LText('关闭'),
                                  ),
                                ],
                              ),
                            Expanded(child: _table(hosts, selected, provider)),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _protocolBar(List<Host> hosts) => Container(
    height: 48,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: const BoxDecoration(border: Border(bottom: _line)),
    child: LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final page in _visible)
                    InkWell(
                      onTap: () => setState(() => _switchPage(page)),
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        margin: const EdgeInsets.only(right: 25),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 2,
                              color: page == _page
                                  ? _green
                                  : Colors.transparent,
                            ),
                          ),
                        ),
                        child: LText(
                          page.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: page == _page ? _green : _muted,
                          ),
                        ),
                      ),
                    ),
                  _icon(
                    Icons.settings_outlined,
                    'Manage protocols',
                    () => _configure(protocols: true),
                  ),
                ],
              ),
            ),
          ),
          if (_protocol != null) ...[
            _button(
              Icons.file_upload_outlined,
              'Import',
              widget.onImport,
              compact: box.maxWidth < 530,
            ),
            const SizedBox(width: 6),
            _button(
              Icons.file_download_outlined,
              'Export',
              () => _export(hosts),
              compact: box.maxWidth < 530,
              tooltip: '导出当前列表（不含密码）',
            ),
          ],
        ],
      ),
    ),
  );

  Widget _icon(
    IconData icon,
    String label,
    VoidCallback action, {
    Color? color,
  }) => IconButton(
    style: IconButton.styleFrom(
      minimumSize: const Size.square(30),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
    padding: EdgeInsets.zero,
    tooltip: tr(context, label),
    onPressed: action,
    icon: Icon(icon, size: 16, color: color ?? _muted),
  );

  Widget _button(
    IconData icon,
    String label,
    VoidCallback action, {
    bool compact = false,
    bool filled = false,
    bool active = false,
    String? tooltip,
  }) => Tooltip(
    message: tr(context, tooltip ?? label),
    child: Material(
      color: filled
          ? const Color(0xFF36A36B)
          : active
          ? const Color(0xFF061910)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: filled || active ? _green : const Color(0xFF434343),
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action,
        child: Container(
          height: 25,
          padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? _green : AppColors.textPrimary,
              ),
              if (!compact) ...[
                const SizedBox(width: 4),
                LText(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: active ? _green : AppColors.textPrimary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  void _openStorage({bool cloud = false}) {
    final unavailable =
        cloud && !context.read<SyncProvider>().account.config.isConfigured;
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        contentPadding: const EdgeInsets.all(10),
        content: unavailable
            ? const LText(
                'Cloud service is not configured in this build. Local mode is available.',
              )
            : const SizedBox(
                width: 480,
                child: SingleChildScrollView(child: AccountVaultSection()),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const LText('Close'),
          ),
        ],
      ),
    );
  }

  Widget _searchBar(
    _GroupTreeData tree,
    List<Host> selected,
    bool sidebar,
    bool wide,
  ) {
    final sync = context.watch<SyncProvider?>();
    final cloud =
        sync?.mode == DataMode.cloudAccount &&
        sync?.account.config.isConfigured == true;
    return Container(
      height: 47,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(border: Border(bottom: _line)),
      child: LayoutBuilder(
        builder: (context, box) {
          final roomy = box.maxWidth >= 850 && selected.isEmpty;
          final small = box.maxWidth < 650;
          return Row(
            children: [
              if (!sidebar) ...[
                if (wide)
                  _icon(
                    Icons.view_sidebar_outlined,
                    '分组侧栏',
                    () => setState(() => _showGroups = true),
                  ),
                PopupMenuButton<({String filter, String? group})>(
                  tooltip: tr(context, '筛选分组'),
                  icon: const Icon(Icons.filter_list, size: 17),
                  onSelected: (value) {
                    if (value.filter.isEmpty) {
                      widget.onNewGroup();
                      return;
                    }
                    setState(() => _chooseFilter(value.filter, value.group));
                  },
                  itemBuilder: (_) => [
                    if (small)
                      const PopupMenuItem(
                        value: (filter: '', group: null),
                        child: LText('新建分组'),
                      ),
                    for (final view in _views)
                      PopupMenuItem(
                        value: (filter: view, group: null),
                        child: LText(view),
                      ),
                    for (final path in tree.paths)
                      PopupMenuItem(
                        value: (filter: '全部', group: path),
                        child: Text(path),
                      ),
                  ],
                ),
              ],
              if (!small && selected.isEmpty)
                SizedBox(
                  width: roomy ? 78 : 65,
                  child: LText(
                    _group == null ? _filter : LRaw(_group!.split('/').last),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Container(
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Icon(Icons.search, size: 14, color: _muted),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              onSubmitted: (value) {
                                if (value.trim().isEmpty) return;
                                final matches = _filtered(
                                  context
                                      .read<HostProvider>()
                                      .allHosts
                                      .where((h) => h.protocol == _protocol)
                                      .toList(),
                                );
                                if (matches.length == 1) {
                                  _connect(matches.single);
                                }
                              },
                              style: const TextStyle(fontSize: 12),
                              onChanged: (q) => setState(() {
                                _focusedId = null;
                                _query = q;
                                _scrollToTop();
                              }),
                              decoration: InputDecoration(
                                hintText: tr(
                                  context,
                                  'Search name, address or tag',
                                ),
                                hintStyle: const TextStyle(
                                  color: Color(0xFF838383),
                                  fontSize: 12,
                                ),
                                border: InputBorder.none,
                                isCollapsed: true,
                              ),
                            ),
                          ),
                          if (_query.isNotEmpty)
                            _icon(Icons.close, 'Clear search', _clearSearch),
                          const VerticalDivider(width: 1),
                          PopupMenuButton<bool>(
                            tooltip: tr(context, 'Search scope'),
                            onSelected: (v) => setState(() {
                              _focusedId = null;
                              _searchAll = v;
                              _scrollToTop();
                            }),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: false,
                                child: LText('Current group'),
                              ),
                              PopupMenuItem(value: true, child: LText('全部分组')),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                              ),
                              child: Row(
                                children: [
                                  if (box.maxWidth < 710)
                                    Icon(
                                      _searchAll
                                          ? Icons.public
                                          : Icons.folder_outlined,
                                      size: 14,
                                    )
                                  else
                                    LText(
                                      _searchAll ? '全部分组' : 'Current group',
                                      style: _small,
                                    ),
                                  const Icon(
                                    Icons.expand_more,
                                    size: 14,
                                    color: _muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (selected.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () async {
                    for (final h in selected) {
                      if (!mounted) break;
                      await _connect(h);
                    }
                  },
                  child: small
                      ? Text(
                          '(${selected.length})',
                          semanticsLabel: tr(
                            context,
                            LMessage('连接所选 ({0})', [selected.length]),
                          ),
                        )
                      : LText(
                          LMessage('连接所选 ({0})', [selected.length]),
                          style: const TextStyle(fontSize: 12),
                        ),
                ),
              if (!sidebar && !small)
                _icon(
                  Icons.create_new_folder_outlined,
                  '新建分组',
                  widget.onNewGroup,
                ),
              if (!small || selected.isEmpty) ...[
                _button(
                  _mask
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  _mask ? 'Show addresses' : 'Hide addresses',
                  () => setState(() => _mask = !_mask),
                  compact: true,
                ),
                const SizedBox(width: 7),
              ],
              _button(
                Icons.add,
                '新建连接',
                () => widget.onAdd(_protocol!, _group),
                compact: true,
                filled: true,
              ),
              if (sync != null && !small && selected.isEmpty) ...[
                const SizedBox(width: 10),
                _button(
                  Icons.location_on_outlined,
                  'Local storage',
                  _openStorage,
                  active: !cloud,
                  compact: !roomy,
                ),
                const SizedBox(width: 8),
                _button(
                  Icons.cloud_outlined,
                  'Cloud backup',
                  () => _openStorage(cloud: true),
                  active: cloud,
                  compact: !roomy,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _empty() => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.dns_outlined, size: 40, color: Color(0xFF555555)),
          const SizedBox(height: 16),
          LText(
            _query.trim().isNotEmpty
                ? '没有匹配的连接'
                : _group != null
                ? LMessage('“{0}”中还没有连接', [_group])
                : _filter == '全部'
                ? '还没有连接'
                : LMessage('暂无{0}连接', [LMessage(_filter, const [])]),
            style: const TextStyle(color: _muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              if (_query.trim().isNotEmpty || _group != null || _filter != '全部')
                TextButton.icon(
                  onPressed: _resetFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                  label: const LText('Reset filters'),
                ),
              TextButton.icon(
                onPressed: () => widget.onAdd(_protocol!, _group),
                icon: const Icon(Icons.add, size: 16),
                label: const LText('添加连接'),
              ),
              if (_query.trim().isEmpty && _group == null && _filter == '全部')
                TextButton.icon(
                  onPressed: widget.onImport,
                  icon: const Icon(Icons.file_download_outlined, size: 16),
                  label: const LText('导入连接'),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  void _update(VoidCallback change) => setState(change);

  Future<void> _mutate(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = tr(context, LMessage('Action failed: {0}', [e])),
        );
      }
    }
  }

  Future<void> _groupAction(String group, String action) async {
    final provider = context.read<HostProvider>();
    if (action == 'rename') {
      var name = group;
      final target = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const LText("重命名 / 移动分组"),
          content: TextFormField(
            initialValue: group,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr(context, "分组路径"),
              hintText: tr(context, "例如：工作 / 生产环境"),
            ),
            onChanged: (value) => name = value,
            onFieldSubmitted: (value) => Navigator.pop(dialogContext, value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const LText("取消"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, name),
              child: const LText("保存"),
            ),
          ],
        ),
      );
      if (target == null || !mounted) return;
      await _mutate(() async {
        await provider.renameGroup(group, target);
        if (mounted) {
          setState(() {
            final old = 'group:$group';
            final moved = _expanded
                .where((key) => key == old || key.startsWith('$old/'))
                .toList();
            for (final key in moved) {
              _expanded.remove(key);
              _expanded.add(
                'group:${target.trim()}${key.substring(old.length)}',
              );
            }
            if (_group == group || (_group?.startsWith('$group/') ?? false)) {
              _group = '${target.trim()}${_group!.substring(group.length)}';
            }
          });
        }
      });
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const LText("移除分组"),
          content: LText(LMessage("移除“{0}”及子分组，其中的连接和凭据将保留为未分组。", [group])),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const LText("取消"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const LText("移除分组"),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await _mutate(() => provider.dissolveGroup(group));
      if (mounted) {
        setState(() {
          _chooseFilter('全部');
          _expanded.removeWhere(
            (key) => key == 'group:$group' || key.startsWith('group:$group/'),
          );
        });
      }
    }
  }

  Future<void> _export(List<Host> hosts) async {
    try {
      final location = await getSaveLocation(
        suggestedName: 'waytty-connections.json',
        acceptedTypeGroups: [
          const XTypeGroup(label: 'JSON', extensions: ['json']),
        ],
      );
      if (location == null) return;
      final data = const JsonEncoder.withIndent(
        '  ',
      ).convert(hosts.map(connectionMetadata).toList());
      await XFile.fromData(
        utf8.encode(data),
        mimeType: 'application/json',
      ).saveTo(location.path);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = tr(context, LMessage('Export failed: {0}', [e])),
        );
      }
    }
  }
}
