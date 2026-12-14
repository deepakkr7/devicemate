import 'dart:io';

import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/data/chat_entry.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:flutter_test/flutter_test.dart';

DeviceEvent ev(int boot, int seq, {int tsStart = 1765700000, bool ended = false, double peak = 31}) => DeviceEvent(
      boot: boot,
      seq: seq,
      ruleId: 1,
      metric: Metric.t,
      peak: peak,
      tsStart: tsStart,
      tsEnd: ended ? tsStart + 60 : -1,
      ended: ended,
    );

void main() {
  late Directory dir;
  late LocalStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_store');
    store = await LocalStore.open(dir.path);
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  test('upsert counts new keys', () async {
    expect(await store.upsertEvents([ev(1, 1), ev(1, 2)]), 2);
    expect(await store.upsertEvents([ev(1, 2), ev(1, 3)]), 1);
    expect(store.events().length, 3);
  });

  test('same seq different boot are distinct', () async {
    expect(await store.upsertEvents([ev(1, 1)]), 1);
    expect(await store.upsertEvents([ev(2, 1)]), 1);
    expect(store.events().length, 2);
  });

  test('upsert updates ended event in place', () async {
    await store.upsertEvents([ev(1, 1)]);
    expect(await store.upsertEvents([ev(1, 1, ended: true, peak: 33)]), 0);
    final e = store.events().single;
    expect(e.ended, isTrue);
    expect(e.peak, 33);
  });

  test('events are newest first with unknown time last, and filter by since and limit', () async {
    await store.upsertEvents([ev(1, 1, tsStart: 100), ev(1, 2, tsStart: 300), ev(1, 3, tsStart: -1), ev(1, 4, tsStart: 200)]);
    expect(store.events().map((e) => e.seq), [2, 4, 1, 3]);
    expect(store.events(since: DateTime.fromMillisecondsSinceEpoch(150 * 1000)).map((e) => e.seq), [2, 4]);
    expect(store.events(limit: 2).map((e) => e.seq), [2, 4]);
  });

  test('chat keeps last 200 and survives reopen', () async {
    for (var i = 0; i < 205; i++) {
      await store.appendChat(ChatEntry(role: 'user', text: 'm$i', at: DateTime(2026)));
    }
    expect(store.chat().length, 200);
    expect(store.chat().first.text, 'm5');
    await store.close();
    store = await LocalStore.open(dir.path);
    expect(store.chat().last.text, 'm204');
  });

  test('flags persist after reopen', () async {
    expect(store.flag('battery_prompt_shown'), isFalse);
    await store.setFlag('battery_prompt_shown', true);
    await store.close();
    store = await LocalStore.open(dir.path);
    expect(store.flag('battery_prompt_shown'), isTrue);
  });

  test('rules cache round-trips', () async {
    expect(store.cachedRules(), isNull);
    await store.cacheRules([const Rule(id: 1, metric: Metric.t, op: RuleOp.gt, value: 30, enabled: true)]);
    expect(store.cachedRules()!.single.describe(), 'temperature > 30 °C');
  });
}
