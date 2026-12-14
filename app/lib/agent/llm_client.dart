import 'agent_messages.dart';

/// The model is unreachable (rate limit, network, App Check, ...).
class LlmUnavailable implements Exception {
  const LlmUnavailable(this.detail);
  final String detail;

  @override
  String toString() => 'LlmUnavailable($detail)';
}

abstract interface class LlmClient {
  /// One model step: text, function calls, or both. Throws [LlmUnavailable].
  Future<ModelMsg> generate(List<AgentMsg> history);
}
