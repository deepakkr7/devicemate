import 'package:bloc_test/bloc_test.dart';
import 'package:devicemate/ble/ble_transport.dart';
import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/device/device_bloc.dart';
import 'package:devicemate/device/device_screen.dart';
import 'package:material_ui/material_ui.dart';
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
      'link drop clears an old fan error',
      setUp: () => api.connected = true,
      build: () => DeviceBloc(api, transport, initial: const DeviceState(link: LinkState.connected, fanError: 'timeout')),
      act: (b) => api.setConnected(false),
      wait: const Duration(milliseconds: 10),
      verify: (b) => expect(b.state.fanError, isNull),
    );

    blocTest<DeviceBloc, DeviceState>(
      'scan lists hits',
      build: () => DeviceBloc(api, transport),
      act: (b) => b.add(const ScanRequested()),
      wait: const Duration(milliseconds: 10),
      verify: (b) => expect(b.state.hits.single.name, 'DeviceMate'),
    );

    blocTest<DeviceBloc, DeviceState>(
      'a scan that finds nothing says so',
      setUp: () => transport.scanHits = const [],
      build: () => DeviceBloc(api, transport, scanFor: const Duration(milliseconds: 5)),
      act: (b) => b.add(const ScanRequested()),
      wait: const Duration(milliseconds: 20),
      verify: (b) {
        expect(b.state.scanning, isFalse);
        expect(b.state.error, 'none_found');
      },
    );

    blocTest<DeviceBloc, DeviceState>(
      'a failed scan stops and says so',
      setUp: () => transport.scanError = Exception('adapter off'),
      build: () => DeviceBloc(api, transport, scanFor: const Duration(seconds: 5)),
      act: (b) => b.add(const ScanRequested()),
      wait: const Duration(milliseconds: 20),
      verify: (b) {
        expect(b.state.scanning, isFalse);
        expect(b.state.error, 'scan_failed');
      },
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

    const fanOff = DeviceState(link: LinkState.connected, reading: Reading(t: null, h: null, ts: -1, fanOn: false, err: 'sensor_read_failed'));

    blocTest<DeviceBloc, DeviceState>(
      'fan request sends set_output and shows the acked state',
      setUp: () => api.connected = true,
      build: () => DeviceBloc(api, transport, initial: fanOff),
      act: (b) => b.add(const FanSetRequested(true)),
      wait: const Duration(milliseconds: 10),
      verify: (b) {
        expect(api.calls, contains('setOutput(on:true,durationS:null)'));
        expect(b.state.reading!.fanOn, isTrue);
        expect(b.state.reading!.err, 'sensor_read_failed');
        expect(b.state.fanBusy, isFalse);
        expect(b.state.fanError, isNull);
      },
    );

    blocTest<DeviceBloc, DeviceState>(
      'failed fan request keeps the old state and reports why',
      setUp: () => api
        ..connected = true
        ..failWith = 'timeout',
      build: () => DeviceBloc(api, transport, initial: fanOff),
      act: (b) => b.add(const FanSetRequested(true)),
      wait: const Duration(milliseconds: 10),
      verify: (b) {
        expect(b.state.reading!.fanOn, isFalse);
        expect(b.state.fanBusy, isFalse);
        expect(b.state.fanError, 'timeout');
      },
    );
  });

  group('screen', () {
    var prep = BlePrep.ready;
    setUp(() => prep = BlePrep.ready);

    Future<void> pump(WidgetTester tester, DeviceState state) => tester.pumpWidget(MaterialApp(
          home: BlocProvider<DeviceBloc>(
            create: (_) => _StaticDeviceBloc(state, api, transport),
            child: DeviceScreen(prepareBle: () async => prep, onOpenAlerts: () {}),
          ),
        ));

    testWidgets('Bluetooth off: scan explains instead of doing nothing', (tester) async {
      prep = BlePrep.bluetoothOff;
      await pump(tester, const DeviceState());
      await tester.tap(find.text('Scan for DeviceMate'));
      await tester.pump();
      expect(find.text('Bluetooth is off. Turn it on to find the device.'), findsOneWidget);
    });

    testWidgets('permission denied: scan explains', (tester) async {
      prep = BlePrep.permissionDenied;
      await pump(tester, const DeviceState());
      await tester.tap(find.text('Scan for DeviceMate'));
      await tester.pump();
      expect(find.text('Bluetooth permission is needed to find the device.'), findsOneWidget);
    });

    testWidgets('empty scan is explained', (tester) async {
      await pump(tester, const DeviceState(error: 'none_found'));
      expect(find.text('No DeviceMate found nearby. Is the board powered on and close by?'), findsOneWidget);
    });

    testWidgets('scan failure is explained', (tester) async {
      await pump(tester, const DeviceState(error: 'scan_failed'));
      expect(find.text('Scan failed. Check that Bluetooth is on and try again.'), findsOneWidget);
    });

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

    testWidgets('fan button asks to confirm; Cancel sends nothing', (tester) async {
      api.connected = true;
      await pump(tester, connected);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(find.text('Turn ON fan?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Turn ON fan?'), findsNothing);
      expect(api.calls.where((c) => c.startsWith('setOutput')), isEmpty);
      expect(find.text('OFF'), findsOneWidget);
    });

    testWidgets('confirming the fan button switches the fan', (tester) async {
      api.connected = true;
      await pump(tester, connected);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('setOutput(on:true,durationS:null)'));
      expect(find.text('ON'), findsOneWidget);
      expect(find.text('Turn off'), findsOneWidget);
    });

    testWidgets('fan button works while the sensor is failing', (tester) async {
      await pump(
        tester,
        const DeviceState(
          link: LinkState.connected,
          reading: Reading(t: null, h: null, ts: -1, fanOn: true, err: 'sensor_read_failed'),
        ),
      );
      expect(find.text('Turn off'), findsOneWidget);
    });

    testWidgets('fan error is shown', (tester) async {
      await pump(tester, connected.copyWith(fanError: () => 'timeout'));
      expect(find.text("Couldn't switch the fan (timeout)."), findsOneWidget);
    });

    testWidgets('no fan button before the first reading', (tester) async {
      await pump(tester, const DeviceState(link: LinkState.connected));
      expect(find.text('Turn on'), findsNothing);
      expect(find.text('Turn off'), findsNothing);
    });

    testWidgets('plural alerts', (tester) async {
      await pump(tester, const DeviceState(link: LinkState.connected, awayEvents: 3));
      expect(find.text('⚠ 3 alerts while you were away'), findsOneWidget);
    });
  });
}

/// A DeviceBloc frozen in one state, for widget tests.
class _StaticDeviceBloc extends DeviceBloc {
  _StaticDeviceBloc(DeviceState s, super.api, super.t) : super(initial: s);
}
