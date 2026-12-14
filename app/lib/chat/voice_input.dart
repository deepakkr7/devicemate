import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Thin seam over speech_to_text so the mic button can be tested.
abstract interface class SpeechEngine {
  Future<bool> initialize();
  Future<void> listen(void Function(String words, bool isFinal) onResult);
  Future<void> stop();
}

class SttSpeechEngine implements SpeechEngine {
  final _stt = SpeechToText();

  @override
  Future<bool> initialize() async {
    try {
      return await _stt.initialize();
    } on Object {
      return false; // no permission or no recognizer on this phone
    }
  }

  @override
  Future<void> listen(void Function(String words, bool isFinal) onResult) =>
      _stt.listen(onResult: (r) => onResult(r.recognizedWords, r.finalResult));

  @override
  Future<void> stop() => _stt.stop();
}

/// Mic button: partial words fill the text field, a final non-empty result
/// is sent as a message.
class VoiceInput extends StatefulWidget {
  const VoiceInput({super.key, required this.engine, required this.onFinal, required this.onPartial});

  final SpeechEngine engine;
  final void Function(String) onFinal;
  final void Function(String) onPartial;

  @override
  State<VoiceInput> createState() => _VoiceInputState();
}

class _VoiceInputState extends State<VoiceInput> {
  bool _available = false;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    widget.engine.initialize().then((ok) {
      if (mounted) setState(() => _available = ok);
    });
  }

  Future<void> _toggle() async {
    if (_listening) {
      await widget.engine.stop();
      setState(() => _listening = false);
      return;
    }
    setState(() => _listening = true);
    await widget.engine.listen((words, isFinal) {
      if (!mounted) return;
      if (!isFinal) {
        widget.onPartial(words);
        return;
      }
      setState(() => _listening = false);
      if (words.trim().isNotEmpty) widget.onFinal(words.trim());
    });
  }

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: _available ? _toggle : null,
        tooltip: _available ? (_listening ? 'Stop listening' : 'Voice input') : 'Voice input unavailable',
        icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _listening ? Colors.red : null),
      );
}
