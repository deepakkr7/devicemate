import 'dart:async';
import 'dart:convert';

import 'package:devicemate/ble/command_queue.dart';
import 'package:devicemate/ble/ble_transport.dart';
import 'package:devicemate/ble/device_exception.dart';
import 'package:devicemate/ble/gatt_uuids.dart';
import 'package:devicemate/ble/protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fake_async/fake_async.dart' as fa_lib show fakeAsync;
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_transport.dart';

Map<String, Object?> cmd(String id) => {'id': id, 'op': 'output', 'target': 'fan', 'state': 'off'};

void main() {
  late FakeTransport t;
  late CommandQueue q;

  // The queue must be built inside the fakeAsync zone so its futures run there.
  void fakeAsync(void Function(FakeAsync fa) body) => fa_lib.fakeAsync((fa) {
        t = FakeTransport()..setLink(LinkState.connected);
        q = CommandQueue(t);
        body(fa);
      });

  setUp(() {
    t = FakeTransport()..setLink(LinkState.connected);
    q = CommandQueue(t);
  });

  test('one in flight', () {
    fakeAsync((fa) {
      q.send(CharKey.command, cmd('a'));
      q.send(CharKey.command, cmd('b'));
      fa.flushMicrotasks();
      expect(t.writes.length, 1);
      t.ack('a');
      fa.flushMicrotasks();
      expect(t.writes.length, 2);
      expect(jsonDecode(t.writes[1].$2)['id'], 'b');
    });
  });

  test('matching ack resolves', () {
    fakeAsync((fa) {
      CommandAck? got;
      q.send(CharKey.command, cmd('a')).then((a) => got = a);
      fa.flushMicrotasks();
      t.ack('other');
      fa.flushMicrotasks();
      expect(got, isNull);
      t.ack('a', ok: false, err: 'bad_target');
      fa.flushMicrotasks();
      expect(got!.id, 'a');
      expect(got!.err, 'bad_target');
    });
  });

  test('timeout then retry with same id succeeds', () {
    fakeAsync((fa) {
      CommandAck? got;
      q.send(CharKey.command, cmd('a')).then((a) => got = a);
      fa.elapse(const Duration(seconds: 3));
      expect(t.writes.length, 2);
      expect(t.writes[1].$2, t.writes[0].$2);
      t.ack('a');
      fa.flushMicrotasks();
      expect(got!.ok, isTrue);
    });
  });

  test('two timeouts throw device_timeout', () {
    fakeAsync((fa) {
      Object? error;
      q.send(CharKey.command, cmd('a')).catchError((Object e) {
        error = e;
        return const CommandAck(id: '', ok: false);
      });
      fa.elapse(const Duration(seconds: 6));
      expect(t.writes.length, 2);
      expect((error as DeviceException).reason, 'device_timeout');
    });
  });

  test('disconnect while waiting throws device_disconnected', () {
    fakeAsync((fa) {
      Object? error;
      q.send(CharKey.command, cmd('a')).catchError((Object e) {
        error = e;
        return const CommandAck(id: '', ok: false);
      });
      fa.flushMicrotasks();
      t.setLink(LinkState.disconnected);
      fa.flushMicrotasks();
      expect((error as DeviceException).reason, 'device_disconnected');
    });
  });

  test('a failed command does not block the next one', () {
    fakeAsync((fa) {
      q.send(CharKey.command, cmd('a')).catchError((Object _) => const CommandAck(id: '', ok: false));
      CommandAck? second;
      q.send(CharKey.command, cmd('b')).then((a) => second = a);
      fa.elapse(const Duration(seconds: 6)); // 'a' times out twice
      expect(jsonDecode(t.writes.last.$2)['id'], 'b');
      t.ack('b');
      fa.flushMicrotasks();
      expect(second!.ok, isTrue);
    });
  });

  test('writing while disconnected throws device_disconnected', () async {
    t.setLink(LinkState.disconnected);
    await expectLater(
      q.send(CharKey.command, cmd('a')),
      throwsA(isA<DeviceException>().having((e) => e.reason, 'reason', 'device_disconnected')),
    );
  });

  test('missing id is a programming error', () {
    expect(() => q.send(CharKey.command, {'op': 'output'}), throwsArgumentError);
  });

  test('unused stream is harmless', () async {
    // Acks with no waiter are ignored.
    t.ack('nobody');
    await Future<void>.delayed(Duration.zero);
    unawaited(Future<void>.value());
  });
}
