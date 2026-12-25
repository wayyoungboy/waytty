part of 'connection_center.dart';

String _endpoint(Host h) {
  final host = h.host.contains(':') && !h.host.startsWith('[')
      ? '[${h.host}]'
      : h.host;
  return '$host:${h.port}';
}

extension _ConnectionTable on _ConnectionCenterState {
  Widget _table(
    List<Host> hosts,
    List<Host> selected,
    HostProvider provider,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: LayoutBuilder(
      builder: (context, box) {
        final cols = _layout.columns;
        final compact = box.maxWidth < 880;
        final actions = compact ? 126.0 : 198.0;
        const check = 42.0;
        final total = cols.fold(0.0, (w, c) => w + c.width);
        final minWidth = cols.fold(0.0, (w, c) => w + c.minWidth);
        // Keep the layout responsive while preserving manual adjustments.
        final extra = math.max(0.0, box.maxWidth - actions - check - minWidth);
        final natural = {
          for (final c in cols)
            c: c.minWidth + (c.width - c.minWidth) * extra / (total - minWidth),
        };
        final widths = {
          for (final c in cols)
            c: math.max(
              c.minWidth,
              natural[c]! + (_layout.widthOffsets[c] ?? 0),
            ),
        };
        final width = math.max(
          box.maxWidth,
          widths.values.fold(actions + check, (w, v) => w + v),
        );

        Widget heading(HostColumn col, HealthMonitorService? health) {
          final index = cols.indexOf(col);
          if (index == cols.length - 1) return _heading(col, health);
          final next = cols[index + 1];
          return Stack(
            fit: StackFit.expand,
            children: [
              _heading(col, health),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 7,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    key: ValueKey('resize-${col.name}'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (details) => _update(() {
                      final delta = details.delta.dx.clamp(
                        math.max(col.minWidth, natural[col]! - 640) -
                            widths[col]!,
                        natural[col]! + 640 - widths[col]!,
                      );
                      final offsets = Map.of(_layout.widthOffsets);
                      offsets[col] = widths[col]! + delta - natural[col]!;
                      final adjacent = (widths[next]! - delta).clamp(
                        math.max(next.minWidth, natural[next]! - 640),
                        natural[next]! + 640,
                      );
                      offsets[next] = adjacent - natural[next]!;
                      _layout = _layout.copyWith(widthOffsets: offsets);
                    }),
                    onHorizontalDragEnd: (_) => _mutate(_layout.save),
                  ),
                ),
              ),
            ],
          );
        }

        final health = context.watch<HealthMonitorService?>();
        Widget row(Host? h) {
          final header = h == null;
          final checked = header
              ? selected.isNotEmpty && selected.length == hosts.length
              : _selected.contains(h.id);
          final partial = header && !checked && selected.isNotEmpty;
          return Container(
            height: header ? 46 : 52,
            decoration: BoxDecoration(
              color: header
                  ? const Color(0xFF090909)
                  : checked
                  ? const Color(0xFF142B1F)
                  : null,
              border: const Border(bottom: _line, left: _line, right: _line),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: check - 2,
                  child: Transform.scale(
                    scale: .82,
                    child: Checkbox(
                      tristate: header,
                      value: partial ? null : checked,
                      semanticLabel: header
                          ? tr(context, 'Select visible connections')
                          : h.label,
                      side: const BorderSide(color: Color(0xFF494949)),
                      onChanged: hosts.isEmpty
                          ? null
                          : (_) => _update(() {
                              if (h != null) {
                                _selectRow(h, hosts, checkbox: true);
                                return;
                              }
                              _anchor = null;
                              final ids = hosts.map((x) => x.id);
                              if (checked) {
                                _selected.removeAll(ids);
                              } else {
                                _selected.addAll(ids);
                              }
                            }),
                    ),
                  ),
                ),
                for (final col in cols)
                  Container(
                    width: widths[col],
                    alignment: Alignment.centerLeft,
                    decoration: header
                        ? const BoxDecoration(border: Border(left: _line))
                        : null,
                    child: header
                        ? heading(col, health)
                        : _cell(col, h, provider, health),
                  ),
                Expanded(
                  child: header
                      ? Container(
                          decoration: const BoxDecoration(
                            border: Border(left: _line),
                          ),
                          height: double.infinity,
                          padding: const EdgeInsets.only(left: 12, right: 6),
                          child: Row(
                            children: [
                              const Expanded(
                                child: LText(
                                  'Actions',
                                  style: _small,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                ),
                              ),
                              _icon(
                                Icons.settings_outlined,
                                'Column settings',
                                () => _configure(protocols: false),
                              ),
                            ],
                          ),
                        )
                      : _actions(h, provider, compact),
                ),
              ],
            ),
          );
        }

        Widget dataRow(Host h) => LongPressDraggable<Host>(
          key: ValueKey(h.id),
          data: h,
          feedback: Material(
            color: AppColors.card,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(h.label),
            ),
          ),
          child: Listener(
            onPointerDown: (_) => _modifiers[h.id] = _selectionKeys,
            child: InkWell(
              onDoubleTap: () => _connect(h),
              onTap: () => _update(() => _selectRow(h, hosts)),
              child: row(h),
            ),
          ),
        );
        return Scrollbar(
          controller: _tableScroll,
          thumbVisibility: width > box.maxWidth,
          notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            controller: _tableScroll,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Column(
                children: [
                  row(null),
                  Expanded(
                    child: hosts.isEmpty
                        ? _empty()
                        : ListView.builder(
                            controller: _rowsScroll,
                            itemCount: hosts.length,
                            itemExtent: 52,
                            itemBuilder: (_, i) => dataRow(hosts[i]),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _heading(HostColumn c, HealthMonitorService? health) {
    if (c == HostColumn.favorite) return const SizedBox.shrink();
    final sortable = c == HostColumn.name || c == HostColumn.address;
    final (asc, desc) = c == HostColumn.name
        ? (HostSortMode.nameAsc, HostSortMode.nameDesc)
        : (HostSortMode.hostAsc, HostSortMode.hostDesc);
    return InkWell(
      onTap: !sortable
          ? null
          : () => _update(() {
              _sort = _sort == asc
                  ? desc
                  : _sort == desc
                  ? null
                  : asc;
              _scrollToTop();
            }),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisAlignment: c == HostColumn.system || c == HostColumn.latency
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Expanded(
              child: LText(
                c.label,
                textAlign: c == HostColumn.system || c == HostColumn.latency
                    ? TextAlign.center
                    : TextAlign.start,
                style: _small,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (sortable) ...[
              Icon(
                _sort == asc
                    ? Icons.arrow_drop_up
                    : _sort == desc
                    ? Icons.arrow_drop_down
                    : Icons.unfold_more,
                size: 15,
                color: _sort == asc || _sort == desc
                    ? _green
                    : const Color(0xFF6C6C6C),
              ),
            ],
            if (c == HostColumn.latency &&
                health != null &&
                _page == ConnectionPage.ssh)
              _icon(
                Icons.refresh,
                'Refresh connected sessions',
                () => _mutate(health.tick),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell(
    HostColumn c,
    Host h,
    HostProvider provider,
    HealthMonitorService? health,
  ) {
    switch (c) {
      case HostColumn.favorite:
        return Center(
          child: _icon(
            h.favorite ? Icons.star : Icons.star_border,
            h.favorite ? '取消收藏' : '收藏',
            () => _mutate(
              () => provider.updateHost(h.copyWith(favorite: !h.favorite)),
            ),
            color: h.favorite ? Colors.amber : _muted,
          ),
        );
      case HostColumn.system:
        final asset = osIconAsset(h.detectedOs);
        return Center(
          child: asset == null
              ? Icon(
                  h.protocol == HostProtocol.telnet
                      ? Icons.settings_ethernet
                      : Icons.computer,
                  size: 19,
                  color: _muted,
                )
              : Tooltip(
                  message: h.detectedOs!,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: switch (h.detectedOs) {
                      'ubuntu' => const Color(0xFFE95420),
                      'debian' => const Color(0xFFA80030),
                      'fedora' => const Color(0xFF3267AD),
                      _ => const Color(0xFF252525),
                    },
                    child: SvgPicture.asset(asset, width: 22, height: 22),
                  ),
                ),
        );
      case HostColumn.latency:
        final reading = health?.healthFor(h.id) ?? SessionHealth.offline;
        final ms = reading.latencyMs;
        if (ms == null && reading.status == HealthStatus.offline) {
          return Center(
            child: Tooltip(
              message: tr(
                context,
                'Latency is available for connected SSH sessions',
              ),
              child: const Text('—', style: _small),
            ),
          );
        }
        final color = switch (reading.status) {
          HealthStatus.healthy => const Color(0xFF65BD38),
          HealthStatus.degraded => Colors.orange,
          _ => AppColors.red,
        };
        return Center(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              color: color.withValues(alpha: .09),
              border: Border.all(color: color.withValues(alpha: .22)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 6, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    ms == null ? '—' : '$ms ms',
                    style: const TextStyle(fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      case HostColumn.name:
        return _label(h.label);
      case HostColumn.address:
        if (_mask) return _label('••••••••');
        return Row(
          children: [
            Expanded(child: _label(_endpoint(h))),
            _icon(
              Icons.copy_outlined,
              'Copy address',
              () => _mutate(() async {
                await Clipboard.setData(ClipboardData(text: _endpoint(h)));
                if (mounted) AppSnack.info(context, 'Copied');
              }),
              color: _green,
            ),
            const SizedBox(width: 3),
          ],
        );
      case HostColumn.note:
        return _label(
          [h.note, ...h.tags].where((s) => s.isNotEmpty).join(' · '),
        );
      case HostColumn.info:
        return _info(h, provider);
    }
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 9),
    child: Tooltip(
      message: text,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12.5),
      ),
    ),
  );

  Widget _info(Host h, HostProvider provider) {
    final cap = provider.capacityFor(h.id);
    final os = h.detectedOs;
    String size(int bytes) =>
        SystemSnapshot.formatBytes(bytes).replaceFirst('.0 ', ' ');
    final labels = <String>[
      if (os != null && os.isNotEmpty)
        '${os[0].toUpperCase()}${os.substring(1)}',
      if (cap != null && cap.cores > 0)
        tr(context, LMessage('{0} cores', [cap.cores])),
      if (cap != null && cap.memory > 0)
        tr(context, LMessage('{0} RAM', [size(cap.memory)])),
      if (cap?.rootBytes != null)
        tr(context, LMessage('{0} disk', [size(cap!.rootBytes!)])),
      if (!_layout.columns.contains(HostColumn.note)) ...[
        ...h.tags,
        if (h.note.isNotEmpty) h.note,
      ],
    ];
    if (labels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Tooltip(
        message: labels.join(' · '),
        child: ClipRect(
          child: SizedBox(
            height: 24,
            width: double.infinity,
            child: Wrap(
              spacing: 6,
              runSpacing: 24,
              children: [
                for (final label in labels.take(6))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 3,
                      horizontal: 7,
                    ),
                    constraints: const BoxConstraints(maxWidth: 170),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1C1C),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFF3B3B3B)),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFCCCCCC),
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actions(Host host, HostProvider provider, bool compact) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    children: [
      SizedBox(
        height: 32,
        width: 68,
        child: FilledButton(
          onPressed: () => _connect(host),
          style: FilledButton.styleFrom(
            padding: EdgeInsets.zero,
            backgroundColor: const Color(0xFF36A36B),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          child: const LText(
            'Connect',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      if (!compact)
        TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(42, 32),
            foregroundColor: AppColors.textPrimary,
          ),
          onPressed: () => widget.onEdit(host),
          child: const LText('Edit', style: TextStyle(fontSize: 12)),
        ),
      PopupMenuButton<String>(
        tooltip: tr(context, "连接操作"),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) const LText('More', style: TextStyle(fontSize: 12)),
              const Icon(Icons.more_vert, size: 15),
            ],
          ),
        ),
        onSelected: (value) async {
          if (value == 'edit') widget.onEdit(host);
          if (value == 'duplicate') {
            await _mutate(() async {
              await provider.duplicateHost(host);
            });
            return;
          }
          if (value == 'delete') {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const LText("删除连接"),
                content: LText(LMessage("删除“{0}”及其保存的凭据？", [host.label])),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const LText("取消"),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const LText("删除"),
                  ),
                ],
              ),
            );
            if (confirmed == true) {
              await _mutate(() => provider.deleteHost(host.id));
              if (mounted) {
                _update(() => _selected.remove(host.id));
              }
            }
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'edit', child: LText("编辑连接")),
          PopupMenuItem(value: 'duplicate', child: LText("复制连接")),
          PopupMenuItem(value: 'delete', child: LText("删除连接")),
        ],
      ),
    ],
  );
}
