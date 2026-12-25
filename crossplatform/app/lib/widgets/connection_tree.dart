part of 'connection_center.dart';

const _views = ['全部', '收藏', '最近', '常用'];

/// Index direct children and recursive counts once, including empty groups.
class _GroupTreeData {
  final children = <String, List<String>>{};
  final direct = <String, List<Host>>{};
  final counts = <String, int>{};
  final views = <String, List<Host>>{};
  final paths = <String>[];

  _GroupTreeData(List<Host> hosts, List<String> pinned) {
    for (final view in _views) {
      views[view] = hosts
          .where((h) => _ConnectionCenterState._matchesView(h, view))
          .toList();
    }
    views['最近']!.sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
    views['常用']!.sort((a, b) => b.connectionCount.compareTo(a.connectionCount));
    for (final h in hosts) {
      (direct[h.group] ??= []).add(h);
    }
    final known = <String>{};
    for (final group in {...pinned, ...direct.keys}) {
      if (group.isEmpty) continue;
      final segments = group.split('/');
      var parent = '';
      for (var i = 0; i < segments.length; i++) {
        final path = segments.take(i + 1).join('/');
        if (path.isEmpty) continue;
        if (known.add(path)) {
          (children[parent] ??= []).add(path);
          paths.add(path);
        }
        counts[path] = (counts[path] ?? 0) + (direct[group]?.length ?? 0);
        parent = path;
      }
    }
    paths.sort();
    for (final list in children.values) {
      list.sort();
    }
  }
}

extension _ConnectionTree on _ConnectionCenterState {
  Widget _buildTree(_GroupTreeData tree, HostProvider provider, double width) {
    final entries = <Widget Function()>[];
    void addHosts(List<Host> hosts, int depth) {
      for (final h in hosts) {
        entries.add(
          () => _treeLine(
            depth: depth,
            selected: _focusedId == h.id || _selected.contains(h.id),
            onTap: () => _update(() {
              _chooseFilter('全部', h.group.isEmpty ? null : h.group);
              _focusedId = h.id;
              _searchController.text = _query = h.label;
            }),
            onDoubleTap: () => _connect(h),
            title: RichText(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              text: TextSpan(
                text: h.label,
                style: DefaultTextStyle.of(
                  context,
                ).style.copyWith(fontSize: 12),
              ),
            ),
          ),
        );
      }
    }

    void folder(String name, int depth, {bool view = false}) {
      final key = view ? 'view:$name' : 'group:$name';
      final opened = _expanded.contains(key);
      final count = view ? tree.views[name]!.length : tree.counts[name]!;
      final canOpen = count > 0 || (!view && tree.children.containsKey(name));
      final active = view ? _group == null && _filter == name : _group == name;
      void toggle() => _update(() {
        if (!_expanded.add(key)) _expanded.remove(key);
      });
      Widget row(bool drag) => _treeLine(
        depth: depth,
        selected: active || drag,
        opened: opened,
        onToggle: canOpen ? toggle : null,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              opened ? Icons.folder_open_outlined : Icons.folder_outlined,
              size: 14,
              color: AppColors.textPrimary,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: LText(
                view ? name : LRaw(name.split('/').last),
                style: const TextStyle(fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(' ($count)', style: _small),
          ],
        ),
        onTap: () => _update(() {
          _chooseFilter(view ? name : '全部', view ? null : name);
          if (!view && canOpen) _expanded.add(key);
        }),
        trailing: view
            ? null
            : SizedBox(
                width: 26,
                height: 26,
                child: PopupMenuButton<String>(
                  tooltip: tr(context, '分组操作'),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_horiz, size: 15, color: _muted),
                  onSelected: (action) => _groupAction(name, action),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: LText('重命名 / 移动分组')),
                    PopupMenuItem(value: 'dissolve', child: LText('移除分组，保留连接')),
                  ],
                ),
              ),
      );
      entries.add(
        () => view
            ? row(false)
            : DragTarget<Host>(
                onAcceptWithDetails: (d) => _mutate(() async {
                  final current = provider.byId(d.data.id);
                  if (current != null) {
                    await provider.updateHost(current.copyWith(group: name));
                  }
                }),
                builder: (_, candidates, _) => row(candidates.isNotEmpty),
              ),
      );
      if (!opened) return;
      if (view) {
        addHosts(tree.views[name]!, depth + 1);
      } else {
        for (final child in tree.children[name] ?? const <String>[]) {
          folder(child, depth + 1);
        }
        addHosts(tree.direct[name] ?? [], depth + 1);
      }
    }

    for (final view in _views.skip(1)) {
      folder(view, 0, view: true);
    }
    for (final path in tree.children[''] ?? const <String>[]) {
      folder(path, 0);
    }
    addHosts(tree.direct[''] ?? [], 0);
    return Container(
      width: width,
      decoration: const BoxDecoration(border: Border(right: _line)),
      child: Column(
        children: [
          Container(
            height: 47,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: const BoxDecoration(border: Border(bottom: _line)),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: tr(context, '分组侧栏'),
                    child: InkWell(
                      onTap: () => _update(() => _showGroups = false),
                      child: const Row(
                        children: [
                          Icon(Icons.menu_open, size: 15),
                          SizedBox(width: 4),
                          Flexible(
                            child: LText(
                              'Collapse',
                              style: TextStyle(fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _button(Icons.add, '分组', widget.onNewGroup, tooltip: '新建分组'),
                const SizedBox(width: 6),
                _button(
                  Icons.add,
                  _page.label,
                  () => widget.onAdd(_protocol!, _group),
                  tooltip: '新建连接',
                ),
              ],
            ),
          ),
          InkWell(
            onTap: _resetFilters,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 8, 5),
              child: Row(
                children: [
                  const Expanded(
                    child: LText('全部', style: TextStyle(fontSize: 12)),
                  ),
                  _icon(
                    Icons.unfold_less,
                    'Collapse all',
                    () => _update(_expanded.clear),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: entries.length,
              itemExtent: 28,
              itemBuilder: (_, i) => entries[i](),
            ),
          ),
        ],
      ),
    );
  }

  Widget _treeLine({
    required int depth,
    required Widget title,
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onDoubleTap,
    VoidCallback? onToggle,
    bool opened = false,
    Widget? trailing,
  }) => Padding(
    padding: EdgeInsets.only(left: 12 + math.min(depth, 6) * 20.0, right: 8),
    child: Row(
      children: [
        SizedBox(
          width: 20,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const VerticalDivider(width: 1, color: Color(0xFF414141)),
              if (onToggle != null)
                Material(
                  color: Colors.black,
                  child: InkWell(
                    onTap: onToggle,
                    child: Tooltip(
                      message: tr(context, opened ? 'Collapse' : 'Expand'),
                      child: Icon(
                        opened ? Icons.arrow_drop_down : Icons.arrow_right,
                        size: 17,
                      ),
                    ),
                  ),
                ),
              if (onToggle == null)
                const Positioned(
                  left: 10,
                  right: 0,
                  child: Divider(color: Color(0xFF414141)),
                ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Material(
              borderRadius: BorderRadius.circular(5),
              color: selected ? const Color(0xFF214631) : Colors.transparent,
              child: InkWell(
                onTap: onTap,
                onDoubleTap: onDoubleTap,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Row(
                    children: [
                      Expanded(child: title),
                      ?trailing,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
