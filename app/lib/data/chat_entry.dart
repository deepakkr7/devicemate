/// One visible line of the chat transcript (what the user sees, not the raw
/// model history).
class ChatEntry {
  const ChatEntry({required this.role, required this.text, required this.at});

  factory ChatEntry.fromJson(Map<String, dynamic> j) => ChatEntry(
        role: j['role'] as String,
        text: j['text'] as String,
        at: DateTime.parse(j['at'] as String),
      );

  final String role; // 'user' | 'assistant' | 'tool'
  final String text;
  final DateTime at;

  Map<String, dynamic> toJson() => {'role': role, 'text': text, 'at': at.toIso8601String()};
}
