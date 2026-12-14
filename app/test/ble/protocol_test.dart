import 'dart:convert';

import 'package:devicemate/ble/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> j(String s) => jsonDecode(s) as Map<String, dynamic>;

void main() {
  test('reading parses values and fan', () {
    final r = Reading.fromJson(j('{"t":24.6,"h":61.2,"ts":1765700000,"fan":false}'));
    expect(r.t, 24.6);
    expect(r.h, 61.2);
    expect(r.ts, 1765700000);
    expect(r.fanOn, isFalse);
    expect(r.err, isNull);
    expect(r.ok, isTrue);
  });

  test('failed reading has null values and error', () {
    final r = Reading.fromJson(j('{"t":null,"h":null,"ts":-1,"fan":true,"err":"sensor_read_failed"}'));
    expect(r.t, isNull);
    expect(r.err, 'sensor_read_failed');
    expect(r.ok, isFalse);
    expect(r.fanOn, isTrue);
  });

  test('reading with integer temperature parses as double', () {
    expect(Reading.fromJson(j('{"t":30,"h":50,"ts":-1,"fan":false}')).t, 30.0);
  });

  test('ack parses ok, error and rule id', () {
    final ok = CommandAck.fromJson(j('{"id":"a","ok":true,"err":null}'));
    expect(ok.ok, isTrue);
    expect(ok.err, isNull);
    final bad = CommandAck.fromJson(j('{"id":"a","ok":false,"err":"max_rules"}'));
    expect(bad.ok, isFalse);
    expect(bad.err, 'max_rules');
    expect(CommandAck.fromJson(j('{"id":"a","ok":true,"err":null,"rule_id":3}')).ruleId, 3);
  });

  test('rule round-trips', () {
    final r = Rule.fromJson(j('{"id":1,"metric":"t","op":">","value":30,"enabled":true}'));
    expect(r.id, 1);
    expect(r.metric, Metric.t);
    expect(r.op, RuleOp.gt);
    expect(r.value, 30.0);
    expect(r.enabled, isTrue);
    expect(r.toJson(), {'id': 1, 'metric': 't', 'op': '>', 'value': 30.0, 'enabled': true});
    expect(r.copyWith(enabled: false).enabled, isFalse);
    expect(Rule.fromJson(j('{"id":2,"metric":"h","op":"<","value":40.5,"enabled":false}')).op, RuleOp.lt);
  });

  test('events page parses with boot attached', () {
    final p = EventsPage.fromJson(
      j('{"events":[{"seq":4,"rule_id":1,"metric":"t","value_peak":31.2,"ts_start":1765700000,"ts_end":1765700060,"ended":true}],"more":false}'),
      boot: 77,
    );
    expect(p.more, isFalse);
    final e = p.events.single;
    expect(e.boot, 77);
    expect(e.seq, 4);
    expect(e.ruleId, 1);
    expect(e.metric, Metric.t);
    expect(e.peak, 31.2);
    expect(e.tsStart, 1765700000);
    expect(e.tsEnd, 1765700060);
    expect(e.ended, isTrue);
    expect(e.key, '77:4');
  });

  test('event json round-trips for storage', () {
    final e = DeviceEvent.fromJson(
      j('{"seq":4,"rule_id":1,"metric":"h","value_peak":31.2,"ts_start":-1,"ts_end":-1,"ended":false}'),
      boot: 9,
    );
    final back = DeviceEvent.fromJson(e.toJson(), boot: 0);
    expect(back.boot, 9); // stored boot wins over the default
    expect(back.key, e.key);
    expect(back.metric, Metric.h);
    expect(back.ended, isFalse);
  });

  test('same seq different boot are distinct keys', () {
    const ev = '{"seq":1,"rule_id":1,"metric":"t","value_peak":31,"ts_start":-1,"ts_end":-1,"ended":false}';
    expect(DeviceEvent.fromJson(j(ev), boot: 1).key, isNot(DeviceEvent.fromJson(j(ev), boot: 2).key));
  });

  test('status parses', () {
    final s = DeviceStatus.fromJson(
      j('{"fw":"1.0.0","uptime_s":120,"time_synced":true,"rules":2,"unread_events":1,"boot":3735928559}'),
    );
    expect(s.fw, '1.0.0');
    expect(s.uptimeS, 120);
    expect(s.timeSynced, isTrue);
    expect(s.rules, 2);
    expect(s.unreadEvents, 1);
    expect(s.boot, 3735928559);
  });
}
