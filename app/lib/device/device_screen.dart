import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../ble/ble_transport.dart';
import '../ble/protocol.dart';
import 'device_bloc.dart';

/// Whether the phone is ready to scan.
enum BlePrep { ready, permissionDenied, bluetoothOff }

/// Spec §11, screen 1: scan → connect → live card. Never shows a value the
/// device did not just send.
class DeviceScreen extends StatelessWidget {
  const DeviceScreen({super.key, required this.prepareBle, required this.onOpenAlerts});

  /// Asks for permissions and for Bluetooth to be turned on.
  final Future<BlePrep> Function() prepareBle;
  final VoidCallback onOpenAlerts;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DeviceBloc, DeviceState>(
      builder: (context, s) {
        final connected = s.link == LinkState.connected;
        return Scaffold(
          appBar: AppBar(
            title: const Text('DeviceMate'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(child: _LinkBadge(s.link)),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (connected) _LiveCard(state: s, onOpenAlerts: onOpenAlerts) else _Disconnected(state: s, prepareBle: prepareBle),
              if (s.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_errorText(s.error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        );
      },
    );
  }

  static String _errorText(String reason) => switch (reason) {
        'not_a_devicemate' => 'That device is not a DeviceMate.',
        'device_disconnected' => 'Could not connect. Is the device on and in range?',
        'none_found' => 'No DeviceMate found nearby. Is the board powered on and close by?',
        'scan_failed' => 'Scan failed. Check that Bluetooth is on and try again.',
        _ => 'Could not connect ($reason).',
      };
}

class _LinkBadge extends StatelessWidget {
  const _LinkBadge(this.link);
  final LinkState link;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (link) {
      LinkState.connected => Text('● Connected', style: TextStyle(color: Colors.green.shade700)),
      LinkState.connecting => const Text('○ Connecting…'),
      LinkState.disconnected => Text('○ Disconnected', style: TextStyle(color: scheme.outline)),
    };
  }
}

class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.state, required this.onOpenAlerts});
  final DeviceState state;
  final VoidCallback onOpenAlerts;

  @override
  Widget build(BuildContext context) {
    final r = state.reading;
    final text = Theme.of(context).textTheme;
    final away = state.awayEvents;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (r == null)
              const Text('Waiting for the first reading…')
            else if (!r.ok)
              const Text('Sensor read failed')
            else
              Row(children: [
                const Text('🌡 '),
                Text('${r.t!.toStringAsFixed(1)} °C', style: text.headlineSmall),
                const SizedBox(width: 24),
                const Text('💧 '),
                Text('${r.h!.round()} %', style: text.headlineSmall),
              ]),
            const SizedBox(height: 12),
            Row(children: [
              const Text('Fan  '),
              if (r != null) ...[
                Text(r.fanOn ? 'ON' : 'OFF', style: text.titleMedium),
                const Spacer(),
                FilledButton.tonalIcon(
                  onPressed: state.fanBusy ? null : () => _confirmFan(context, !r.fanOn),
                  icon: const Icon(Icons.power_settings_new),
                  label: Text(state.fanBusy ? 'Switching…' : (r.fanOn ? 'Turn off' : 'Turn on')),
                ),
              ] else
                const Text('—'),
            ]),
            if (state.fanError != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text("Couldn't switch the fan (${state.fanError}).",
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 8),
            Text('Rules: ${state.activeRules} active · enforced on device ✓'),
            if (away > 0) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: () {
                  context.read<DeviceBloc>().add(const AwayBannerDismissed());
                  onOpenAlerts();
                },
                child: Row(children: [
                  Expanded(child: Text('⚠ $away alert${away == 1 ? '' : 's'} while you were away')),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => context.read<DeviceBloc>().add(const DisconnectRequested()),
                child: const Text('Disconnect'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Same rule as in chat: nothing changes the device without a Confirm.
Future<void> _confirmFan(BuildContext context, bool on) async {
  final bloc = context.read<DeviceBloc>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(on ? 'Turn ON fan?' : 'Turn OFF fan?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
      ],
    ),
  );
  if (ok == true) bloc.add(FanSetRequested(on));
}

class _Disconnected extends StatelessWidget {
  const _Disconnected({required this.state, required this.prepareBle});
  final DeviceState state;
  final Future<BlePrep> Function() prepareBle;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<DeviceBloc>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(state.link == LinkState.connecting ? 'Connecting…' : 'Device disconnected',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        const Text('Rules stored on the device keep running while the phone is away.'),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: state.scanning || state.link == LinkState.connecting
              ? null
              : () async {
                  final prep = await prepareBle();
                  if (prep == BlePrep.ready) {
                    bloc.add(const ScanRequested());
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(prep == BlePrep.bluetoothOff
                          ? 'Bluetooth is off. Turn it on to find the device.'
                          : 'Bluetooth permission is needed to find the device.'),
                    ));
                  }
                },
          icon: const Icon(Icons.bluetooth_searching),
          label: Text(state.scanning ? 'Scanning…' : 'Scan for DeviceMate'),
        ),
        for (final h in state.hits)
          ListTile(
            leading: const Icon(Icons.memory),
            title: Text(h.name.isEmpty ? 'DeviceMate' : h.name),
            subtitle: Text('${h.id} · ${h.rssi} dBm'),
            onTap: () => bloc.add(DeviceChosen(h.id)),
          ),
      ],
    );
  }
}

/// For callers that want a one-line reading summary.
String describeReading(Reading r) => r.ok ? '${r.t!.toStringAsFixed(1)} °C, ${r.h!.round()} %' : 'sensor read failed';
