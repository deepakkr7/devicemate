import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';

const kBatteryPromptText = 'To keep live alerts coming while the app is in the background, allow DeviceMate '
    'to ignore battery optimisation. Your rules keep working on the device either way.';

/// Asks once (after the first successful connect) to exempt the app from
/// battery optimisation. Optional: rules run on the device regardless.
Future<void> maybeAskBatteryExemption(BuildContext context, LocalStore store) async {
  const flag = 'battery_prompt_shown';
  if (store.flag(flag)) return;
  await store.setFlag(flag, true);
  if (await FlutterForegroundTask.isIgnoringBatteryOptimizations) return;
  if (!context.mounted) return;
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Background alerts'),
      content: const Text(kBatteryPromptText),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Allow')),
      ],
    ),
  );
  if (yes == true) await FlutterForegroundTask.requestIgnoreBatteryOptimization();
}
