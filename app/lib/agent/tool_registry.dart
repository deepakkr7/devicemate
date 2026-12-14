import '../ble/device_api.dart';
import '../ble/device_exception.dart';
import '../ble/protocol.dart';
import '../data/local_store.dart';
import 'tool_spec.dart';

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

String _iso(int epochS) => epochS < 0
    ? 'unknown'
    : DateTime.fromMillisecondsSinceEpoch(epochS * 1000, isUtc: true).toLocal().toIso8601String();

/// The seven v1 tools (spec §11), bound to a device and the local store.
class ToolRegistry {
  ToolRegistry(this._api, this._store) {
    all = [
      _getDeviceStatus(),
      _readSensor(),
      _setOutput(),
      _listRules(),
      _createRule(),
      _deleteRule(),
      _getEvents(),
    ];
  }

  final DeviceApi _api;
  final LocalStore _store;
  late final List<ToolSpec> all;

  ToolSpec? byName(String n) => all.where((t) => t.name == n).firstOrNull;

  void _needConnection() {
    if (!_api.isConnected) throw const DeviceException('device_disconnected');
  }

  ToolSpec _getDeviceStatus() => ToolSpec(
        name: 'get_device_status',
        description: 'Connection and health of the DeviceMate device: firmware, clock sync, '
            'number of rules, unread alert events, and whether the fan is on.',
        params: const {},
        changesDevice: false,
        run: (_) async {
          _needConnection();
          final s = await _api.status();
          final fan = _api.lastReading?.fanOn;
          return {
            'ok': true,
            'connected': true,
            'fw': s.fw,
            'time_synced': s.timeSynced,
            'rules': s.rules,
            'unread_events': s.unreadEvents,
            'fan': fan == null ? 'unknown' : (fan ? 'on' : 'off'),
          };
        },
      );

  ToolSpec _readSensor() => ToolSpec(
        name: 'read_sensor',
        description: 'Read the current temperature (°C) and/or humidity (%) from the device sensor.',
        params: const {
          'metric': ParamSpec('string', 't = temperature, h = humidity; omit for both',
              enumValues: ['t', 'h'], required: false),
        },
        changesDevice: false,
        run: (a) async {
          final r = await _api.readSensor();
          final m = a['metric'];
          return {
            'ok': true,
            if (m != 'h') ...{'t': r.t, 'unit_t': '°C'},
            if (m != 't') ...{'h': r.h, 'unit_h': '%'},
            'ts': r.ts < 0 ? null : _iso(r.ts),
          };
        },
      );

  ToolSpec _setOutput() => ToolSpec(
        name: 'set_output',
        description: 'Turn the fan on or off. With duration_s the device turns it off again by itself '
            'after that many seconds, even if the phone disconnects.',
        params: const {
          'target': ParamSpec('string', 'the output; only "fan" exists', enumValues: ['fan']),
          'state': ParamSpec('string', 'on or off', enumValues: ['on', 'off']),
          'duration_s': ParamSpec('integer', 'seconds before auto-off, 1-3600; only with state on', required: false),
        },
        changesDevice: true,
        validate: (a) {
          final d = a['duration_s'];
          if (d == null) return null;
          final s = asInt(d);
          if (s == null || s < 1 || s > 3600) return 'duration_s must be a whole number from 1 to 3600';
          if (a['state'] != 'on') return 'duration_s only applies when turning the fan on';
          return null;
        },
        confirmText: (a) {
          final on = a['state'] == 'on';
          final d = asInt(a['duration_s']);
          if (!on) return 'Turn OFF fan?';
          if (d == null) return 'Turn ON fan?';
          return 'Turn ON fan for $d second${d == 1 ? '' : 's'}?';
        },
        run: (a) async {
          final on = a['state'] == 'on';
          final d = asInt(a['duration_s']);
          await _api.setOutput(on: on, durationS: d);
          return {
            'ok': true,
            'fan': on ? 'on' : 'off',
            if (d != null) 'auto_off_after_s': d,
            if (d != null) 'note': 'the device turns the fan off by itself',
          };
        },
      );

  ToolSpec _listRules() => ToolSpec(
        name: 'list_rules',
        description: 'List the alert rules stored and enforced on the device.',
        params: const {},
        changesDevice: false,
        run: (_) async {
          final rules = await _api.listRules();
          return {
            'ok': true,
            'enforced_on': 'device',
            'rules': [
              for (final r in rules) {'id': r.id, 'rule': r.describe(), 'enabled': r.enabled},
            ],
          };
        },
      );

  ToolSpec _createRule() => ToolSpec(
        name: 'create_rule',
        description: 'Create an alert rule on the device (max 5). The device checks every reading itself, '
            'beeps and logs an event when it fires, even if the app is closed.',
        params: const {
          'metric': ParamSpec('string', 't = temperature (°C), h = humidity (%)', enumValues: ['t', 'h']),
          'op': ParamSpec('string', '> above or < below', enumValues: ['>', '<']),
          'value': ParamSpec('number', 'threshold: -40..80 for t, 0..100 for h'),
        },
        changesDevice: true,
        validate: (a) {
          final v = asDouble(a['value']);
          if (v == null) return 'value must be a number';
          if (a['metric'] == 't' && (v < -40 || v > 80)) return 'temperature threshold must be between -40 and 80 °C';
          if (a['metric'] == 'h' && (v < 0 || v > 100)) return 'humidity threshold must be between 0 and 100 %';
          return null;
        },
        confirmText: (a) => 'Create rule: alert when ${_describe(a)}?',
        run: (a) async {
          final id = await _api.addRule(
            Metric.fromWire(a['metric']! as String),
            RuleOp.fromWire(a['op']! as String),
            asDouble(a['value'])!,
          );
          return {
            'ok': true,
            'rule_id': id,
            'rule': _describe(a),
            'enforced_on': 'device',
            'phone_notifications': 'only while the app is connected to the device',
          };
        },
      );

  ToolSpec _deleteRule() => ToolSpec(
        name: 'delete_rule',
        description: 'Delete an alert rule from the device by its id (see list_rules).',
        params: const {'rule_id': ParamSpec('integer', 'the rule id')},
        changesDevice: true,
        validate: (a) {
          final id = asInt(a['rule_id']);
          return id == null || id < 1 || id > 255 ? 'rule_id must be a rule id from list_rules' : null;
        },
        confirmText: (a) {
          final id = asInt(a['rule_id']);
          final known = _store.cachedRules()?.where((r) => r.id == id).firstOrNull;
          return known == null ? 'Delete rule #$id?' : 'Delete rule #$id (${known.describe()})?';
        },
        run: (a) async {
          await _api.deleteRule(asInt(a['rule_id'])!);
          return {'ok': true, 'deleted_rule_id': asInt(a['rule_id'])};
        },
      );

  ToolSpec _getEvents() => ToolSpec(
        name: 'get_events',
        description: 'Alert events recorded by the device, newest first. Works offline from the phone\'s copy.',
        params: const {
          'since': ParamSpec('string', 'ISO-8601 time; only events starting at or after it', required: false),
          'limit': ParamSpec('integer', '1-50, default 10', required: false),
        },
        changesDevice: false,
        validate: (a) {
          final s = a['since'];
          if (s != null && (s is! String || DateTime.tryParse(s) == null)) return 'since must be an ISO-8601 time';
          final l = a['limit'];
          if (l != null) {
            final n = asInt(l);
            if (n == null || n < 1 || n > 50) return 'limit must be 1-50';
          }
          return null;
        },
        run: (a) async {
          final since = a['since'] is String ? DateTime.tryParse(a['since']! as String) : null;
          final evs = _store.events(since: since, limit: asInt(a['limit']) ?? 10);
          return {
            'ok': true,
            'events': [
              for (final e in evs)
                {
                  'rule_id': e.ruleId,
                  'metric': e.metric.label,
                  'peak': e.peak,
                  'unit': e.metric.unit,
                  'start': _iso(e.tsStart),
                  'end': !e.ended ? 'ongoing' : _iso(e.tsEnd),
                },
            ],
          };
        },
      );

  static String _describe(Args a) {
    final m = Metric.fromWire(a['metric']! as String);
    return '${m.label} ${a['op']} ${_num(asDouble(a['value'])!)} ${m.unit}';
  }
}
