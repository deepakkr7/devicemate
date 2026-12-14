/// Provider-neutral conversation history for the agent loop.
sealed class AgentMsg {
  const AgentMsg();
}

class UserMsg extends AgentMsg {
  const UserMsg(this.text);
  final String text;
}

class ToolCall {
  const ToolCall(this.name, this.args, {this.id});
  final String name;
  final Map<String, Object?> args;
  final String? id; // provider call id, echoed back in the result
}

class ModelMsg extends AgentMsg {
  const ModelMsg({this.text, this.calls = const [], this.raw});
  final String? text;
  final List<ToolCall> calls;

  /// The provider's original message, sent back verbatim in later requests.
  /// Gemini 3 needs this: function-call parts carry thought signatures that
  /// must be returned unchanged.
  final Object? raw;
}

class ToolResult {
  const ToolResult(this.name, this.result, {this.id});
  final String name;
  final Map<String, Object?> result;
  final String? id;
}

/// The results for every call in the preceding [ModelMsg], in order.
class ToolResultsMsg extends AgentMsg {
  const ToolResultsMsg(this.results);
  final List<ToolResult> results;
}
