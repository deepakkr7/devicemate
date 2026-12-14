import 'dart:async';
import 'dart:convert';

import '../data/local_store.dart';
import 'ble_transport.dart';
import 'command_queue.dart';
import 'device_api.dart';
import 'device_exception.dart';
import 'gatt_uuids.dart';
import 'protocol.dart';

class BleRepository implements DeviceApi {
  BleRepository(
    this._t,
    this._q,
    this._store, {
    required int Function() epochNow,
    required String Function() newId,
  })  : _epochNow = epochNow,
        _newId = newId {
    _t.notifications(CharKey.reading).listen(_onReading);
    _t.notifications(CharKey.events).listen(_onEvent);
    _t.linkState.listen((s) {
      if (s == LinkState.disconnected) _last = null;
    });
  }

  final BleTransport _t;
  final CommandQueue _q;
  final LocalStore _store;
  final int Function() _epochNow;
  final String Function() _newId;
  final _readings = StreamController<Reading>.broadcast();
  final _events = StreamController<DeviceEvent>.broadcast();
  Reading? _last;
  int _boot = 0;

  @override
  Stream<LinkState> get linkState => _t.linkState;

  @override
  bool get isConnected => _t.current == LinkState.connected;

  @override
  Stream<Reading> get readings => _readings.stream;

  @override
  Reading? get lastReading => _last;

  @override
  Stream<DeviceEvent> get liveEvents => _events.stream;

  @override
  Future<ConnectSummary> connect(String deviceId) async {
    await _t.connect(deviceId);
    await _t.write(CharKey.timeSync, jsonEncode({'epoch': _epochNow()}));
    final st = await status();
    _boot = st.boot;
    var fresh = 0;
    for (var guard = 0; guard < 20; guard++) {
      // 50-event ring / 4 per page = 13 pages at most; the guard stops a
      // misbehaving device from looping forever.
      final page = EventsPage.fromJson(_decode(await _t.read(CharKey.events)), boot: _boot);
      fresh += await _store.upsertEvents(page.events);
      if (!page.more) break;
    }
    return ConnectSummary(status: st, awayEvents: fresh);
  }

  @override
  Future<void> disconnect() => _t.disconnect();

  @override
  Future<Reading> readSensor() async {
    final r = Reading.fromJson(_decode(await _t.read(CharKey.reading)));
    if (!r.ok) throw DeviceException(r.err ?? 'sensor_read_failed');
    _last = r;
    return r;
  }

  @override
  Future<DeviceStatus> status() async => DeviceStatus.fromJson(_decode(await _t.read(CharKey.status)));

  @override
  Future<void> setOutput({required bool on, int? durationS}) => _send(CharKey.command, {
        'id': _newId(),
        'op': 'output',
        'target': 'fan',
        'state': on ? 'on' : 'off',
        if (on && durationS != null) 'duration_s': durationS,
      });

  @override
  Future<List<Rule>> listRules() async {
    final list = jsonDecode(await _t.read(CharKey.rules)) as List;
    final rules = [for (final r in list) Rule.fromJson(r as Map<String, dynamic>)];
    await _store.cacheRules(rules);
    return rules;
  }

  @override
  Future<int> addRule(Metric m, RuleOp op, double value) async {
    final ack = await _send(CharKey.rules, {
      'id': _newId(),
      'action': 'add',
      'rule': {'metric': m.wire, 'op': op.wire, 'value': value, 'enabled': true},
    });
    return ack.ruleId ?? (throw const DeviceException('device_error'));
  }

  @override
  Future<void> replaceRule(Rule r) =>
      _send(CharKey.rules, {'id': _newId(), 'action': 'replace', 'rule': r.toJson()});

  @override
  Future<void> deleteRule(int id) => _send(CharKey.rules, {'id': _newId(), 'action': 'delete', 'rule_id': id});

  Future<CommandAck> _send(CharKey k, Map<String, Object?> payload) async {
    final ack = await _q.send(k, payload);
    if (!ack.ok) throw DeviceException(ack.err ?? 'device_error');
    return ack;
  }

  void _onReading(String json) {
    try {
      final r = Reading.fromJson(_decode(json));
      _last = r;
      _readings.add(r);
    } on Object {
      // malformed notification: drop it rather than show a wrong value
    }
  }

  Future<void> _onEvent(String json) async {
    try {
      final e = DeviceEvent.fromJson(_decode(json), boot: _boot);
      await _store.upsertEvents([e]);
      _events.add(e);
    } on Object {
      // malformed notification: ignore
    }
  }

  static Map<String, dynamic> _decode(String s) => jsonDecode(s) as Map<String, dynamic>;
}
