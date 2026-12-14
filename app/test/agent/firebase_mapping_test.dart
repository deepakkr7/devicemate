import 'dart:io';

import 'package:devicemate/agent/agent_messages.dart';
import 'package:devicemate/agent/firebase_llm_client.dart';
import 'package:devicemate/agent/system_prompt.dart';
import 'package:devicemate/agent/tool_registry.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_device_api.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late ToolRegistry reg;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_fb');
    store = await LocalStore.open(dir.path);
    reg = ToolRegistry(FakeDeviceApi(), store);
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  test('set_output declaration has enum state and optional duration', () {
    final j = toDeclaration(reg.byName('set_output')!).toJson();
    final params = j['parameters']! as Map<String, Object?>;
    final props = params['properties']! as Map<String, Object?>;
    expect((props['state']! as Map)['enum'], ['on', 'off']);
    expect((props['duration_s']! as Map)['type'], 'INTEGER');
    expect(params['required'], containsAll(['target', 'state']));
    expect(params['required'], isNot(contains('duration_s')));
  });

  test('tool results map to function responses with matching names and ids', () {
    final contents = toContents([
      const UserMsg('hi'),
      const ModelMsg(calls: [ToolCall('read_sensor', {}, id: 'c1')]),
      const ToolResultsMsg([ToolResult('read_sensor', {'ok': true}, id: 'c1')]),
    ]);
    expect(contents.map((c) => c.role), ['user', 'model', 'user']);
    final fr = contents[2].parts.single as FunctionResponse;
    expect(fr.name, 'read_sensor');
    expect(fr.id, 'c1');
    expect(fr.response, {'ok': true});
  });

  test('raw model content is sent back unchanged', () {
    final raw = Content.model([const FunctionCall('read_sensor', {}, id: 'x')]);
    final contents = toContents([ModelMsg(calls: const [ToolCall('read_sensor', {})], raw: raw)]);
    expect(identical(contents.single, raw), isTrue);
  });

  test('model content with two function calls becomes two tool calls', () {
    final m = fromContent(Content.model([
      const TextPart('checking'),
      const FunctionCall('read_sensor', {'metric': 't'}, id: 'a'),
      const FunctionCall('list_rules', {}, id: 'b'),
    ]));
    expect(m.calls.length, 2);
    expect(m.calls.first.args, {'metric': 't'});
    expect(m.calls.last.id, 'b');
    expect(m.text, 'checking');
    expect(m.raw, isNotNull);
  });

  test('system prompt states the honesty rules', () {
    expect(kSystemPrompt, contains('Only state values'));
    expect(kSystemPrompt, contains('disconnected'));
    expect(kSystemPrompt, contains('enforced on the device'));
  });
}
