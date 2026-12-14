import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../ble/protocol.dart';
import 'rules_bloc.dart';

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _time(int epochS) => epochS < 0
    ? 'time unknown'
    : DateFormat('d MMM, HH:mm').format(DateTime.fromMillisecondsSinceEpoch(epochS * 1000));

class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<RulesBloc, RulesState>(
      listenWhen: (a, b) => b.error != null && a.error != b.error,
      listener: (context, s) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_errorText(s.error!))));
        context.read<RulesBloc>().add(const ErrorShown());
      },
      builder: (context, s) {
        final bloc = context.read<RulesBloc>();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Rules & alerts'),
            actions: [
              IconButton(onPressed: () => bloc.add(const RulesRefreshed()), icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () async => bloc.add(const RulesRefreshed()),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!s.connected)
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: const ListTile(
                      leading: Icon(Icons.notifications_paused),
                      title: Text('Phone notifications paused — device still watching'),
                      subtitle: Text('Rules run on the device. Reconnect to change them or to get new alerts.'),
                    ),
                  ),
                Text('Rules (enforced on device)', style: Theme.of(context).textTheme.titleMedium),
                if (s.rules.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No rules yet. Ask in chat, e.g. "alert me above 30°C".'),
                  ),
                for (final r in s.rules)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_cap(r.describe())),
                    subtitle: Text('Rule #${r.id}${r.enabled ? '' : ' · off'}'),
                    leading: Switch(
                      value: r.enabled,
                      onChanged: s.connected ? (v) => bloc.add(RuleToggled(r.id, v)) : null,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete rule',
                      onPressed: s.connected ? () => _confirmDelete(context, r) : null,
                    ),
                  ),
                const SizedBox(height: 24),
                Text('Alert history', style: Theme.of(context).textTheme.titleMedium),
                if (s.events.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No alerts yet.')),
                for (final e in s.events)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.warning_amber),
                    title: Text('${_cap(e.metric.label)} peak ${e.peak.toStringAsFixed(1)} ${e.metric.unit} · rule #${e.ruleId}'),
                    subtitle: Text(
                      '${_time(e.tsStart)} – ${e.ended ? (e.tsEnd < 0 ? 'time unknown' : _time(e.tsEnd)) : 'ongoing'}',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, Rule r) async {
    final bloc = context.read<RulesBloc>();
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete rule #${r.id} (${r.describe()})?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true) bloc.add(RuleDeleted(r.id));
  }

  static String _errorText(String reason) => switch (reason) {
        'device_disconnected' => 'Device disconnected. Reconnect to change rules.',
        'not_found' => 'That rule no longer exists on the device.',
        'device_timeout' => 'The device did not answer. Try again.',
        _ => 'The device refused the change ($reason).',
      };
}
