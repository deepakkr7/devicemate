// Models for the DeviceMate GATT JSON wire format
// (see docs/design.md and docs/decisions.md).

enum Metric {
  t('t', 'temperature', '°C'),
  h('h', 'humidity', '%');

  const Metric(this.wire, this.label, this.unit);
  final String wire;
  final String label;
  final String unit;

  static Metric fromWire(String s) => values.firstWhere((m) => m.wire == s);
}

enum RuleOp {
  gt('>', 'above'),
  lt('<', 'below');

  const RuleOp(this.wire, this.word);
  final String wire;
  final String word;

  static RuleOp fromWire(String s) => values.firstWhere((o) => o.wire == s);
}

double? _d(Object? v) => v == null ? null : (v as num).toDouble();

class Reading {
  const Reading({required this.t, required this.h, required this.ts, required this.fanOn, this.err});

  factory Reading.fromJson(Map<String, dynamic> j) => Reading(
        t: _d(j['t']),
        h: _d(j['h']),
        ts: (j['ts'] as num?)?.toInt() ?? -1,
        fanOn: j['fan'] == true,
        err: j['err'] as String?,
      );

  final double? t;
  final double? h;
  final int ts; // epoch seconds, -1 = device clock not synced
  final bool fanOn;
  final String? err;

  bool get ok => err == null && t != null && h != null;
}

class CommandAck {
  const CommandAck({required this.id, required this.ok, this.err, this.ruleId});

  factory CommandAck.fromJson(Map<String, dynamic> j) => CommandAck(
        id: j['id'] as String,
        ok: j['ok'] == true,
        err: j['err'] as String?,
        ruleId: (j['rule_id'] as num?)?.toInt(),
      );

  final String id;
  final bool ok;
  final String? err;
  final int? ruleId;
}

class Rule {
  const Rule({required this.id, required this.metric, required this.op, required this.value, required this.enabled});

  factory Rule.fromJson(Map<String, dynamic> j) => Rule(
        id: (j['id'] as num).toInt(),
        metric: Metric.fromWire(j['metric'] as String),
        op: RuleOp.fromWire(j['op'] as String),
        value: (j['value'] as num).toDouble(),
        enabled: j['enabled'] != false,
      );

  final int id;
  final Metric metric;
  final RuleOp op;
  final double value;
  final bool enabled;

  Map<String, dynamic> toJson() =>
      {'id': id, 'metric': metric.wire, 'op': op.wire, 'value': value, 'enabled': enabled};

  Rule copyWith({bool? enabled}) =>
      Rule(id: id, metric: metric, op: op, value: value, enabled: enabled ?? this.enabled);

  /// e.g. "temperature > 30 °C"
  String describe() => '${metric.label} ${op.wire} ${_fmt(value)} ${metric.unit}';
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

class DeviceEvent {
  const DeviceEvent({
    required this.boot,
    required this.seq,
    required this.ruleId,
    required this.metric,
    required this.peak,
    required this.tsStart,
    required this.tsEnd,
    required this.ended,
  });

  /// [boot] comes from the device status read on connect; a stored event
  /// (which carries its own "boot") keeps that value.
  factory DeviceEvent.fromJson(Map<String, dynamic> j, {required int boot}) => DeviceEvent(
        boot: (j['boot'] as num?)?.toInt() ?? boot,
        seq: (j['seq'] as num).toInt(),
        ruleId: (j['rule_id'] as num).toInt(),
        metric: Metric.fromWire(j['metric'] as String),
        peak: (j['value_peak'] as num).toDouble(),
        tsStart: (j['ts_start'] as num).toInt(),
        tsEnd: (j['ts_end'] as num).toInt(),
        ended: j['ended'] == true,
      );

  final int boot;
  final int seq;
  final int ruleId;
  final Metric metric;
  final double peak;
  final int tsStart; // epoch s, -1 = time unknown
  final int tsEnd; // epoch s, -1 = unknown or ongoing
  final bool ended;

  String get key => '$boot:$seq';

  Map<String, dynamic> toJson() => {
        'boot': boot,
        'seq': seq,
        'rule_id': ruleId,
        'metric': metric.wire,
        'value_peak': peak,
        'ts_start': tsStart,
        'ts_end': tsEnd,
        'ended': ended,
      };
}

class DeviceStatus {
  const DeviceStatus({
    required this.fw,
    required this.uptimeS,
    required this.timeSynced,
    required this.rules,
    required this.unreadEvents,
    required this.boot,
  });

  factory DeviceStatus.fromJson(Map<String, dynamic> j) => DeviceStatus(
        fw: j['fw'] as String,
        uptimeS: (j['uptime_s'] as num).toInt(),
        timeSynced: j['time_synced'] == true,
        rules: (j['rules'] as num).toInt(),
        unreadEvents: (j['unread_events'] as num).toInt(),
        boot: (j['boot'] as num).toInt(),
      );

  final String fw;
  final int uptimeS;
  final bool timeSynced;
  final int rules;
  final int unreadEvents;
  final int boot;
}

class EventsPage {
  const EventsPage({required this.events, required this.more});

  factory EventsPage.fromJson(Map<String, dynamic> j, {required int boot}) => EventsPage(
        events: [
          for (final e in j['events'] as List) DeviceEvent.fromJson(e as Map<String, dynamic>, boot: boot),
        ],
        more: j['more'] == true,
      );

  final List<DeviceEvent> events;
  final bool more;
}
