import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:waytty_l10n/waytty_l10n.dart';
import '../models/system_snapshot.dart';
import '../theme/app_theme.dart';

/// The view selection only changes presentation; every poll samples all CPUs.
class CpuMonitorSection extends StatefulWidget {
  final bool compact;
  final SystemSnapshot snapshot;
  final List<SystemSnapshot> history;
  const CpuMonitorSection({
    super.key,
    this.compact = false,
    required this.snapshot,
    required this.history,
  });

  @override
  State<CpuMonitorSection> createState() => _CpuMonitorSectionState();
}

class _CpuMonitorSectionState extends State<CpuMonitorSection> {
  static const _overall = 'overall';
  static const _all = 'all';
  late String _selected = widget.compact ? _all : _overall;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant CpuMonitorSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selected != _overall &&
        _selected != _all &&
        !widget.snapshot.cpuCorePercent.keys.any(
          (id) => _selected == 'core:$id',
        )) {
      _selected = _overall;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final ids = snapshot.cpuCorePercent.keys.toList()..sort();
    final coreId = _selected.startsWith('core:')
        ? int.parse(_selected.substring(5))
        : null;
    if (widget.compact) return _compactView(ids, coreId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const LText(
              'CPU',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
            const SizedBox(width: 12),
            Expanded(child: DropdownButtonHideUnderline(child: _selector(ids))),
          ],
        ),
        const SizedBox(height: 6),
        if (ids.isNotEmpty)
          LText(
            LMessage('Logical cores: {0}', [ids.length]),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 10,
            ),
          ),
        const SizedBox(height: 6),
        if (coreId != null)
          _meter(
            snapshot.cpuCorePercent[coreId],
            widget.history.map((s) => s.cpuCorePercent[coreId]).toList(),
          )
        else
          _meter(
            snapshot.cpuPercent,
            widget.history
                .map((s) => s.cpuAvailable ? s.cpuPercent : null)
                .toList(),
          ),
        if (ids.isEmpty)
          const LText(
            'Per-core data unavailable',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
        if (_selected == _all && ids.isNotEmpty) ...[
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = math.max(1, (constraints.maxWidth / 140).floor());
              final rows = (ids.length / columns).ceil();
              return SizedBox(
                height: math.min(rows * 90.0, 360.0),
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: GridView.builder(
                    controller: _scroll,
                    primary: false,
                    padding: const EdgeInsets.only(right: 8),
                    itemCount: ids.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: 82,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    itemBuilder: (_, index) {
                      final id = ids[index];
                      return Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: _meter(
                          snapshot.cpuCorePercent[id],
                          widget.history
                              .map((s) => s.cpuCorePercent[id])
                              .toList(),
                          coreId: id,
                          compact: true,
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _selector(List<int> ids) => DropdownButton<String>(
    value: _selected,
    isExpanded: true,
    isDense: true,
    menuMaxHeight: 280,
    dropdownColor: AppColors.card,
    iconSize: 16,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: AppColors.textPrimary,
      fontSize: widget.compact ? 11 : 12,
    ),
    items: [
      const DropdownMenuItem(
        value: _overall,
        child: LText('Overall', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      const DropdownMenuItem(
        value: _all,
        child: LText('All cores', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      for (final id in ids)
        DropdownMenuItem(
          value: 'core:$id',
          child: LText(
            LMessage('Core {0}', [id]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: (value) {
      if (value != null) setState(() => _selected = value);
    },
  );

  Widget _compactView(List<int> ids, int? core) {
    final s = widget.snapshot;
    final current = core != null
        ? s.cpuCorePercent[core]
        : s.cpuAvailable
        ? s.cpuPercent
        : null;
    return Column(
      children: [
        Row(
          children: [
            const Icon(
              Icons.memory_outlined,
              size: 16,
              color: Color(0xFF87BB87),
            ),
            const SizedBox(width: 7),
            const LText('CPU', style: TextStyle(fontSize: 12)),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 24,
                child: CustomPaint(
                  painter: _CpuTrendPainter(
                    widget.history
                        .map(
                          (item) => core == null
                              ? item.cpuAvailable
                                    ? item.cpuPercent
                                    : null
                              : item.cpuCorePercent[core],
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 82,
              child: DropdownButtonHideUnderline(child: _selector(ids)),
            ),
          ],
        ),
        const Divider(height: 14, color: Color(0xFF303030)),
        if (core != null || _selected == _overall || ids.isEmpty)
          _compactMeter(core == null ? 'Σ' : '$core', current)
        else ...[
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              current == null ? '—' : '${current.toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 11, color: Color(0xFF96CB96)),
            ),
          ),
          SizedBox(
            height: math.min(ids.length * 22.0, 132.0),
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: ids.length > 6,
              child: ListView.builder(
                controller: _scroll,
                primary: false,
                padding: EdgeInsets.zero,
                itemCount: ids.length,
                itemExtent: 22,
                itemBuilder: (_, index) => _compactMeter(
                  '${ids[index]}',
                  s.cpuCorePercent[ids[index]],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _compactMeter(String label, double? value) => SizedBox(
    height: 22,
    child: Row(
      children: [
        SizedBox(
          width: 28,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 12,
            child: CustomPaint(painter: _Segments(value)),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(
            value == null ? '—' : '${value.toStringAsFixed(1)}%',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  Widget _meter(
    double? percent,
    List<double?> values, {
    int? coreId,
    bool compact = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (coreId != null) ...[
              Expanded(
                child: LText(
                  LMessage('Core {0}', [coreId]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            if (percent != null)
              Text(
                '${percent.toStringAsFixed(1)}%',
                style: TextStyle(
                  color: percent > 85 ? AppColors.red : AppColors.textPrimary,
                  fontSize: 11,
                ),
              )
            else
              Flexible(
                child: LText(
                  'Waiting for valid sample',
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: (percent ?? 0).clamp(0.0, 100.0) / 100,
            minHeight: 4,
            backgroundColor: AppColors.border,
            color: (percent ?? 0) > 85 ? AppColors.red : AppColors.accent,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: compact ? 20 : 32,
          width: double.infinity,
          child: CustomPaint(painter: _CpuTrendPainter(values)),
        ),
      ],
    );
  }
}

class _CpuTrendPainter extends CustomPainter {
  final List<double?> values;
  const _CpuTrendPainter(this.values);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1,
    );
    if (values.length < 2) return;
    final path = Path();
    var connected = false;
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (value == null) {
        connected = false;
        continue;
      }
      final x = size.width * i / (values.length - 1);
      final y = size.height * (1 - value.clamp(0.0, 100.0) / 100);
      if (connected) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
      }
      connected = true;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_CpuTrendPainter oldDelegate) =>
      !listEquals(values, oldDelegate.values);
}

class _Segments extends CustomPainter {
  const _Segments(this.value);
  final double? value;
  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(1, (size.width / 4).floor());
    final step = size.width / count;
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final lit = value != null && i / count < value! / 100;
      paint.color = !lit
          ? const Color(0xFF2E2E2E)
          : i / count > .85
          ? const Color(0xFFDA7962)
          : i / count > .65
          ? const Color(0xFFE2BA60)
          : const Color(0xFF81BC7A);
      canvas.drawRect(
        Rect.fromLTWH(i * step, 0, math.max(0, step - 1), size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Segments old) => value != old.value;
}
