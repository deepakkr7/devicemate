import '../ble/protocol.dart';

abstract interface class NotificationSink {
  Future<void> show(int id, String title, String body);
}

/// Turns live device events into phone notifications: one per new alert,
/// none for the "ended" update and none for events drained after a
/// reconnect (those go in the "while you were away" banner instead).
class AlertNotifier {
  AlertNotifier(this._sink, this._rules);

  final NotificationSink _sink;
  final List<Rule>? Function() _rules;
  final _seen = <String>{};

  Future<void> onLiveEvent(DeviceEvent e) async {
    if (e.ended || !_seen.add(e.key)) return;
    final rule = _rules()?.where((r) => r.id == e.ruleId).firstOrNull;
    final title = rule == null
        ? 'Alert: ${e.metric.label} rule #${e.ruleId}'
        : 'Alert: ${rule.metric.label} ${rule.op.word} ${_num(rule.value)} ${rule.metric.unit}';
    await _sink.show(e.key.hashCode & 0x7fffffff, title, 'Peak ${e.peak.toStringAsFixed(1)} ${e.metric.unit}');
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
}
