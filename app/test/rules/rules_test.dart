import 'dart:io';

import 'package:devicemate/ble/protocol.dart';
import 'package:devicemate/data/local_store.dart';
import 'package:devicemate/rules/rules_bloc.dart';
import 'package:devicemate/rules/rules_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/fake_device_api.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late FakeDeviceApi api;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dm_rules');
    store = await LocalStore.open(dir.path);
    api = FakeDeviceApi();
  });

  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  Future<void> until(bool Function() cond) async {
    for (var i = 0; i < 200 && !cond(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  group('bloc', () {
    test('refresh loads rules from device and events from store', () async {
      await store.upsertEvents([
        const DeviceEvent(boot: 1, seq: 1, ruleId: 2, metric: Metric.t, peak: 31, tsStart: 100, tsEnd: 160, ended: true),
      ]);
      final bloc = RulesBloc(api, store)..add(const RulesRefreshed());
      await until(() => bloc.state.rules.isNotEmpty);
      expect(bloc.state.rules.single.id, 2);
      expect(bloc.state.events.single.seq, 1);
      expect(bloc.state.connected, isTrue);
      await bloc.close();
    });

    test('disconnected uses cached rules', () async {
      await store.cacheRules(api.rules);
      api.connected = false;
      final bloc = RulesBloc(api, store)..add(const RulesRefreshed());
      await until(() => bloc.state.rules.isNotEmpty);
      expect(bloc.state.connected, isFalse);
      expect(bloc.state.rules.single.id, 2);
      await bloc.close();
    });

    test('toggle calls replaceRule with enabled false and notifies', () async {
      var changed = 0;
      final bloc = RulesBloc(api, store, onRulesChanged: () => changed++)..add(const RulesRefreshed());
      await until(() => bloc.state.rules.isNotEmpty);
      bloc.add(const RuleToggled(2, false));
      await until(() => changed > 0);
      expect(api.calls, contains('replaceRule(2,enabled:false)'));
      expect(bloc.state.rules.single.enabled, isFalse);
      await bloc.close();
    });

    test('device error is reported and list refreshed', () async {
      final bloc = RulesBloc(api, store)..add(const RulesRefreshed());
      await until(() => bloc.state.rules.isNotEmpty);
      bloc.add(const RuleDeleted(9));
      await until(() => bloc.state.error != null);
      expect(bloc.state.error, 'not_found');
      expect(bloc.state.rules.single.id, 2);
      await bloc.close();
    });

    test('live events refresh the history', () async {
      final bloc = RulesBloc(api, store)..add(const RulesRefreshed());
      await until(() => bloc.state.rules.isNotEmpty);
      const e = DeviceEvent(boot: 1, seq: 7, ruleId: 2, metric: Metric.t, peak: 32, tsStart: 500, tsEnd: -1, ended: false);
      await store.upsertEvents([e]);
      api.eventsCtl.add(e);
      await until(() => bloc.state.events.isNotEmpty);
      expect(bloc.state.events.single.seq, 7);
      await bloc.close();
    });
  });

  group('screen', () {
    Future<void> pump(WidgetTester tester, RulesState s) => tester.pumpWidget(MaterialApp(
          home: BlocProvider<RulesBloc>(
            create: (_) => RulesBloc(api, store, initial: s),
            child: const RulesScreen(),
          ),
        ));

    const rule = Rule(id: 2, metric: Metric.t, op: RuleOp.gt, value: 30, enabled: true);

    testWidgets('disconnected shows paused banner and disables controls', (tester) async {
      await pump(tester, const RulesState(rules: [rule], connected: false));
      expect(find.text('Phone notifications paused — device still watching'), findsOneWidget);
      expect(find.text('Temperature > 30 °C'), findsOneWidget);
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.onChanged, isNull);
    });

    testWidgets('connected has no paused banner and live switch', (tester) async {
      await pump(tester, const RulesState(rules: [rule], connected: true));
      expect(find.textContaining('paused'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNotNull);
    });

    testWidgets('unknown time and ongoing events', (tester) async {
      await pump(
        tester,
        const RulesState(connected: true, events: [
          DeviceEvent(boot: 1, seq: 1, ruleId: 2, metric: Metric.t, peak: 31.2, tsStart: -1, tsEnd: -1, ended: true),
          DeviceEvent(boot: 1, seq: 2, ruleId: 2, metric: Metric.h, peak: 35, tsStart: 1765700000, tsEnd: -1, ended: false),
        ]),
      );
      expect(find.textContaining('time unknown'), findsOneWidget);
      expect(find.textContaining('ongoing'), findsOneWidget);
      expect(find.textContaining('31.2 °C'), findsOneWidget);
    });

    testWidgets('empty states', (tester) async {
      await pump(tester, const RulesState(connected: true));
      expect(find.textContaining('No rules yet'), findsOneWidget);
      expect(find.textContaining('No alerts yet'), findsOneWidget);
    });
  });
}
