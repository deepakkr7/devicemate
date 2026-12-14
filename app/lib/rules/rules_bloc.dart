import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../ble/device_api.dart';
import '../ble/device_exception.dart';
import '../ble/protocol.dart';
import '../data/local_store.dart';

sealed class RulesUiEvent {
  const RulesUiEvent();
}

class RulesRefreshed extends RulesUiEvent {
  const RulesRefreshed();
}

class RuleToggled extends RulesUiEvent {
  const RuleToggled(this.id, this.enabled);
  final int id;
  final bool enabled;
}

class RuleDeleted extends RulesUiEvent {
  const RuleDeleted(this.id);
  final int id;
}

class ErrorShown extends RulesUiEvent {
  const ErrorShown();
}

class RulesState {
  const RulesState({this.rules = const [], this.events = const [], this.connected = false, this.error});

  final List<Rule> rules;
  final List<DeviceEvent> events;
  final bool connected;
  final String? error;

  RulesState copyWith({List<Rule>? rules, List<DeviceEvent>? events, bool? connected, String? Function()? error}) =>
      RulesState(
        rules: rules ?? this.rules,
        events: events ?? this.events,
        connected: connected ?? this.connected,
        error: error != null ? error() : this.error,
      );
}

/// Spec §11, screen 3: rules (toggle, delete) and the event history. When the
/// phone is not connected it shows the last-known rules read-only.
class RulesBloc extends Bloc<RulesUiEvent, RulesState> {
  RulesBloc(this._api, this._store, {RulesState? initial, this.onRulesChanged})
      : super(initial ?? RulesState(connected: _api.isConnected)) {
    on<RulesRefreshed>((e, emit) => _refresh(emit));
    on<RuleToggled>((e, emit) => _change(emit, () async {
          final r = state.rules.firstWhere((r) => r.id == e.id);
          await _api.replaceRule(r.copyWith(enabled: e.enabled));
        }));
    on<RuleDeleted>((e, emit) => _change(emit, () => _api.deleteRule(e.id)));
    on<ErrorShown>((e, emit) => emit(state.copyWith(error: () => null)));
    _subs
      ..add(_api.linkState.listen((_) => add(const RulesRefreshed())))
      ..add(_api.liveEvents.listen((_) => add(const RulesRefreshed())));
  }

  final DeviceApi _api;
  final LocalStore _store;
  final void Function()? onRulesChanged;
  final _subs = <StreamSubscription<Object?>>[];

  Future<void> _refresh(Emitter<RulesState> emit) async {
    final connected = _api.isConnected;
    var rules = _store.cachedRules() ?? state.rules;
    if (connected) {
      try {
        rules = await _api.listRules();
      } on DeviceException {
        // fall back to the cached list
      }
    }
    emit(state.copyWith(rules: rules, events: _store.events(limit: 50), connected: connected));
  }

  Future<void> _change(Emitter<RulesState> emit, Future<void> Function() action) async {
    try {
      await action();
      onRulesChanged?.call();
    } on DeviceException catch (err) {
      emit(state.copyWith(error: () => err.reason));
    }
    await _refresh(emit);
  }

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}
