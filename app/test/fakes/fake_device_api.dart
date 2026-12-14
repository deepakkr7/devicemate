import 'dart:async';

import 'package:devicemate/ble/ble_transport.dart';
import 'package:devicemate/ble/device_api.dart';
import 'package:devicemate/ble/device_exception.dart';
import 'package:devicemate/ble/protocol.dart';

/// Scriptable DeviceApi that records calls.
class FakeDeviceApi implements DeviceApi {
  bool connected = true;
  Reading reading = const Reading(t: 24.6, h: 61.2, ts: 1765700000, fanOn: false);
  List<Rule> rules = [const Rule(id: 2, metric: Metric.t, op: RuleOp.gt, value: 30, enabled: true)];
  DeviceStatus deviceStatus =
      const DeviceStatus(fw: '1.0.0', uptimeS: 10, timeSynced: true, rules: 1, unreadEvents: 0, boot: 1);
  ConnectSummary summary = const ConnectSummary(
    status: DeviceStatus(fw: '1.0.0', uptimeS: 10, timeSynced: true, rules: 1, unreadEvents: 1, boot: 1),
    awayEvents: 1,
  );
  String? failWith; // next device call throws DeviceException(failWith)
  final calls = <String>[];
  int nextRuleId = 3;

  final link = StreamController<LinkState>.broadcast();
  final readingsCtl = StreamController<Reading>.broadcast();
  final eventsCtl = StreamController<DeviceEvent>.broadcast();

  void _check() {
    if (!connected) throw const DeviceException('device_disconnected');
    final f = failWith;
    if (f != null) {
      failWith = null;
      throw DeviceException(f);
    }
  }

  void setConnected(bool v) {
    connected = v;
    link.add(v ? LinkState.connected : LinkState.disconnected);
  }

  @override
  Stream<LinkState> get linkState => link.stream;

  @override
  bool get isConnected => connected;

  @override
  Stream<Reading> get readings => readingsCtl.stream;

  @override
  Reading? get lastReading => connected ? reading : null;

  @override
  Stream<DeviceEvent> get liveEvents => eventsCtl.stream;

  @override
  Future<ConnectSummary> connect(String deviceId) async {
    calls.add('connect($deviceId)');
    setConnected(true);
    return summary;
  }

  @override
  Future<void> disconnect() async => setConnected(false);

  @override
  Future<Reading> readSensor() async {
    _check();
    calls.add('readSensor');
    if (!reading.ok) throw DeviceException(reading.err ?? 'sensor_read_failed');
    return reading;
  }

  @override
  Future<DeviceStatus> status() async {
    _check();
    return deviceStatus;
  }

  @override
  Future<void> setOutput({required bool on, int? durationS}) async {
    _check();
    calls.add('setOutput(on:$on,durationS:$durationS)');
  }

  @override
  Future<List<Rule>> listRules() async {
    _check();
    return rules;
  }

  @override
  Future<int> addRule(Metric m, RuleOp op, double value) async {
    _check();
    calls.add('addRule(${m.wire}${op.wire}$value)');
    final id = nextRuleId++;
    rules = [...rules, Rule(id: id, metric: m, op: op, value: value, enabled: true)];
    return id;
  }

  @override
  Future<void> replaceRule(Rule r) async {
    _check();
    calls.add('replaceRule(${r.id},enabled:${r.enabled})');
    rules = [for (final x in rules) x.id == r.id ? r : x];
  }

  @override
  Future<void> deleteRule(int id) async {
    _check();
    calls.add('deleteRule($id)');
    if (!rules.any((r) => r.id == id)) throw const DeviceException('not_found');
    rules = rules.where((r) => r.id != id).toList();
  }
}
