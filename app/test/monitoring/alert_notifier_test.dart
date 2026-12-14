import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/monitoring/alert_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

class _Sink implements NotificationSink {
  final shown = <(String, String)>[];
  @override
  Future<void> show(int id, String title, String body) async => shown.add((title, body));
}

DeviceEvent ev(int seq, {bool ended = false, int ruleId = 2, Metric metric = Metric.t, double peak = 31.2}) => DeviceEvent(
      boot: 1,
      seq: seq,
      ruleId: ruleId,
      metric: metric,
      peak: peak,
      tsStart: 1765700000,
      tsEnd: ended ? 1765700060 : -1,
      ended: ended,
    );

void main() {
  late _Sink sink;
  late AlertNotifier n;
  const rules = [
    Rule(id: 2, metric: Metric.t, op: RuleOp.gt, value: 30, enabled: true),
    Rule(id: 3, metric: Metric.h, op: RuleOp.lt, value: 40, enabled: true),
  ];

  setUp(() {
    sink = _Sink();
    n = AlertNotifier(sink, () => rules);
  });

  test('notifies once per new event', () async {
    await n.onLiveEvent(ev(1));
    await n.onLiveEvent(ev(1));
    expect(sink.shown.length, 1);
  });

  test('no notification for ended update', () async {
    await n.onLiveEvent(ev(1, ended: true));
    expect(sink.shown, isEmpty);
  });

  test('title uses rule wording', () async {
    await n.onLiveEvent(ev(1));
    await n.onLiveEvent(ev(2, ruleId: 3, metric: Metric.h, peak: 35));
    expect(sink.shown[0], ('Alert: temperature above 30 °C', 'Peak 31.2 °C'));
    expect(sink.shown[1], ('Alert: humidity below 40 %', 'Peak 35.0 %'));
  });

  test('unknown rule still notifies honestly', () async {
    await n.onLiveEvent(ev(1, ruleId: 9));
    expect(sink.shown.single.$1, 'Alert: temperature rule #9');
  });
}
