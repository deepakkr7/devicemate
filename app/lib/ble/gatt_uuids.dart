// Copied from shared/gatt_uuids.json. test/ble/gatt_contract_test.dart keeps
// this, the JSON and firmware/include/gatt_uuids.h in step.

enum CharKey { reading, command, commandAck, rules, events, timeSync, status }

const String kServiceUuid = '667c5cc3-9c3e-4dc9-9159-9479ff58edcf';

const Map<CharKey, String> kCharUuids = {
  CharKey.reading: '8934cc60-4e33-4df3-93b4-aacdf1a65022',
  CharKey.command: '86141e99-c1d2-4479-98e2-7da8e3606fb3',
  CharKey.commandAck: 'e9de4189-7a7f-4f81-a792-07f16c8dd074',
  CharKey.rules: '74d25256-eb63-4a30-bea4-5804929bb2c9',
  CharKey.events: 'c03bc960-66a8-4ec3-bd1b-6d95bb26b645',
  CharKey.timeSync: 'da6f40bc-88fb-4e70-aa9f-ab72394099de',
  CharKey.status: '4f40c9e4-dd99-418e-8736-9f8e255806d1',
};
