import 'ble_transport.dart';
import 'protocol.dart';

class ConnectSummary {
  const ConnectSummary({required this.status, required this.awayEvents});
  final DeviceStatus status;

  /// Events read from the device on connect that the phone had not seen.
  final int awayEvents;
}

/// What the app (tools, BLoCs) may do with the device. Every method throws
/// `DeviceException` with an explicit reason; none returns a guessed value.
abstract interface class DeviceApi {
  Stream<LinkState> get linkState;
  bool get isConnected;
  Stream<Reading> get readings;
  Reading? get lastReading;
  Stream<DeviceEvent> get liveEvents;

  Future<ConnectSummary> connect(String deviceId);
  Future<void> disconnect();
  Future<Reading> readSensor();
  Future<DeviceStatus> status();
  Future<void> setOutput({required bool on, int? durationS});
  Future<List<Rule>> listRules();
  Future<int> addRule(Metric m, RuleOp op, double value);
  Future<void> replaceRule(Rule r);
  Future<void> deleteRule(int id);
}
