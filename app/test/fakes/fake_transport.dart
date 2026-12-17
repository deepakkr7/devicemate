import 'dart:async';
import 'dart:convert';

import 'package:devicemate/ble/ble_transport.dart';
import 'package:devicemate/ble/device_exception.dart';
import 'package:devicemate/ble/gatt_uuids.dart';

/// In-memory BleTransport: records writes, serves scripted reads, and lets a
/// test push notifications and link changes.
class FakeTransport implements BleTransport {
  final writes = <(CharKey, String)>[];
  final ops = <String>[]; // "write timeSync", "read status", ...
  final reads = <CharKey, List<String>>{}; // queued responses, last one repeats
  final _link = StreamController<LinkState>.broadcast();
  final _notify = <CharKey, StreamController<String>>{};
  LinkState _current = LinkState.disconnected;

  /// Called after each write; use it to answer commands with acks.
  void Function(CharKey key, Map<String, dynamic> payload)? onWrite;

  void setLink(LinkState s) {
    _current = s;
    _link.add(s);
  }

  void push(CharKey k, String json) => _ctrl(k).add(json);

  void ack(String id, {bool ok = true, String? err, int? ruleId}) => push(
        CharKey.commandAck,
        jsonEncode({'id': id, 'ok': ok, 'err': err, 'rule_id': ?ruleId}),
      );

  /// Acks every command/rules write with ok:true.
  void autoAck({int? ruleId}) => onWrite = (k, p) {
        if (k == CharKey.command || k == CharKey.rules) {
          scheduleMicrotask(() => ack(p['id'] as String, ruleId: ruleId));
        }
      };

  StreamController<String> _ctrl(CharKey k) => _notify.putIfAbsent(k, StreamController<String>.broadcast);

  @override
  Stream<LinkState> get linkState => _link.stream;

  @override
  LinkState get current => _current;

  /// What the next scan finds; set [scanError] to make it fail instead.
  List<ScanHit> scanHits = const [ScanHit(id: 'AA:BB', name: 'DeviceMate', rssi: -50)];
  Object? scanError;

  @override
  Stream<List<ScanHit>> scan({Duration timeout = const Duration(seconds: 8)}) {
    final e = scanError;
    return e != null ? Stream.error(e) : Stream.value(scanHits);
  }

  @override
  Future<void> connect(String deviceId) async {
    ops.add('connect');
    setLink(LinkState.connected);
  }

  @override
  Future<void> disconnect() async => setLink(LinkState.disconnected);

  @override
  Future<String> read(CharKey k) async {
    _guard();
    ops.add('read ${k.name}');
    final q = reads[k];
    if (q == null || q.isEmpty) throw StateError('no scripted read for $k');
    return q.length > 1 ? q.removeAt(0) : q.first;
  }

  @override
  Future<void> write(CharKey k, String json) async {
    _guard();
    ops.add('write ${k.name}');
    writes.add((k, json));
    onWrite?.call(k, jsonDecode(json) as Map<String, dynamic>);
  }

  @override
  Stream<String> notifications(CharKey k) => _ctrl(k).stream;

  void _guard() {
    if (_current != LinkState.connected) throw const DeviceException('device_disconnected');
  }
}
