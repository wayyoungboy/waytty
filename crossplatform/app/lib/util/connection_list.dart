import 'dart:convert';

import '../models/host.dart';
import '../models/proxy_settings.dart';
import 'import_parsers.dart';

/// The portable list contains connection metadata only. Host.toJson also
/// carries executable templates, local key references and environment data.
Map<String, dynamic> connectionMetadata(Host host) => {
  'label': host.label,
  'host': host.host,
  'port': host.port,
  'username': host.username,
  'protocol': host.protocol.name,
  'group': host.group,
  'tags': host.tags,
  'favorite': host.favorite,
  'note': host.note,
  if (host.jumpHostIds.isNotEmpty || host.proxyType != ProxyType.none)
    'requiresRoute': true,
};

typedef ConnectionIdentity = (HostProtocol, String, int, String);
ConnectionIdentity connectionIdentity(Host h) =>
    (h.protocol, h.host.trim().toLowerCase(), h.port, h.username);

class ConnectionListParser extends ImportParser {
  const ConnectionListParser();

  @override
  ParseResult parse(String input) {
    final dynamic value;
    try {
      value = jsonDecode(input);
    } on FormatException {
      throw const FormatException('Invalid JSON connection list');
    }
    final rows = value is Map && value['hosts'] is List
        ? value['hosts'] as List
        : value is List
        ? value
        : [value];
    final hosts = <Host>[];
    final warnings = <String>[];
    for (final (index, row) in rows.indexed) {
      final host = row is Map<String, dynamic> ? _parse(row) : null;
      if (host == null) {
        warnings.add((index + 1).toString());
      } else {
        hosts.add(host);
      }
    }
    return (hosts: hosts, warnings: warnings);
  }

  Host? _parse(Map<String, dynamic> row) {
    if ((row['requiresRoute'] ?? false) != false ||
        (row['jumpHostId'] ?? '') != '' ||
        (row['jumpHostIds'] != null &&
            (row['jumpHostIds'] is! List ||
                (row['jumpHostIds'] as List).isNotEmpty)) ||
        (row['proxyType'] ?? 'none') != 'none') {
      return null;
    }
    final protocol = switch (row['protocol'] ?? 'ssh') {
      'ssh' => HostProtocol.ssh,
      'telnet' => HostProtocol.telnet,
      _ => null,
    };
    if (protocol == null) return null;
    final address = row['host'];
    final username =
        row['username'] ?? (protocol == HostProtocol.ssh ? 'root' : '');
    final port = int.tryParse((row['port'] ?? protocol.defaultPort).toString());
    if (address is! String ||
        address.trim().isEmpty ||
        RegExp(r'\s').hasMatch(address.trim()) ||
        username is! String ||
        (protocol == HostProtocol.ssh && username.trim().isEmpty) ||
        port == null ||
        port < 1 ||
        port > 65535) {
      return null;
    }
    String field(String key) => row[key] is String ? row[key] as String : '';
    return Host(
      label: field('label'),
      host: address.trim(),
      port: port,
      protocol: protocol,
      username: username.trim(),
      group: field('group'),
      tags: row['tags'] is List
          ? (row['tags'] as List).whereType<String>().toList()
          : [],
      note: field('note'),
      favorite: row['favorite'] == true,
    );
  }
}
