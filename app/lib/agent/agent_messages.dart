/// Provider-neutral conversation history for the agent loop.
sealed class AgentMsg {
  const AgentMsg();
}

class UserMsg extends AgentMsg {
  const UserMsg(this.text);
  final String text;
}

class ToolCall {
  const ToolCall(this.name, this.args);
  final String name;
  final Map<String, Object?> args;
}

class ModelMsg extends AgentMsg {
  const ModelMsg({this.text, this.calls = const []});
  final String? text;
  final List<ToolCall> calls;
}

class ToolResult {
  const ToolResult(this.name, this.result);
  final String name;
  final Map<String, Object?> result;
}

/// The results for every call in the preceding [ModelMsg], in order.
class ToolResultsMsg extends AgentMsg {
  const ToolResultsMsg(this.results);
  final List<ToolResult> results;
}
