import 'package:devicemate/chat/voice_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Engine implements SpeechEngine {
  _Engine({this.available = true});
  final bool available;
  void Function(String, bool)? onResult;
  bool listening = false;

  @override
  Future<bool> initialize() async => available;

  @override
  Future<void> listen(void Function(String words, bool isFinal) onResult) async {
    listening = true;
    this.onResult = onResult;
  }

  @override
  Future<void> stop() async => listening = false;
}

void main() {
  Future<(List<String>, List<String>)> pump(WidgetTester tester, _Engine engine) async {
    final finals = <String>[], partials = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: VoiceInput(engine: engine, onFinal: finals.add, onPartial: partials.add)),
    ));
    await tester.pump();
    return (finals, partials);
  }

  testWidgets('final result sends message', (tester) async {
    final engine = _Engine();
    final (finals, partials) = await pump(tester, engine);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(engine.listening, isTrue);
    engine.onResult!("what's the", false);
    engine.onResult!("what's the temperature", true);
    await tester.pump();
    expect(partials, ["what's the"]);
    expect(finals, ["what's the temperature"]);
  });

  testWidgets('empty final result sends nothing', (tester) async {
    final engine = _Engine();
    final (finals, _) = await pump(tester, engine);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    engine.onResult!('  ', true);
    await tester.pump();
    expect(finals, isEmpty);
  });

  testWidgets('unavailable disables mic', (tester) async {
    await pump(tester, _Engine(available: false));
    final button = tester.widget<IconButton>(find.byType(IconButton));
    expect(button.onPressed, isNull);
    expect(button.tooltip, 'Voice input unavailable');
  });
}
