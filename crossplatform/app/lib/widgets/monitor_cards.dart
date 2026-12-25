import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:waytty_l10n/waytty_l10n.dart';

import '../models/host.dart';
import '../models/network_stats.dart';
import '../models/system_snapshot.dart';
import 'cpu_monitor_section.dart';
import 'workspace_chrome.dart';

const _muted = Color(0xFFA6A6A6);
const _violet = Color(0xFFBAA7E6);
const _rose = Color(0xFFE19888);
const _rule = Divider(height: 14, color: Color(0xFF303030));

class MonitorCard extends StatelessWidget {
  final IconData? icon;
  final String? title, badge;
  final Widget child;
  final Widget? trend;

  const MonitorCard({
    super.key,
    this.icon,
    this.title,
    this.badge,
    this.trend,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 7),
    padding: const EdgeInsets.all(9),
    decoration: BoxDecoration(
      color: const Color(0xff191919),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: workspaceDivider.color),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(
        fontSize: 11,
        color: Color(0xFFDEDEDE),
        height: 1.3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Icon(icon, size: 16, color: workspaceGreen),
                const SizedBox(width: 7),
                Flexible(
                  flex: 2,
                  child: LText(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 6),
                if (trend != null)
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: trend!,
                    ),
                  )
                else
                  const Spacer(),
                if (badge != null)
                  Expanded(
                    flex: trend == null ? 5 : 3,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 2,
                          horizontal: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xff233023),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Tooltip(
                          message: badge!,
                          child: Text(
                            badge!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: workspaceGreen),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            _rule,
          ],
          child,
        ],
      ),
    ),
  );
}

class MonitorCards extends StatelessWidget {
  final Host host;
  final SystemSnapshot snapshot;
  final List<SystemSnapshot> history;
  final Map<String, NetworkStatsDelta> rates;
  final bool stale;
  const MonitorCards({
    super.key,
    required this.host,
    required this.snapshot,
    required this.history,
    required this.rates,
    required this.stale,
  });

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return Column(
      children: [
        MonitorCard(
          icon: Icons.desktop_windows_outlined,
          title: 'System',
          badge: s.systemName ?? host.detectedOs,
          child: Column(
            children: [
              _pair('Hostname', host.host),
              if (s.timeZone != null) _pair('Time zone', s.timeZone!),
              _pair('Uptime', SystemSnapshot.formatUptime(s.uptime)),
              if (s.loadAverages.isNotEmpty)
                _pair(
                  'Load (1/5/15m)',
                  s.loadAverages.map((n) => n.toStringAsFixed(2)).join(' / '),
                ),
            ],
          ),
        ),
        MonitorCard(
          child: CpuMonitorSection(
            compact: true,
            snapshot: s,
            history: history,
          ),
        ),
        _memory(),
        if (s.network.isEmpty)
          const MonitorCard(
            icon: Icons.swap_vert,
            title: 'Network',
            child: LText('Network counters unavailable'),
          ),
        for (final network in s.network) _network(network),
        for (final disk in s.disks) _disk(disk),
        if (s.processes.isNotEmpty)
          MonitorCard(
            icon: Icons.format_list_bulleted,
            title: 'Processes',
            child: Column(
              children: [
                _processRow(
                  'CPU %',
                  'MEM %',
                  tr(context, 'Command'),
                  heading: true,
                ),
                for (final p in s.processes)
                  _processRow(
                    p.cpu.toStringAsFixed(1),
                    p.memory.toStringAsFixed(1),
                    p.name,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _processRow(
    String cpu,
    String mem,
    String command, {
    bool heading = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 54,
          child: Text(
            cpu,
            style: TextStyle(color: heading ? _muted : workspaceGreen),
          ),
        ),
        SizedBox(
          width: 54,
          child: Text(mem, style: TextStyle(color: heading ? _muted : _violet)),
        ),
        Expanded(
          child: Text(command, overflow: TextOverflow.ellipsis, maxLines: 1),
        ),
      ],
    ),
  );

  Widget _pair(String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Flexible(
          flex: 2,
          child: LText(
            name,
            style: const TextStyle(color: _muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          flex: 3,
          child: Tooltip(
            message: value,
            child: FittedBox(
              alignment: Alignment.centerRight,
              fit: BoxFit.scaleDown,
              child: Text(value),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _tile(String name, String value, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF222222),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: LText(name, style: TextStyle(color: color)),
          ),
          const SizedBox(height: 3),
          FittedBox(fit: BoxFit.scaleDown, child: Text(value)),
        ],
      ),
    ),
  );

  Widget _memory() {
    final s = snapshot;
    final total = s.totalMemBytes;
    final used = s.usedMemBytes.clamp(0, total);
    final available = total - used;
    final free = s.freeMemBytes?.clamp(0, available);
    final percent = total == 0 ? 0.0 : used / total;
    return MonitorCard(
      icon: Icons.grid_view_outlined,
      title: 'Memory',
      badge: total == 0 ? '—' : SystemSnapshot.formatBytes(total),
      trend: _chart([
        for (final item in history)
          item.totalMemBytes == 0
              ? null
              : item.usedMemBytes / item.totalMemBytes,
      ], peak: 1),
      child: Column(
        children: [
          if (total > 0)
            Row(
              children: [
                SizedBox.square(
                  dimension: 49,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CircularProgressIndicator(
                          value: 1,
                          strokeWidth: 5,
                          color: workspaceGreen,
                        ),
                      ),
                      Positioned.fill(
                        child: CircularProgressIndicator(
                          value: 1 - (free ?? available) / total,
                          strokeWidth: 5,
                          color: _muted,
                        ),
                      ),
                      Positioned.fill(
                        child: CircularProgressIndicator(
                          value: percent,
                          strokeWidth: 5,
                          color: _rose,
                        ),
                      ),
                      Text(
                        '${(100 * percent).round()}%',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                _tile('Used', SystemSnapshot.formatBytes(used), _rose),
                if (free != null)
                  _tile(
                    'Reclaimable',
                    SystemSnapshot.formatBytes(available - free),
                    _muted,
                  ),
                _tile(
                  free == null ? 'Available' : 'Free',
                  SystemSnapshot.formatBytes(free ?? available),
                  workspaceGreen,
                ),
              ],
            ),
          if (s.totalSwapBytes > 0) ...[
            const SizedBox(height: 5),
            _pair(
              'Swap',
              '${SystemSnapshot.formatBytes(s.usedSwapBytes)} / ${SystemSnapshot.formatBytes(s.totalSwapBytes)}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _network(NetworkStats net) {
    final deltas = <NetworkStatsDelta?>[];
    for (var i = 1; i < history.length; i++) {
      final current = history[i].network
          .where((n) => n.interface == net.interface)
          .firstOrNull;
      deltas.add(
        current == null
            ? null
            : history[i].networkRate(current, history[i - 1]),
      );
    }
    final rate = rates[net.interface];
    return MonitorCard(
      icon: Icons.swap_vert,
      title: 'Network',
      badge: net.interface,
      trend: _chart(
        [for (final d in deltas) d?.rxBytesPerSec.toDouble()],
        secondary: [for (final d in deltas) d?.txBytesPerSec.toDouble()],
      ),
      child: Column(
        children: [
          if (rate == null)
            const LText(
              'Waiting for next sample',
              style: TextStyle(color: _muted),
            ),
          _rate(
            '↓ Receive {0}',
            rate?.rxBytesPerSec,
            net.rxBytes,
            workspaceGreen,
          ),
          _rate('↑ Send {0}', rate?.txBytesPerSec, net.txBytes, _violet),
        ],
      ),
    );
  }

  Widget _rate(String name, int? speed, int total, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: LText(
              LMessage(name, [
                speed == null ? '—' : NetworkStats.formatBytes(speed),
              ]),
              style: TextStyle(color: color),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(SystemSnapshot.formatBytes(total)),
      ],
    ),
  );

  Widget _disk(DiskMount disk) {
    final rate = snapshot.diskRate(
      disk,
      stale || history.length < 2 ? null : history[history.length - 2],
    );
    final available = disk.availableKb;
    return MonitorCard(
      icon: Icons.storage_outlined,
      title: 'Disk',
      badge: disk.fileSystem ?? disk.source,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: disk.source,
                  child: Text(
                    disk.mountPoint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              Text(
                '${SystemSnapshot.formatBytes(disk.usedKb * 1024)} / ${SystemSnapshot.formatBytes(disk.totalKb * 1024)}',
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: disk.usedPercent,
            minHeight: 5,
            color: workspaceGreen,
            backgroundColor: const Color(0xff363636),
          ),
          const SizedBox(height: 7),
          if (available != null)
            _pair('Available', SystemSnapshot.formatBytes(available * 1024)),
          Row(
            children: [
              _tile(
                'Read',
                rate == null ? '—' : NetworkStats.formatBytes(rate.read),
                workspaceGreen,
              ),
              _tile(
                'Write',
                rate == null ? '—' : NetworkStats.formatBytes(rate.write),
                _violet,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chart(
    List<double?> data, {
    List<double?> secondary = const [],
    double? peak,
  }) => SizedBox(
    height: 20,
    child: CustomPaint(painter: _Chart(data, secondary, peak)),
  );
}

class _Chart extends CustomPainter {
  final List<double?> primary, secondary;
  final double? peak;
  _Chart(this.primary, this.secondary, this.peak);

  @override
  void paint(Canvas canvas, Size size) {
    final max =
        peak ??
        [
          ...primary,
          ...secondary,
        ].whereType<double>().fold<double>(1, math.max);
    void line(List<double?> values, Color color) {
      if (values.length < 2) return;
      final path = Path();
      var gap = true;
      for (var i = 0; i < values.length; i++) {
        final n = values[i];
        if (n == null) {
          gap = true;
          continue;
        }
        final x = size.width * i / (values.length - 1);
        final y = size.height * (1 - (n / max).clamp(0, 1));
        if (gap) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
        gap = false;
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 1.3
          ..style = PaintingStyle.stroke,
      );
    }

    line(primary, workspaceGreen);
    line(secondary, _violet);
  }

  @override
  bool shouldRepaint(_Chart oldDelegate) => true;
}
