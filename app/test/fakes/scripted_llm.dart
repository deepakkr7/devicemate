import 'package:devicemate/agent/agent_messages.dart';
import 'package:devicemate/agent/llm_client.dart';

/// Returns queued model replies in order (the last repeats) and records the
/// history it was given on each call.
class ScriptedLlm implements LlmClient {
  ScriptedLlm(this.replies);

  final List<ModelMsg> replies;
  final histories = <List<AgentMsg>>[];
  Object? throwOnCall;

  @override
  Future<ModelMsg> generate(List<AgentMsg> history) async {
    histories.add(List.of(history));
    final t = throwOnCall;
    if (t != null) throw t;
    return replies.length > 1 ? replies.removeAt(0) : replies.first;
  }
}

ModelMsg text(String s) => ModelMsg(text: s);
ModelMsg call(String name, [Map<String, Object?> args = const {}]) => ModelMsg(calls: [ToolCall(name, args)]);
