import 'dart:io';

import 'package:devicemate/agent/agent_loop.dart';
import 'package:devicemate/agent/tool_registry.dart';
import 'package:devicemate/chat/agent_bloc.dart';
import 'package:devicemate/chat/chat_screen.dart';
import 'package:devicemate/chat/tool_labels.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/fake_device_api.dart';
import '../fakes/scripted_llm.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late FakeDeviceApi api;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_chat');
    store = await LocalStore.open(dir.path);
    api = FakeDeviceApi();
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  AgentBloc blocWith(ScriptedLlm llm, {void Function()? onRulesChanged}) =>
      AgentBloc(AgentLoop(llm, ToolRegistry(api, store), api), store, onRulesChanged: onRulesChanged);

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  /// Waits (up to 2 s) for a condition; Hive writes are real disk I/O.
  Future<void> until(bool Function() cond) async {
    for (var i = 0; i < 200 && !cond(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  group('bloc', () {
    test('confirm flow', () async {
      final bloc = blocWith(ScriptedLlm([
        call('set_output', {'target': 'fan', 'state': 'on', 'duration_s': 10}),
        text('Fan on for 10 s.'),
      ]));
      bloc.add(const MessageSent('turn on the fan for 10 seconds'));
      await until(() => bloc.state.pendingConfirm != null);
      expect(bloc.state.pendingConfirm!.text, 'Turn ON fan for 10 seconds?');
      expect(bloc.state.busy, isTrue);
      bloc.add(const ConfirmAnswered(true));
      await until(() => !bloc.state.busy);
      expect(bloc.state.pendingConfirm, isNull);
      expect(bloc.state.busy, isFalse);
      expect(bloc.state.items.map((i) => i.text), ['turn on the fan for 10 seconds', 'set_output', 'Fan on for 10 s.']);
      expect(api.calls, contains('setOutput(on:true,durationS:10)'));
      await bloc.close();
    });

    test('busy blocks second send', () async {
      final bloc = blocWith(ScriptedLlm([call('set_output', {'target': 'fan', 'state': 'off'}), text('ok')]));
      bloc.add(const MessageSent('fan off'));
      await until(() => bloc.state.pendingConfirm != null);
      bloc.add(const MessageSent('again'));
      await settle();
      expect(bloc.state.items.where((i) => i.kind == ChatKind.user).length, 1);
      bloc.add(const ConfirmAnswered(false));
      await until(() => !bloc.state.busy);
      await bloc.close();
    });

    test('chat persisted and restored', () async {
      final bloc = blocWith(ScriptedLlm([text('Hello!')]));
      bloc.add(const MessageSent('hi'));
      await until(() => !bloc.state.busy && bloc.state.items.length == 2);
      await settle();
      await bloc.close();
      expect(store.chat().map((e) => e.text), ['hi', 'Hello!']);
      final again = blocWith(ScriptedLlm([text('x')]));
      expect(again.state.items.map((i) => i.text), ['hi', 'Hello!']);
      await again.close();
    });

    test('rule tools notify the device screen', () async {
      var changed = 0;
      final bloc = blocWith(
        ScriptedLlm([call('create_rule', {'metric': 't', 'op': '>', 'value': 30}), text('Done.')]),
        onRulesChanged: () => changed++,
      );
      bloc.add(const MessageSent('alert me above 30'));
      await until(() => bloc.state.pendingConfirm != null);
      bloc.add(const ConfirmAnswered(true));
      await until(() => changed > 0);
      expect(changed, 1);
      await bloc.close();
    });

    test('blank message is ignored', () async {
      final bloc = blocWith(ScriptedLlm([text('x')]));
      bloc.add(const MessageSent('   '));
      await settle();
      expect(bloc.state.items, isEmpty);
      await bloc.close();
    });
  });

  group('screen', () {
    Future<_StaticAgentBloc> pump(WidgetTester tester, ChatState state) async {
      final bloc = _StaticAgentBloc(state, AgentLoop(ScriptedLlm([text('x')]), ToolRegistry(api, store), api), store);
      await tester.pumpWidget(MaterialApp(
        home: BlocProvider<AgentBloc>.value(value: bloc, child: const ChatScreen()),
      ));
      return bloc;
    }

    testWidgets('confirm card shows the question and buttons', (tester) async {
      final bloc = await pump(
        tester,
        const ChatState(busy: true, pendingConfirm: ConfirmRequest(tool: 'set_output', text: 'Turn ON fan for 10 seconds?')),
      );
      expect(find.text('Turn ON fan for 10 seconds?'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(bloc.answers, [false]);
    });

    testWidgets('tool chips and messages render; input disabled while busy', (tester) async {
      await pump(
        tester,
        const ChatState(busy: true, items: [
          ChatItem(ChatKind.user, "what's the temperature?"),
          ChatItem(ChatKind.tool, 'read_sensor'),
        ]),
      );
      expect(find.text('🌡️ Read the sensor · read_sensor', findRichText: true), findsOneWidget);
      expect(find.text("what's the temperature?"), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.enabled, isFalse);
    });

    testWidgets('chips saved by older versions ("🔧 name") get the same label', (tester) async {
      await pump(tester, const ChatState(items: [ChatItem(ChatKind.tool, '🔧 set_output')]));
      expect(find.text('💡 Switched an output · set_output', findRichText: true), findsOneWidget);
    });
  });

  group('tool labels', () {
    test('every registry tool has its own plain label', () {
      final names = ToolRegistry(api, store).all.map((t) => t.name).toList();
      expect(names, hasLength(7));
      for (final n in names) {
        expect(toolLabel(n), isNot(toolLabel('no_such_tool')), reason: n);
      }
      expect(names.map(toolLabel).toSet(), hasLength(7));
    });

    test('unknown tools fall back to a generic label', () {
      expect(toolLabel('no_such_tool'), '🔧 Used a tool');
    });
  });
}

class _StaticAgentBloc extends AgentBloc {
  _StaticAgentBloc(ChatState s, super.loop, super.store) : super(initial: s);
  final answers = <bool>[];

  @override
  void add(AgentUiEvent event) {
    if (event is ConfirmAnswered) answers.add(event.yes);
  }
}
