/// A device-side failure with a machine-readable [reason], e.g.
/// `device_disconnected`, `device_timeout`, `sensor_read_failed`, or a
/// firmware ack error such as `max_rules` / `not_found`.
class DeviceException implements Exception {
  const DeviceException(this.reason);
  final String reason;

  @override
  String toString() => 'DeviceException($reason)';
}
