import 'dart:convert';

import 'package:hive_ce/hive.dart';

import '../ble/protocol.dart';
import 'chat_entry.dart';

/// Phone-side persistence: the event history (keyed by boot:seq), the chat
/// transcript, small flags, and the last-known rule list for offline display.
/// Values are stored as JSON strings.
class LocalStore {
  LocalStore._(this._events, this._chat, this._settings);

  static const _maxChat = 200;

  final Box<String> _events;
  final Box<String> _chat;
  final Box<String> _settings;

  static Future<LocalStore> open(String dirPath) async {
    Hive.init(dirPath);
    return LocalStore._(
      await Hive.openBox<String>('events'),
      await Hive.openBox<String>('chat'),
      await Hive.openBox<String>('settings'),
    );
  }

  Future<void> close() => Hive.close();

  /// Inserts or updates events; returns how many keys were not seen before.
  Future<int> upsertEvents(Iterable<DeviceEvent> evs) async {
    var fresh = 0;
    for (final e in evs) {
      if (!_events.containsKey(e.key)) fresh++;
      await _events.put(e.key, jsonEncode(e.toJson()));
    }
    return fresh;
  }

  /// Newest first by start time; events with unknown time (-1) last.
  List<DeviceEvent> events({DateTime? since, int? limit}) {
    final all = [
      for (final s in _events.values) DeviceEvent.fromJson(jsonDecode(s) as Map<String, dynamic>, boot: 0),
    ];
    final sinceS = since == null ? null : since.millisecondsSinceEpoch ~/ 1000;
    final filtered = sinceS == null ? all : all.where((e) => e.tsStart >= sinceS).toList();
    filtered.sort((a, b) {
      if (a.tsStart == -1 && b.tsStart != -1) return 1;
      if (b.tsStart == -1 && a.tsStart != -1) return -1;
      final byTime = b.tsStart.compareTo(a.tsStart);
      return byTime != 0 ? byTime : b.seq.compareTo(a.seq);
    });
    return limit == null ? filtered : filtered.take(limit).toList();
  }

  List<ChatEntry> chat() => [
        for (final s in _chat.values) ChatEntry.fromJson(jsonDecode(s) as Map<String, dynamic>),
      ];

  Future<void> appendChat(ChatEntry e) async {
    await _chat.add(jsonEncode(e.toJson()));
    final excess = _chat.length - _maxChat;
    if (excess > 0) await _chat.deleteAll(_chat.keys.take(excess).toList());
  }

  bool flag(String k) => _settings.get('flag:$k') == 'true';

  Future<void> setFlag(String k, bool v) => _settings.put('flag:$k', '$v');

  List<Rule>? cachedRules() {
    final s = _settings.get('rules_cache');
    if (s == null) return null;
    return [for (final r in jsonDecode(s) as List) Rule.fromJson(r as Map<String, dynamic>)];
  }

  Future<void> cacheRules(List<Rule> rules) =>
      _settings.put('rules_cache', jsonEncode([for (final r in rules) r.toJson()]));
}
