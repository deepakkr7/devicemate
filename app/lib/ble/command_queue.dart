import 'dart:async';
import 'dart:convert';

import 'ble_transport.dart';
import 'device_exception.dart';
import 'gatt_uuids.dart';
import 'protocol.dart';

/// Sends device-changing writes one at a time and waits for the matching
/// `command_ack`. On timeout it retries once with the same id (the firmware
/// re-sends its stored ack instead of executing twice).
class CommandQueue {
  CommandQueue(this._t, {this.timeout = const Duration(seconds: 3), this.retries = 1});

  final BleTransport _t;
  final Duration timeout;
  final int retries;
  Future<void> _tail = Future.value();

  Future<CommandAck> send(CharKey target, Map<String, Object?> payload) {
    final id = payload['id'];
    if (id is! String || id.isEmpty) throw ArgumentError('payload needs a non-empty "id"');
    final json = jsonEncode(payload);
    final run = _tail.then((_) => _sendOne(target, id, json));
    _tail = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<CommandAck> _sendOne(CharKey target, String id, String json) async {
    for (var attempt = 0; attempt <= retries; attempt++) {
      final done = Completer<CommandAck>();
      final ackSub = _t.notifications(CharKey.commandAck).listen((s) {
        final CommandAck ack;
        try {
          ack = CommandAck.fromJson(jsonDecode(s) as Map<String, dynamic>);
        } on Object {
          return; // malformed ack: ignore
        }
        if (ack.id == id && !done.isCompleted) done.complete(ack);
      });
      final linkSub = _t.linkState.listen((s) {
        if (s == LinkState.disconnected && !done.isCompleted) {
          done.completeError(const DeviceException('device_disconnected'));
        }
      });
      try {
        await _t.write(target, json);
        return await done.future.timeout(timeout);
      } on TimeoutException {
        continue;
      } finally {
        // Not awaited: nothing depends on the cancel completing.
        unawaited(ackSub.cancel());
        unawaited(linkSub.cancel());
      }
    }
    throw const DeviceException('device_timeout');
  }
}
