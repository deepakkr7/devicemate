import 'dart:io';

import 'package:devicemate/agent/tool_registry.dart';
import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_device_api.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late FakeDeviceApi api;
  late ToolRegistry reg;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_tools');
    store = await LocalStore.open(dir.path);
    api = FakeDeviceApi();
    reg = ToolRegistry(api, store);
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  Future<Map<String, Object?>> run(String name, [Map<String, Object?> args = const {}]) =>
      reg.byName(name)!.run(args);
  String? validate(String name, Map<String, Object?> args) => reg.byName(name)!.validate(args);

  test('registry has exactly the seven v1 tools', () {
    expect(reg.all.map((t) => t.name).toSet(), {
      'get_device_status',
      'read_sensor',
      'set_output',
      'list_rules',
      'create_rule',
      'delete_rule',
      'get_events',
    });
  });

  test('changesDevice flags', () {
    expect(reg.all.where((t) => t.changesDevice).map((t) => t.name).toSet(),
        {'set_output', 'create_rule', 'delete_rule'});
  });

  test('read_sensor returns only device values', () async {
    final r = await run('read_sensor');
    expect(r['ok'], true);
    expect(r['t'], 24.6);
    expect(r['h'], 61.2);
    expect(r['unit_t'], '°C');
    expect(r['unit_h'], '%');
    final onlyT = await run('read_sensor', {'metric': 't'});
    expect(onlyT.containsKey('h'), isFalse);
  });

  test('read_sensor when disconnected', () async {
    api.connected = false;
    expect(await run('read_sensor'), {'ok': false, 'reason': 'device_disconnected'});
  });

  test('read_sensor when the sensor fails', () async {
    api.reading = const Reading(t: null, h: null, ts: -1, fanOn: false, err: 'sensor_read_failed');
    expect(await run('read_sensor'), {'ok': false, 'reason': 'sensor_read_failed'});
  });

  test('get_device_status includes real fan state', () async {
    api.reading = const Reading(t: 20, h: 40, ts: 1, fanOn: true);
    final r = await run('get_device_status');
    expect(r['ok'], true);
    expect(r['fan'], 'on');
    expect(r['fw'], '1.0.0');
  });

  test('set_output rejects 7200s', () {
    expect(validate('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 7200}), isNotNull);
    expect(validate('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 0}), isNotNull);
    expect(validate('set_output', {'target': 'fan', 'state': 'off', 'duration_s': 5}), isNotNull);
    expect(validate('set_output', {'target': 'lamp', 'state': 'on'}), isNotNull);
    expect(validate('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 10}), isNull);
    expect(validate('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 10.0}), isNull); // JSON numbers
    expect(validate('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 2.5}), isNotNull);
  });

  test('create_rule rejects 200C', () {
    expect(validate('create_rule', {'metric': 't', 'op': '>', 'value': 200}), isNotNull);
    expect(validate('create_rule', {'metric': 'h', 'op': '<', 'value': 101}), isNotNull);
    expect(validate('create_rule', {'metric': 't', 'op': '=', 'value': 20}), isNotNull);
    expect(validate('create_rule', {'metric': 't', 'op': '>', 'value': 30}), isNull);
  });

  test('confirm texts match spec copy', () async {
    await store.cacheRules(api.rules);
    String c(String n, Map<String, Object?> a) => reg.byName(n)!.confirmText(a);
    expect(c('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 10}), 'Turn ON fan for 10 seconds?');
    expect(c('set_output', {'target': 'fan', 'state': 'on'}), 'Turn ON fan?');
    expect(c('set_output', {'target': 'fan', 'state': 'off'}), 'Turn OFF fan?');
    expect(c('create_rule', {'metric': 't', 'op': '>', 'value': 30}), 'Create rule: alert when temperature > 30 °C?');
    expect(c('create_rule', {'metric': 'h', 'op': '<', 'value': 40.5}), 'Create rule: alert when humidity < 40.5 %?');
    expect(c('delete_rule', {'rule_id': 2}), 'Delete rule #2 (temperature > 30 °C)?');
    expect(c('delete_rule', {'rule_id': 9}), 'Delete rule #9?');
  });

  test('set_output runs the device command', () async {
    final r = await run('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 10});
    expect(r['ok'], true);
    expect(api.calls.last, 'setOutput(on:true,durationS:10)');
  });

  test('create_rule result says enforced on device', () async {
    final r = await run('create_rule', {'metric': 't', 'op': '>', 'value': 30});
    expect(r['ok'], true);
    expect(r['rule_id'], 3);
    expect(r['enforced_on'], 'device');
    expect(r['phone_notifications'], contains('connected'));
  });

  test('delete_rule maps device error', () async {
    expect(await run('delete_rule', {'rule_id': 9}), {'ok': false, 'reason': 'not_found'});
  });

  test('list_rules describes each rule', () async {
    final r = await run('list_rules');
    expect(r['rules'], [
      {'id': 2, 'rule': 'temperature > 30 °C', 'enabled': true},
    ]);
  });

  test('get_events marks unknown time', () async {
    await store.upsertEvents([
      const DeviceEvent(boot: 1, seq: 1, ruleId: 2, metric: Metric.t, peak: 31.2, tsStart: -1, tsEnd: -1, ended: true),
    ]);
    api.connected = false; // history works offline
    final r = await run('get_events');
    final e = (r['events'] as List).single as Map;
    expect(e['start'], 'unknown');
    expect(e['peak'], 31.2);
    expect(e['unit'], '°C');
  });
}
