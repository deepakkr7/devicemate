import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ble/ble_transport.dart';
import 'chat/chat_screen.dart';
import 'chat/voice_input.dart';
import 'data/local_store.dart';
import 'device/device_bloc.dart';
import 'device/device_screen.dart';
import 'monitoring/battery_prompt.dart';
import 'rules/rules_bloc.dart';
import 'rules/rules_screen.dart';

/// Before a scan: ask for the Bluetooth permissions, then, if Bluetooth is
/// off, show Android's "turn on Bluetooth?" dialog.
Future<BlePrep> prepareBle() async {
  final res = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
  if (!res.values.every((s) => s.isGranted || s.isLimited)) return BlePrep.permissionDenied;

  final now = await FlutterBluePlus.adapterState
      .firstWhere((s) => s != BluetoothAdapterState.unknown)
      .timeout(const Duration(seconds: 3), onTimeout: () => BluetoothAdapterState.unknown);
  if (now == BluetoothAdapterState.on) return BlePrep.ready;
  try {
    // Shows the system dialog and waits for the adapter to come on; throws
    // if the user taps Deny.
    await FlutterBluePlus.turnOn(timeout: 30);
    return BlePrep.ready;
  } on Object {
    return BlePrep.bluetoothOff;
  }
}

/// Bottom-nav shell: Device · Chat · Rules. Blocs are provided by main.dart.
class DeviceMateApp extends StatelessWidget {
  const DeviceMateApp({super.key, required this.store, required this.speech});

  final LocalStore store;
  final SpeechEngine speech;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DeviceMate',
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        home: _Shell(store: store, speech: speech),
      );
}

class _Shell extends StatefulWidget {
  const _Shell({required this.store, required this.speech});
  final LocalStore store;
  final SpeechEngine speech;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return BlocListener<DeviceBloc, DeviceState>(
      listenWhen: (a, b) => a.link != LinkState.connected && b.link == LinkState.connected,
      listener: (context, _) => maybeAskBatteryExemption(context, widget.store),
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            DeviceScreen(
              prepareBle: prepareBle,
              onOpenAlerts: () {
                context.read<RulesBloc>().add(const RulesRefreshed());
                setState(() => _tab = 2);
              },
            ),
            ChatScreen(
              micButton: (onFinal, onPartial) =>
                  VoiceInput(engine: widget.speech, onFinal: onFinal, onPartial: onPartial),
            ),
            const RulesScreen(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) {
            if (i == 2) context.read<RulesBloc>().add(const RulesRefreshed());
            setState(() => _tab = i);
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.sensors), label: 'Device'),
            NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
            NavigationDestination(icon: Icon(Icons.rule), label: 'Rules'),
          ],
        ),
      ),
    );
  }
}
