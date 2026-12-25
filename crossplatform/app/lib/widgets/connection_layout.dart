import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waytty_l10n/waytty_l10n.dart';

enum ConnectionPage {
  ssh('SSH'),
  telnet('Telnet'),
  tunnels('隧道'),
  serial('Serial');

  const ConnectionPage(this.label);
  final String label;
}

enum HostColumn {
  favorite('收藏', 44, 34),
  system('System', 80, 53),
  latency('Latency', 100, 76),
  name('名称', 150, 110),
  address('地址', 150, 119),
  info('Information', 280, 120),
  note('备注 / 标签', 160, 98);

  const HostColumn(this.label, this.width, this.minWidth);
  final String label;
  final double width, minWidth;
}

/// Only presentation preferences, never host data. Unknown/duplicate keys
/// are ignored so a saved layout is safe across app versions.
class ConnectionLayout {
  static const _columnsKey = 'waytty.connections.columns.v1';
  static const _widthsKey = 'waytty.connections.widths.v1';
  static const _pagesKey = 'waytty.connections.protocols.v1';
  static const defaultColumns = [
    HostColumn.favorite,
    HostColumn.system,
    HostColumn.latency,
    HostColumn.name,
    HostColumn.address,
    HostColumn.info,
  ];

  final List<HostColumn> columns;
  final List<ConnectionPage> pages;
  final Map<HostColumn, double> widthOffsets;
  const ConnectionLayout({
    this.columns = defaultColumns,
    this.pages = ConnectionPage.values,
    this.widthOffsets = const {},
  });

  ConnectionLayout copyWith({
    List<HostColumn>? columns,
    List<ConnectionPage>? pages,
    Map<HostColumn, double>? widthOffsets,
  }) => ConnectionLayout(
    columns: columns ?? this.columns,
    pages: pages ?? this.pages,
    widthOffsets: widthOffsets ?? this.widthOffsets,
  );

  static Future<ConnectionLayout> load() async {
    final prefs = await SharedPreferences.getInstance();
    List<T> restore<T extends Enum>(
      String key,
      List<T> values,
      List<T> fallback,
    ) {
      final saved = prefs.get(key);
      if (saved is! List) return fallback;
      final byName = values.asNameMap();
      final restored = saved.map((id) => byName[id]).whereType<T>().toSet();
      return restored.isEmpty ? fallback : restored.toList();
    }

    final cols = restore(_columnsKey, HostColumn.values, defaultColumns);
    final widths = <HostColumn, double>{};
    final stored = prefs.get(_widthsKey);
    if (stored is List) {
      for (final entry in stored.whereType<String>()) {
        final parts = entry.split(':');
        if (parts.length != 2) continue;
        final column = HostColumn.values.asNameMap()[parts.first];
        final offset = double.tryParse(parts.last);
        if (column != null && offset != null && offset.isFinite) {
          widths[column] = offset.clamp(-640.0, 640.0);
        }
      }
    }
    return ConnectionLayout(
      widthOffsets: widths,
      columns: cols.contains(HostColumn.name) ? cols : defaultColumns,
      pages: restore(_pagesKey, ConnectionPage.values, ConnectionPage.values),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_widthsKey, [
      for (final e in widthOffsets.entries) '${e.key.name}:${e.value}',
    ]);
    await prefs.setStringList(_columnsKey, columns.map((c) => c.name).toList());
    await prefs.setStringList(_pagesKey, pages.map((p) => p.name).toList());
  }
}

/// Work on a copy until the user applies the order and visibility.
Future<List<T>?> editConnectionLayout<T extends Enum>(
  BuildContext context, {
  required String title,
  required List<T> selected,
  required List<T> options,
  required List<T> defaults,
  required String Function(T) label,
  T? fixed,
  VoidCallback? onRestore,
}) {
  var order = [...selected, ...options.where((o) => !selected.contains(o))];
  var shown = selected.toSet();
  return showDialog<List<T>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        return AlertDialog(
          title: LText(title, style: const TextStyle(fontSize: 16)),
          contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          content: SizedBox(
            width: 320,
            height: order.length * 42,
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: order.length,
              onReorderItem: (from, to) => update(() {
                final item = order.removeAt(from);
                order.insert(to, item);
              }),
              itemBuilder: (context, index) {
                final item = order[index];
                final disabled =
                    item == fixed ||
                    (shown.length == 1 && shown.contains(item));
                return SizedBox(
                  key: ValueKey(item),
                  height: 42,
                  child: Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: LText(label(item)),
                          value: shown.contains(item),
                          onChanged: disabled
                              ? null
                              : (value) => update(() {
                                  if (value == true) {
                                    shown.add(item);
                                  } else {
                                    shown.remove(item);
                                  }
                                }),
                        ),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(Icons.drag_indicator, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => update(() {
                onRestore?.call();
                order = List.of(options);
                shown = defaults.toSet();
              }),
              child: const LText('Restore defaults'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const LText('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialog, order.where(shown.contains).toList()),
              child: const LText('Apply'),
            ),
          ],
        );
      },
    ),
  );
}
