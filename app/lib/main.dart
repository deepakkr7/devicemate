import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'agent/agent_loop.dart';
import 'agent/agent_messages.dart';
import 'agent/firebase_llm_client.dart';
import 'agent/llm_client.dart';
import 'agent/tool_registry.dart';
import 'app.dart';
import 'ble/ble_repository.dart';
import 'ble/command_queue.dart';
import 'ble/fbp_transport.dart';
import 'chat/agent_bloc.dart';
import 'chat/voice_input.dart';
import 'data/local_store.dart';
import 'device/device_bloc.dart';
import 'firebase_setup.dart';
import 'monitoring/alert_notifier.dart';
import 'monitoring/monitoring_service.dart';
import 'rules/rules_bloc.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();

  final docs = await getApplicationDocumentsDirectory();
  final store = await LocalStore.open('${docs.path}/devicemate');
  final firebaseReady = await initFirebase();

  final transport = FbpTransport();
  final repo = BleRepository(
    transport,
    CommandQueue(transport),
    store,
    epochNow: () => DateTime.now().millisecondsSinceEpoch ~/ 1000,
    newId: () => const Uuid().v4(),
  );
  final tools = ToolRegistry(repo, store);
  final LlmClient llm = firebaseReady ? FirebaseLlmClient(tools.all) : const _NoFirebase();

  final sink = LocalNotificationSink();
  await sink.init();
  MonitoringService(repo, AlertNotifier(sink, store.cachedRules)).start();

  final deviceBloc = DeviceBloc(repo, transport);
  runApp(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: deviceBloc),
      BlocProvider(
        create: (_) => AgentBloc(
          AgentLoop(llm, tools, repo),
          store,
          onRulesChanged: () => deviceBloc.add(const RulesChanged()),
        ),
      ),
      BlocProvider(
        create: (_) => RulesBloc(repo, store, onRulesChanged: () => deviceBloc.add(const RulesChanged())),
      ),
    ],
    child: DeviceMateApp(store: store, speech: SttSpeechEngine()),
  ));
}

/// Used when the build has no google-services.json: the chat says the
/// assistant is unavailable; everything else works.
class _NoFirebase implements LlmClient {
  const _NoFirebase();

  @override
  Future<ModelMsg> generate(List<AgentMsg> history) async => throw const LlmUnavailable('firebase not configured');
}
