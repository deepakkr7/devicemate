import 'gatt_uuids.dart';

enum LinkState { disconnected, connecting, connected }

class ScanHit {
  const ScanHit({required this.id, required this.name, required this.rssi});
  final String id;
  final String name;
  final int rssi;
}

/// The raw BLE link to one DeviceMate. Payloads are UTF-8 JSON strings.
/// Every read/write throws `DeviceException('device_disconnected')` when the
/// link is down.
abstract interface class BleTransport {
  Stream<LinkState> get linkState;
  LinkState get current;

  /// Scans for devices advertising the DeviceMate service.
  Stream<List<ScanHit>> scan({Duration timeout});

  /// Connects, requests MTU 247, discovers the service and subscribes to all
  /// notifying characteristics.
  Future<void> connect(String deviceId);
  Future<void> disconnect();

  Future<String> read(CharKey k);
  Future<void> write(CharKey k, String json);
  Stream<String> notifications(CharKey k);
}
