import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../agent/agent_loop.dart';
import '../agent/agent_messages.dart';
import '../data/chat_entry.dart';
import '../data/local_store.dart';

enum ChatKind { user, assistant, tool }

class ChatItem {
  const ChatItem(this.kind, this.text);
  final ChatKind kind;
  final String text;
}

sealed class AgentUiEvent {
  const AgentUiEvent();
}

class MessageSent extends AgentUiEvent {
  const MessageSent(this.text);
  final String text;
}

class ConfirmAnswered extends AgentUiEvent {
  const ConfirmAnswered(this.yes);
  final bool yes;
}

class ChatState {
  const ChatState({this.items = const [], this.pendingConfirm, this.busy = false});

  final List<ChatItem> items;
  final ConfirmRequest? pendingConfirm;
  final bool busy;

  ChatState copyWith({List<ChatItem>? items, ConfirmRequest? Function()? pendingConfirm, bool? busy}) => ChatState(
        items: items ?? this.items,
        pendingConfirm: pendingConfirm != null ? pendingConfirm() : this.pendingConfirm,
        busy: busy ?? this.busy,
      );
}

class AgentBloc extends Bloc<AgentUiEvent, ChatState> {
  AgentBloc(this._loop, this._store, {ChatState? initial, this.onRulesChanged})
      : super(initial ?? ChatState(items: [for (final e in _store.chat()) ChatItem(_kind(e.role), e.text)])) {
    on<MessageSent>(_onSend);
    on<ConfirmAnswered>(_onAnswer);
  }

  final AgentLoop _loop;
  final LocalStore _store;
  final void Function()? onRulesChanged;
  final _history = <AgentMsg>[]; // model history for this app session
  Completer<bool>? _pending;

  static const _ruleTools = {'create_rule', 'delete_rule'};

  Future<void> _onSend(MessageSent e, Emitter<ChatState> emit) async {
    final text = e.text.trim();
    if (text.isEmpty || state.busy) return;
    emit(state.copyWith(items: [...state.items, ChatItem(ChatKind.user, text)], busy: true));
    await _persist(ChatKind.user, text);

    final result = await _loop.runTurn(
      _history,
      text,
      confirm: (req) {
        _pending = Completer<bool>();
        emit(state.copyWith(pendingConfirm: () => req));
        return _pending!.future;
      },
      onToolCall: (tool) {
        // The item keeps the raw tool name; the screen adds the label.
        emit(state.copyWith(items: [...state.items, ChatItem(ChatKind.tool, tool)]));
        unawaited(_persist(ChatKind.tool, tool));
      },
    );
    _history.addAll(result.newMessages);
    emit(state.copyWith(
      items: [...state.items, ChatItem(ChatKind.assistant, result.reply)],
      busy: false,
      pendingConfirm: () => null,
    ));
    await _persist(ChatKind.assistant, result.reply);
    if (result.toolsUsed.any(_ruleTools.contains)) onRulesChanged?.call();
  }

  void _onAnswer(ConfirmAnswered e, Emitter<ChatState> emit) {
    final p = _pending;
    _pending = null;
    emit(state.copyWith(pendingConfirm: () => null));
    if (p != null && !p.isCompleted) p.complete(e.yes);
  }

  Future<void> _persist(ChatKind k, String text) =>
      _store.appendChat(ChatEntry(role: k.name, text: text, at: DateTime.now()));

  static ChatKind _kind(String role) => ChatKind.values.firstWhere((k) => k.name == role, orElse: () => ChatKind.assistant);

  @override
  Future<void> close() {
    final p = _pending;
    if (p != null && !p.isCompleted) p.complete(false); // never leave a tool hanging
    return super.close();
  }
}
