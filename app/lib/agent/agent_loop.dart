import '../ble/device_api.dart';
import 'agent_messages.dart';
import 'llm_client.dart';
import 'tool_registry.dart';

class ConfirmRequest {
  const ConfirmRequest({required this.tool, required this.text});
  final String tool;
  final String text;
}

class AgentTurnResult {
  const AgentTurnResult({required this.reply, required this.newMessages, required this.toolsUsed});
  final String reply;

  /// Messages to append to the session history (always starts with the user's).
  final List<AgentMsg> newMessages;
  final List<String> toolsUsed;
}

/// Runs one user message through the model with tool calling (spec §11):
/// read-only tools run at once, device-changing tools need a Confirm, at most
/// [maxRounds] tool rounds per message.
class AgentLoop {
  AgentLoop(this._llm, this._tools, this._api, {this.maxRounds = 5, this.historyTurns = 10});

  static const capReply = "Sorry, I couldn't finish that in a few steps. Please try a simpler request.";
  static const unavailableReply = 'The assistant is unavailable right now (rate limit or network). '
      'Your device keeps working, and you can use the Device and Rules screens.';

  final LlmClient _llm;
  final ToolRegistry _tools;
  final DeviceApi _api;
  final int maxRounds;
  final int historyTurns;

  Future<AgentTurnResult> runTurn(
    List<AgentMsg> prior,
    String userText, {
    required Future<bool> Function(ConfirmRequest) confirm,
    void Function(String tool)? onToolCall,
  }) async {
    final base = trimHistory(prior, historyTurns - 1);
    final user = UserMsg(userText);
    final turn = <AgentMsg>[user];
    final used = <String>[];

    for (var round = 1; round <= maxRounds; round++) {
      final ModelMsg m;
      try {
        m = await _llm.generate([...base, ...turn]);
      } on LlmUnavailable {
        // Keep only the user's message so history stays well-formed.
        return AgentTurnResult(reply: unavailableReply, newMessages: [user], toolsUsed: used);
      }
      turn.add(m);
      if (m.calls.isEmpty) {
        return AgentTurnResult(reply: m.text ?? '', newMessages: turn, toolsUsed: used);
      }
      final results = <ToolResult>[];
      for (final c in m.calls) {
        onToolCall?.call(c.name);
        used.add(c.name);
        results.add(ToolResult(c.name, await _runCall(c, confirm), id: c.id));
      }
      turn.add(ToolResultsMsg(results));
    }
    turn.add(const ModelMsg(text: capReply));
    return AgentTurnResult(reply: capReply, newMessages: turn, toolsUsed: used);
  }

  Future<Map<String, Object?>> _runCall(ToolCall c, Future<bool> Function(ConfirmRequest) confirm) async {
    final tool = _tools.byName(c.name);
    if (tool == null) return {'ok': false, 'reason': 'unknown_tool'};
    final problem = tool.validate(c.args);
    if (problem != null) return {'ok': false, 'reason': 'invalid_args', 'detail': problem};
    if (tool.changesDevice) {
      if (!_api.isConnected) return {'ok': false, 'reason': 'device_disconnected'};
      final yes = await confirm(ConfirmRequest(tool: tool.name, text: tool.confirmText(c.args)));
      if (!yes) return {'ok': false, 'reason': 'user_declined'};
    }
    return tool.run(c.args);
  }

  /// Keeps the last [turns] user turns. Cuts only at user messages, so a
  /// function call is never separated from its response.
  static List<AgentMsg> trimHistory(List<AgentMsg> all, int turns) {
    if (turns <= 0) return const [];
    final starts = [
      for (var i = 0; i < all.length; i++)
        if (all[i] is UserMsg) i,
    ];
    if (starts.length <= turns) {
      return starts.isEmpty ? const [] : all.sublist(starts.first);
    }
    return all.sublist(starts[starts.length - turns]);
  }
}
