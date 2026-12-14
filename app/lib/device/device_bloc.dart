import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../ble/ble_transport.dart';
import '../ble/device_api.dart';
import '../ble/device_exception.dart';
import '../ble/protocol.dart';

sealed class DeviceUiEvent {
  const DeviceUiEvent();
}

class ScanRequested extends DeviceUiEvent {
  const ScanRequested();
}

class DeviceChosen extends DeviceUiEvent {
  const DeviceChosen(this.id);
  final String id;
}

class DisconnectRequested extends DeviceUiEvent {
  const DisconnectRequested();
}

class AwayBannerDismissed extends DeviceUiEvent {
  const AwayBannerDismissed();
}

/// Rules were changed elsewhere (chat or Rules screen): refresh the count.
class RulesChanged extends DeviceUiEvent {
  const RulesChanged();
}

class _Link extends DeviceUiEvent {
  const _Link(this.state);
  final LinkState state;
}

class _ReadingArrived extends DeviceUiEvent {
  const _ReadingArrived(this.reading);
  final Reading reading;
}

class _Hits extends DeviceUiEvent {
  const _Hits(this.hits);
  final List<ScanHit> hits;
}

class DeviceState {
  const DeviceState({
    this.link = LinkState.disconnected,
    this.hits = const [],
    this.scanning = false,
    this.reading,
    this.activeRules = 0,
    this.awayEvents = 0,
    this.error,
  });

  final LinkState link;
  final List<ScanHit> hits;
  final bool scanning;
  final Reading? reading;
  final int activeRules;
  final int awayEvents;
  final String? error;

  DeviceState copyWith({
    LinkState? link,
    List<ScanHit>? hits,
    bool? scanning,
    Reading? Function()? reading,
    int? activeRules,
    int? awayEvents,
    String? Function()? error,
  }) =>
      DeviceState(
        link: link ?? this.link,
        hits: hits ?? this.hits,
        scanning: scanning ?? this.scanning,
        reading: reading != null ? reading() : this.reading,
        activeRules: activeRules ?? this.activeRules,
        awayEvents: awayEvents ?? this.awayEvents,
        error: error != null ? error() : this.error,
      );
}

class DeviceBloc extends Bloc<DeviceUiEvent, DeviceState> {
  DeviceBloc(this._api, this._transport, {DeviceState initial = const DeviceState()}) : super(initial) {
    on<ScanRequested>(_onScan);
    on<_Hits>((e, emit) => emit(state.copyWith(hits: e.hits)));
    on<DeviceChosen>(_onChosen);
    on<DisconnectRequested>((e, emit) => _api.disconnect());
    on<AwayBannerDismissed>((e, emit) => emit(state.copyWith(awayEvents: 0)));
    on<RulesChanged>((e, emit) => _refreshRules(emit));
    on<_Link>(_onLink);
    on<_ReadingArrived>((e, emit) => emit(state.copyWith(reading: () => e.reading)));
    _subs
      ..add(_api.linkState.listen((s) => add(_Link(s))))
      ..add(_api.readings.listen((r) => add(_ReadingArrived(r))));
  }

  final DeviceApi _api;
  final BleTransport _transport;
  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<List<ScanHit>>? _scan;

  Future<void> _onScan(ScanRequested e, Emitter<DeviceState> emit) async {
    await _scan?.cancel();
    emit(state.copyWith(scanning: true, hits: const [], error: () => null));
    _scan = _transport.scan().listen(
          (h) => add(_Hits(h)),
          onError: (Object err) => addError(err),
        );
    await Future<void>.delayed(const Duration(seconds: 8));
    emit(state.copyWith(scanning: false));
  }

  Future<void> _onChosen(DeviceChosen e, Emitter<DeviceState> emit) async {
    await _scan?.cancel();
    _scan = null;
    emit(state.copyWith(link: LinkState.connecting, scanning: false, error: () => null));
    try {
      final summary = await _api.connect(e.id);
      emit(state.copyWith(link: LinkState.connected, awayEvents: summary.awayEvents));
      await _refreshRules(emit);
    } on DeviceException catch (err) {
      emit(state.copyWith(link: LinkState.disconnected, error: () => err.reason));
    } on Object catch (err) {
      emit(state.copyWith(link: LinkState.disconnected, error: () => 'connect_failed: $err'));
    }
  }

  Future<void> _refreshRules(Emitter<DeviceState> emit) async {
    try {
      final rules = await _api.listRules();
      emit(state.copyWith(activeRules: rules.where((r) => r.enabled).length));
    } on DeviceException {
      // keep the last known count; the link state already says what is wrong
    }
  }

  void _onLink(_Link e, Emitter<DeviceState> emit) {
    if (e.state == LinkState.disconnected) {
      emit(state.copyWith(link: LinkState.disconnected, reading: () => null));
    } else if (e.state == LinkState.connected && state.link != LinkState.connected) {
      emit(state.copyWith(link: LinkState.connected));
    }
  }

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _scan?.cancel();
    return super.close();
  }
}
