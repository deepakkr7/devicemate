import 'dart:convert';
import 'dart:io';

import 'package:devicemate/ble/gatt_uuids.dart';
import 'package:flutter_test/flutter_test.dart';

// The firmware and the app must agree on every UUID. The source of truth is
// shared/gatt_uuids.json; this test fails if either side drifts.
void main() {
  final json = jsonDecode(File('../shared/gatt_uuids.json').readAsStringSync()) as Map<String, dynamic>;
  final header = File('../firmware/include/gatt_uuids.h').readAsStringSync();

  const jsonKeys = {
    CharKey.reading: 'reading',
    CharKey.command: 'command',
    CharKey.commandAck: 'command_ack',
    CharKey.rules: 'rules',
    CharKey.events: 'events',
    CharKey.timeSync: 'time_sync',
    CharKey.status: 'status',
  };

  test('service uuid matches json and firmware header', () {
    expect(kServiceUuid, json['service']);
    expect(header, contains('"$kServiceUuid"'));
  });

  for (final k in CharKey.values) {
    test('${k.name} uuid matches json and firmware header', () {
      expect(kCharUuids[k], json[jsonKeys[k]]);
      expect(header, contains('"${kCharUuids[k]}"'));
    });
  }
}
