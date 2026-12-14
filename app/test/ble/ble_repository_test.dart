import 'dart:convert';
import 'dart:io';

import 'package:devicemate/ble/ble_repository.dart';
import 'package:devicemate/ble/ble_transport.dart';
import 'package:devicemate/ble/command_queue.dart';
import 'package:devicemate/ble/device_exception.dart';
import 'package:devicemate/ble/gatt_uuids.dart';
import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_transport.dart';

const status = '{"fw":"1.0.0","uptime_s":5,"time_synced":true,"rules":1,"unread_events":5,"boot":42}';

String event(int seq, {bool ended = true}) =>
    '{"seq":$seq,"rule_id":1,"metric":"t","value_peak":31.2,"ts_start":1765700000,"ts_end":${ended ? 1765700060 : -1},"ended":$ended}';

String page(List<int> seqs, {required bool more}) => '{"events":[${seqs.map(event).join(',')}],"more":$more}';

Matcher reason(String r) => throwsA(isA<DeviceException>().having((e) => e.reason, 'reason', r));

void main() {
  late Directory dir;
  late LocalStore store;
  late FakeTransport t;
  late BleRepository repo;
  var ids = 0;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_repo');
    store = await LocalStore.open(dir.path);
    t = FakeTransport();
    ids = 0;
    repo = BleRepository(t, CommandQueue(t), store, epochNow: () => 1765700000, newId: () => 'id-${++ids}');
    t.reads[CharKey.status] = [status];
    t.reads[CharKey.events] = [page([1, 2, 3, 4], more: true), page([5], more: false), page([], more: false)];
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  test('connect syncs time then drains events', () async {
    final summary = await repo.connect('AA:BB');
    expect(t.ops, ['connect', 'write timeSync', 'read status', 'read events', 'read events']);
    expect(jsonDecode(t.writes.first.$2), {'epoch': 1765700000});
    expect(summary.awayEvents, 5);
    expect(summary.status.boot, 42);
    expect(store.events().first.key, '42:5');
  });

  test('reconnect counts only new events', () async {
    await repo.connect('AA:BB');
    t.reads[CharKey.events] = [page([5], more: false)];
    final again = await repo.connect('AA:BB');
    expect(again.awayEvents, 0);
  });

  test('setOutput sends spec payload', () async {
    await repo.connect('AA:BB');
    t.autoAck();
    await repo.setOutput(on: true, durationS: 10);
    expect(jsonDecode(t.writes.last.$2),
        {'id': 'id-1', 'op': 'output', 'target': 'fan', 'state': 'on', 'duration_s': 10});
    await repo.setOutput(on: false);
    expect(jsonDecode(t.writes.last.$2), {'id': 'id-2', 'op': 'output', 'target': 'fan', 'state': 'off'});
  });

  test('addRule returns rule_id from ack', () async {
    await repo.connect('AA:BB');
    t.autoAck(ruleId: 3);
    expect(await repo.addRule(Metric.t, RuleOp.gt, 30), 3);
    expect(jsonDecode(t.writes.last.$2), {
      'id': 'id-1',
      'action': 'add',
      'rule': {'metric': 't', 'op': '>', 'value': 30.0, 'enabled': true},
    });
  });

  test('replace and delete send their actions', () async {
    await repo.connect('AA:BB');
    t.autoAck();
    await repo.replaceRule(const Rule(id: 2, metric: Metric.h, op: RuleOp.lt, value: 40, enabled: false));
    expect(jsonDecode(t.writes.last.$2)['action'], 'replace');
    expect(jsonDecode(t.writes.last.$2)['rule']['id'], 2);
    await repo.deleteRule(2);
    expect(jsonDecode(t.writes.last.$2), {'id': 'id-2', 'action': 'delete', 'rule_id': 2});
  });

  test('device error code surfaces', () async {
    await repo.connect('AA:BB');
    t.onWrite = (k, p) => Future.microtask(() => t.ack(p['id'] as String, ok: false, err: 'max_rules'));
    await expectLater(repo.addRule(Metric.t, RuleOp.gt, 30), reason('max_rules'));
  });

  test('write after drop throws device_disconnected', () async {
    await repo.connect('AA:BB');
    t.setLink(LinkState.disconnected);
    expect(repo.isConnected, isFalse);
    await expectLater(repo.setOutput(on: true), reason('device_disconnected'));
    await expectLater(repo.readSensor(), reason('device_disconnected'));
  });

  test('readSensor failure', () async {
    await repo.connect('AA:BB');
    t.reads[CharKey.reading] = ['{"t":null,"h":null,"ts":-1,"fan":false,"err":"sensor_read_failed"}'];
    await expectLater(repo.readSensor(), reason('sensor_read_failed'));
  });

  test('readSensor returns device values', () async {
    await repo.connect('AA:BB');
    t.reads[CharKey.reading] = ['{"t":24.6,"h":61.2,"ts":1765700000,"fan":true}'];
    final r = await repo.readSensor();
    expect(r.t, 24.6);
    expect(r.fanOn, isTrue);
  });

  test('live readings stream and lastReading clears on disconnect', () async {
    await repo.connect('AA:BB');
    final got = repo.readings.first;
    t.push(CharKey.reading, '{"t":25.0,"h":50,"ts":1765700000,"fan":false}');
    expect((await got).t, 25.0);
    expect(repo.lastReading!.t, 25.0);
    t.setLink(LinkState.disconnected);
    await Future<void>.delayed(Duration.zero);
    expect(repo.lastReading, isNull);
  });

  test('live events are stored and emitted with boot', () async {
    await repo.connect('AA:BB');
    final got = repo.liveEvents.first;
    t.push(CharKey.events, event(9, ended: false));
    final e = await got;
    expect(e.key, '42:9');
    expect(store.events().any((x) => x.key == '42:9'), isTrue);
  });

  test('listRules caches the list', () async {
    await repo.connect('AA:BB');
    t.reads[CharKey.rules] = ['[{"id":1,"metric":"t","op":">","value":30,"enabled":true}]'];
    expect((await repo.listRules()).single.id, 1);
    expect(store.cachedRules()!.single.id, 1);
  });
}
