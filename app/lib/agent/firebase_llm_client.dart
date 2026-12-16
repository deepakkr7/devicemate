import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';

import 'agent_messages.dart';
import 'llm_client.dart';
import 'system_prompt.dart';
import 'tool_spec.dart';

/// Stable (non-preview) Flash model on the Gemini Developer API. This is the
/// stable Flash id the firebase_ai 5.3 example uses; check the Firebase AI
/// Logic model list before a release and change only this line.
const kGeminiModel = 'gemini-3.5-flash-lite';

/// [LlmClient] on Firebase AI Logic (Gemini Developer API, Spark plan).
/// No API key in the app: requests go through Firebase and are protected by
/// App Check (see firebase_setup.dart).
class FirebaseLlmClient implements LlmClient {
  FirebaseLlmClient(List<ToolSpec> tools)
      : _model = FirebaseAI.googleAI().generativeModel(
          model: kGeminiModel,
          tools: [Tool.functionDeclarations([for (final t in tools) toDeclaration(t)])],
          systemInstruction: Content.system(kSystemPrompt),
        );

  final GenerativeModel _model;

  @override
  Future<ModelMsg> generate(List<AgentMsg> history) async {
    final GenerateContentResponse res;
    try {
      res = await _model.generateContent(toContents(history));
    } on Object catch (e) {
      // Rate limits (429), network errors, App Check failures, blocked
      // prompts: the UI shows one honest "unavailable" message for all, and
      // the real cause goes to the log so it can be diagnosed.
      debugPrint('Gemini request failed: $e');
      throw LlmUnavailable(e.toString());
    }
    final candidates = res.candidates;
    if (candidates.isEmpty) throw const LlmUnavailable('no candidates');
    return fromContent(candidates.first.content);
  }
}

FunctionDeclaration toDeclaration(ToolSpec t) => FunctionDeclaration(
      t.name,
      t.description,
      parameters: {for (final e in t.params.entries) e.key: _schema(e.value)},
      optionalParameters: [
        for (final e in t.params.entries)
          if (!e.value.required) e.key,
      ],
    );

Schema _schema(ParamSpec p) {
  final values = p.enumValues;
  if (values != null) return Schema.enumString(enumValues: values, description: p.description);
  return switch (p.type) {
    'integer' => Schema.integer(description: p.description),
    'number' => Schema.number(description: p.description),
    _ => Schema.string(description: p.description),
  };
}

List<Content> toContents(List<AgentMsg> history) => [
      for (final m in history)
        switch (m) {
          UserMsg(:final text) => Content.text(text),
          ModelMsg(:final raw) when raw is Content => raw,
          ModelMsg(:final text, :final calls) => Content.model([
              if (text != null && text.isNotEmpty) TextPart(text),
              for (final c in calls) FunctionCall(c.name, c.args, id: c.id),
            ]),
          ToolResultsMsg(:final results) => Content.functionResponses([
              for (final r in results) FunctionResponse(r.name, r.result, id: r.id),
            ]),
        },
    ];

ModelMsg fromContent(Content c) {
  final text = c.parts.whereType<TextPart>().map((p) => p.text).join();
  return ModelMsg(
    text: text.isEmpty ? null : text,
    calls: [
      for (final f in c.parts.whereType<FunctionCall>()) ToolCall(f.name, f.args, id: f.id),
    ],
    raw: c,
  );
}
