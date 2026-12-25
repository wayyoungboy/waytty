import 'package:flutter_test/flutter_test.dart';
import 'package:yourssh/models/system_snapshot.dart';

void main() {
  test('monitor parses display metadata, bounded processes and disk rates', () {
    SystemSnapshot sample(int seconds, int reads, int writes) =>
        SystemSnapshot.fromShellOutput('''
__INFO__
PRETTY_NAME="Ubuntu 24.04 LTS"
UTC +0000
__UPTIME__
$seconds.2 0.0
__DISK__
Filesystem 1K-blocks Used Available Use% Mounted on
/dev/vda1 100000 45000 49500 48% /
__MOUNTS__
/dev/vda1 / ext4 rw 0 0
__IO__
252 1 vda1 120 0 $reads 0 33 0 $writes 0 0 0 0
bad
__TASKS__
 11.2  1.3 example
  5.2  0.2 task worker
nan 1 invalid
0.1 bad ignored
''');
    final first = sample(12, 40, 80);
    final next = sample(17, 50, 100);
    expect(first.systemName, 'Ubuntu 24.04 LTS');
    expect(first.timeZone, 'UTC +0000');
    expect(first.processes.map((p) => p.name), ['example', 'task worker']);
    expect(first.disks.single.fileSystem, 'ext4');
    expect(first.disks.single.availableKb, 49500);
    expect(next.diskRate(next.disks.single, first), (read: 1024, write: 2048));
    expect(first.diskRate(first.disks.single, next), isNull);
    expect(sample(22, 20, 40).diskRate(first.disks.single, next), isNull);
    expect(next.diskRate(next.disks.single, null), isNull);
  });
  test('CPU guest counters are not double-counted', () {
    final s = SystemSnapshot.fromShellOutput('''
__CPU1__
cpu 100 0 0 900 0 0 0 0 50 0
__CPU2__
cpu 150 0 0 950 0 0 0 0 100 0
''');
    expect(s.cpuPercent, 50);
  });
  test(
    'load, swap and per-interface counters parse without loopback double counting',
    () {
      final s = SystemSnapshot.fromShellOutput('''
__LOAD__
0.25 0.50 0.75 2/100 222
__MEM__
MemTotal: 1000 kB
MemAvailable: 400 kB
SwapTotal: 200 kB
SwapFree: 50 kB
__NET__
lo: 10 0 0 0 0 0 0 0 10 0 0 0 0 0 0 0
eth0: 1000 0 0 0 0 0 0 0 2000 0 0 0 0 0 0 0
docker0: 3000 0 0 0 0 0 0 0 4000 0 0 0 0 0 0 0
bad: invalid
''');
      expect(s.loadAverages, [0.25, 0.50, 0.75]);
      expect(s.totalSwapBytes, 200 * 1024);
      expect(s.usedSwapBytes, 150 * 1024);
      expect(s.network.map((n) => n.interface), ['eth0', 'docker0']);
      expect(s.network.first.rxBytes, 1000);
      expect(s.network.first.txBytes, 2000);
    },
  );
  test('TCP and UDP listening on the same port remain distinct', () {
    final s = SystemSnapshot.fromShellOutput('''
__PORTS__
tcp LISTEN 0 128 0.0.0.0:53 0.0.0.0:* users:(("dns",pid=1,fd=3))
udp UNCONN 0 0 0.0.0.0:53 0.0.0.0:* users:(("dns",pid=1,fd=4))
''');
    expect(s.ports.map((p) => p.protocol), ['tcp', 'udp']);
  });
}
