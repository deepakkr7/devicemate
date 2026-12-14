import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_transport.dart';
import 'device_exception.dart';
import 'gatt_uuids.dart';

/// [BleTransport] on flutter_blue_plus. Thin by design: all protocol logic
/// lives above it and is tested against a fake.
///
/// flutter_blue_plus is used under its non-profit (personal use) license;
/// commercial use needs a commercial license from its authors.
class FbpTransport implements BleTransport {
  final _link = StreamController<LinkState>.broadcast();
  final _notify = <CharKey, StreamController<String>>{};
  final _subs = <StreamSubscription<Object?>>[];
  final _chars = <CharKey, BluetoothCharacteristic>{};
  BluetoothDevice? _device;
  StreamSubscription<BluetoothConnectionState>? _stateSub;
  LinkState _current = LinkState.disconnected;

  static const _notifying = [CharKey.reading, CharKey.commandAck, CharKey.events];

  @override
  Stream<LinkState> get linkState => _link.stream;

  @override
  LinkState get current => _current;

  void _set(LinkState s) {
    if (_current == s) return;
    _current = s;
    _link.add(s);
  }

  @override
  Stream<List<ScanHit>> scan({Duration timeout = const Duration(seconds: 8)}) {
    late StreamController<List<ScanHit>> out;
    StreamSubscription<List<ScanResult>>? sub;
    out = StreamController<List<ScanHit>>(
      onListen: () async {
        sub = FlutterBluePlus.scanResults.listen((rs) => out.add([
              for (final r in rs)
                ScanHit(
                  id: r.device.remoteId.str,
                  name: r.advertisementData.advName.isNotEmpty ? r.advertisementData.advName : r.device.platformName,
                  rssi: r.rssi,
                ),
            ]));
        try {
          await FlutterBluePlus.startScan(withServices: [Guid(kServiceUuid)], timeout: timeout);
        } on Object catch (e) {
          out.addError(e);
        }
      },
      onCancel: () async {
        await sub?.cancel();
        await FlutterBluePlus.stopScan();
      },
    );
    return out.stream;
  }

  @override
  Future<void> connect(String deviceId) async {
    await disconnect();
    final dev = BluetoothDevice.fromId(deviceId);
    _device = dev;
    _set(LinkState.connecting);
    try {
      // connect() requests the MTU itself.
      await dev.connect(license: License.nonprofit, mtu: 247, timeout: const Duration(seconds: 15));
      // Characteristics are encrypted ("just works" bonding); bond up front so
      // the first read does not race the pairing prompt.
      try {
        await dev.createBond();
      } on Object {
        // Already bonded, or the platform bonds on first encrypted access.
      }
      final services = await dev.discoverServices();
      final svc = services.where((s) => s.uuid == Guid(kServiceUuid)).firstOrNull;
      if (svc == null) throw const DeviceException('not_a_devicemate');
      for (final entry in kCharUuids.entries) {
        final c = svc.characteristics.where((c) => c.uuid == Guid(entry.value)).firstOrNull;
        if (c == null) throw const DeviceException('not_a_devicemate');
        _chars[entry.key] = c;
      }
      for (final k in _notifying) {
        final c = _chars[k]!;
        _subs.add(c.onValueReceived.listen((bytes) => _ctrl(k).add(utf8.decode(bytes, allowMalformed: true))));
        await c.setNotifyValue(true);
      }
      _stateSub = dev.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected) _teardown();
      });
      _set(LinkState.connected);
    } on Object {
      await disconnect();
      rethrow;
    }
  }

  @override
  Future<void> disconnect() async {
    final dev = _device;
    _teardown();
    if (dev != null) {
      try {
        await dev.disconnect();
      } on Object {
        // already gone
      }
    }
  }

  void _teardown() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _chars.clear();
    _stateSub?.cancel();
    _stateSub = null;
    _device = null;
    _set(LinkState.disconnected);
  }

  @override
  Future<String> read(CharKey k) async {
    final c = _char(k);
    try {
      return utf8.decode(await c.read(), allowMalformed: true);
    } on FlutterBluePlusException {
      throw _mapError();
    }
  }

  @override
  Future<void> write(CharKey k, String json) async {
    final c = _char(k);
    try {
      await c.write(utf8.encode(json));
    } on FlutterBluePlusException {
      throw _mapError();
    }
  }

  @override
  Stream<String> notifications(CharKey k) => _ctrl(k).stream;

  StreamController<String> _ctrl(CharKey k) => _notify.putIfAbsent(k, StreamController<String>.broadcast);

  BluetoothCharacteristic _char(CharKey k) {
    final c = _chars[k];
    if (_current != LinkState.connected || c == null) throw const DeviceException('device_disconnected');
    return c;
  }

  DeviceException _mapError() => DeviceException(
        _current == LinkState.connected ? 'ble_error' : 'device_disconnected',
      );
}
