import 'dart:io';

import 'package:devicemate/agent/agent_loop.dart';
import 'package:devicemate/agent/agent_messages.dart';
import 'package:devicemate/agent/llm_client.dart';
import 'package:devicemate/agent/tool_registry.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_device_api.dart';
import '../fakes/scripted_llm.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late FakeDeviceApi api;
  late ToolRegistry tools;
  final confirms = <ConfirmRequest>[];
  var answer = true;

  Future<bool> confirm(ConfirmRequest r) async {
    confirms.add(r);
    return answer;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_loop');
    store = await LocalStore.open(dir.path);
    api = FakeDeviceApi();
    tools = ToolRegistry(api, store);
    confirms.clear();
    answer = true;
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  AgentLoop loop(ScriptedLlm llm) => AgentLoop(llm, tools, api);

  ToolResultsMsg lastResults(ScriptedLlm llm) => llm.histories.last.last as ToolResultsMsg;

  test('plain text reply', () async {
    final llm = ScriptedLlm([text('Hi!')]);
    final r = await loop(llm).runTurn([], 'hello', confirm: confirm);
    expect(r.reply, 'Hi!');
    expect(llm.histories.length, 1);
    expect(r.newMessages.first, isA<UserMsg>());
    expect(r.newMessages.last, isA<ModelMsg>());
  });

  test('read-only tool runs without confirm', () async {
    final llm = ScriptedLlm([call('read_sensor'), text('It is 24.6 °C.')]);
    final used = <String>[];
    final r = await loop(llm).runTurn([], "what's the temperature?", confirm: confirm, onToolCall: used.add);
    expect(confirms, isEmpty);
    expect(lastResults(llm).results.single.result['t'], 24.6);
    expect(r.reply, 'It is 24.6 °C.');
    expect(used, ['read_sensor']);
    expect(r.toolsUsed, ['read_sensor']);
  });

  test('device tool confirmed runs', () async {
    final llm = ScriptedLlm([
      call('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 10}),
      text('Fan is on for 10 s.'),
    ]);
    await loop(llm).runTurn([], 'turn on the fan for 10 seconds', confirm: confirm);
    expect(confirms.single.text, 'Turn ON fan for 10 seconds?');
    expect(confirms.single.tool, 'set_output');
    expect(api.calls, contains('setOutput(on:true,durationS:10)'));
  });

  test('declined returns user_declined to model', () async {
    answer = false;
    final llm = ScriptedLlm([call('set_output', {'target': 'fan', 'state': 'on'}), text('OK, left it off.')]);
    await loop(llm).runTurn([], 'fan on', confirm: confirm);
    expect(lastResults(llm).results.single.result, {'ok': false, 'reason': 'user_declined'});
    expect(api.calls.where((c) => c.startsWith('setOutput')), isEmpty);
  });

  test('disconnected before confirm', () async {
    api.connected = false;
    final llm = ScriptedLlm([call('set_output', {'target': 'fan', 'state': 'on'}), text('Device is disconnected.')]);
    await loop(llm).runTurn([], 'fan on', confirm: confirm);
    expect(confirms, isEmpty);
    expect(lastResults(llm).results.single.result, {'ok': false, 'reason': 'device_disconnected'});
  });

  test('invalid args skip confirm', () async {
    final llm = ScriptedLlm([call('create_rule', {'metric': 't', 'op': '>', 'value': 200}), text('That is too high.')]);
    await loop(llm).runTurn([], 'alert me above 200C', confirm: confirm);
    expect(confirms, isEmpty);
    final res = lastResults(llm).results.single.result;
    expect(res['ok'], false);
    expect(res['reason'], 'invalid_args');
    expect(res['detail'], contains('80'));
  });

  test('unknown tool is reported to the model', () async {
    final llm = ScriptedLlm([call('launch_rocket'), text('I cannot do that.')]);
    await loop(llm).runTurn([], 'launch', confirm: confirm);
    expect(lastResults(llm).results.single.result, {'ok': false, 'reason': 'unknown_tool'});
  });

  test('five round cap', () async {
    final llm = ScriptedLlm([call('read_sensor')]);
    final r = await loop(llm).runTurn([], 'loop forever', confirm: confirm);
    expect(api.calls.where((c) => c == 'readSensor').length, 5);
    expect(llm.histories.length, 5);
    expect(r.reply, AgentLoop.capReply);
  });

  test('llm failure yields unavailable reply', () async {
    final llm = ScriptedLlm([text('unused')])..throwOnCall = const LlmUnavailable('429');
    final r = await loop(llm).runTurn([], 'hello', confirm: confirm);
    expect(r.reply, AgentLoop.unavailableReply);
    expect(r.newMessages.single, isA<UserMsg>()); // the user's message is kept
  });

  test('two calls in one model message both run, in order', () async {
    final llm = ScriptedLlm([
      ModelMsg(calls: const [ToolCall('read_sensor', {}), ToolCall('list_rules', {})]),
      text('done'),
    ]);
    await loop(llm).runTurn([], 'status?', confirm: confirm);
    expect(lastResults(llm).results.map((r) => r.name), ['read_sensor', 'list_rules']);
  });

  test('history trim keeps call/response pairs', () {
    final all = <AgentMsg>[];
    for (var i = 0; i < 15; i++) {
      all
        ..add(UserMsg('q$i'))
        ..add(ModelMsg(calls: const [ToolCall('read_sensor', {})]))
        ..add(ToolResultsMsg([const ToolResult('read_sensor', {'ok': true})]))
        ..add(ModelMsg(text: 'a$i'));
    }
    final trimmed = AgentLoop.trimHistory(all, 10);
    expect(trimmed.first, isA<UserMsg>());
    expect((trimmed.first as UserMsg).text, 'q5');
    expect(trimmed.whereType<UserMsg>().length, 10);
    for (var i = 0; i < trimmed.length; i++) {
      final m = trimmed[i];
      if (m is ModelMsg && m.calls.isNotEmpty) expect(trimmed[i + 1], isA<ToolResultsMsg>());
    }
  });

  test('prior history is sent, trimmed, before the new user message', () async {
    final prior = [for (var i = 0; i < 12; i++) ...[UserMsg('q$i'), ModelMsg(text: 'a$i')]];
    final llm = ScriptedLlm([text('ok')]);
    await AgentLoop(llm, tools, api, historyTurns: 3).runTurn(prior, 'new', confirm: confirm);
    final sent = llm.histories.single;
    expect(sent.whereType<UserMsg>().map((m) => m.text), ['q10', 'q11', 'new']);
  });
}
