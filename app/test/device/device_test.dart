import 'package:bloc_test/bloc_test.dart';
import 'package:devicemate/ble/ble_transport.dart';
import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/device/device_bloc.dart';
import 'package:devicemate/device/device_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_device_api.dart';
import '../fakes/fake_transport.dart';

void main() {
  late FakeDeviceApi api;
  late FakeTransport transport;

  setUp(() {
    api = FakeDeviceApi()..connected = false;
    transport = FakeTransport();
  });

  group('bloc', () {
    blocTest<DeviceBloc, DeviceState>(
      'connect sets awayEvents and active rule count from the device',
      build: () => DeviceBloc(api, transport),
      act: (b) => b.add(const DeviceChosen('AA:BB')),
      wait: const Duration(milliseconds: 10),
      verify: (b) {
        expect(b.state.link, LinkState.connected);
        expect(b.state.awayEvents, 1);
        expect(b.state.activeRules, 1);
        expect(api.calls, contains('connect(AA:BB)'));
      },
    );

    blocTest<DeviceBloc, DeviceState>(
      'readings update state',
      build: () => DeviceBloc(api, transport),
      act: (b) async {
        b.add(const DeviceChosen('AA:BB'));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        api.readingsCtl.add(const Reading(t: 25.1, h: 40, ts: 1, fanOn: true));
      },
      wait: const Duration(milliseconds: 10),
      verify: (b) => expect(b.state.reading!.t, 25.1),
    );

    blocTest<DeviceBloc, DeviceState>(
      'link drop clears reading',
      build: () => DeviceBloc(api, transport),
      act: (b) async {
        b.add(const DeviceChosen('AA:BB'));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        api.readingsCtl.add(const Reading(t: 25.1, h: 40, ts: 1, fanOn: true));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        api.setConnected(false);
      },
      wait: const Duration(milliseconds: 10),
      verify: (b) {
        expect(b.state.link, LinkState.disconnected);
        expect(b.state.reading, isNull);
      },
    );

    blocTest<DeviceBloc, DeviceState>(
      'scan lists hits',
      build: () => DeviceBloc(api, transport),
      act: (b) => b.add(const ScanRequested()),
      wait: const Duration(milliseconds: 10),
      verify: (b) => expect(b.state.hits.single.name, 'DeviceMate'),
    );

    blocTest<DeviceBloc, DeviceState>(
      'dismissing the banner clears awayEvents',
      build: () => DeviceBloc(api, transport),
      act: (b) async {
        b.add(const DeviceChosen('AA:BB'));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        b.add(const AwayBannerDismissed());
      },
      wait: const Duration(milliseconds: 10),
      verify: (b) => expect(b.state.awayEvents, 0),
    );
  });

  group('screen', () {
    Future<void> pump(WidgetTester tester, DeviceState state) => tester.pumpWidget(MaterialApp(
          home: BlocProvider<DeviceBloc>(
            create: (_) => _StaticDeviceBloc(state, api, transport),
            child: DeviceScreen(ensurePermissions: () async => true, onOpenAlerts: () {}),
          ),
        ));

    const connected = DeviceState(
      link: LinkState.connected,
      reading: Reading(t: 24.6, h: 61.2, ts: 1, fanOn: false),
      activeRules: 2,
      awayEvents: 1,
    );

    testWidgets('connected shows live card', (tester) async {
      await pump(tester, connected);
      expect(find.text('● Connected'), findsOneWidget);
      expect(find.text('24.6 °C'), findsOneWidget);
      expect(find.text('61 %'), findsOneWidget);
      expect(find.text('OFF'), findsOneWidget);
      expect(find.text('Rules: 2 active · enforced on device ✓'), findsOneWidget);
      expect(find.text('⚠ 1 alert while you were away'), findsOneWidget);
    });

    testWidgets('disconnected shows no values', (tester) async {
      await pump(tester, const DeviceState());
      expect(find.text('Device disconnected'), findsOneWidget);
      expect(find.textContaining('°C'), findsNothing);
      expect(find.text('Scan for DeviceMate'), findsOneWidget);
    });

    testWidgets('sensor failure shows no number', (tester) async {
      await pump(
        tester,
        const DeviceState(
          link: LinkState.connected,
          reading: Reading(t: null, h: null, ts: -1, fanOn: true, err: 'sensor_read_failed'),
        ),
      );
      expect(find.text('Sensor read failed'), findsOneWidget);
      expect(find.textContaining('°C'), findsNothing);
      expect(find.text('ON'), findsOneWidget);
    });

    testWidgets('no banner without away events', (tester) async {
      await pump(tester, const DeviceState(link: LinkState.connected, reading: Reading(t: 20, h: 50, ts: 1, fanOn: false)));
      expect(find.textContaining('while you were away'), findsNothing);
      expect(find.text('50 %'), findsOneWidget);
    });

    testWidgets('plural alerts', (tester) async {
      await pump(tester, const DeviceState(link: LinkState.connected, awayEvents: 3));
      expect(find.text('⚠ 3 alerts while you were away'), findsOneWidget);
    });
  });
}

/// A DeviceBloc frozen in one state, for widget tests.
class _StaticDeviceBloc extends DeviceBloc {
  _StaticDeviceBloc(DeviceState s, FakeDeviceApi api, FakeTransport t) : super(api, t, initial: s);
}
