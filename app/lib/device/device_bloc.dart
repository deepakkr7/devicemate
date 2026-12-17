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

/// The user confirmed switching the fan from the Device screen.
class FanSetRequested extends DeviceUiEvent {
  const FanSetRequested(this.on);
  final bool on;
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
    this.fanBusy = false,
    this.fanError,
  });

  final LinkState link;
  final List<ScanHit> hits;
  final bool scanning;
  final Reading? reading;
  final int activeRules;
  final int awayEvents;
  final String? error;

  /// A fan command is in flight.
  final bool fanBusy;

  /// Why the last fan command failed, if it did.
  final String? fanError;

  DeviceState copyWith({
    LinkState? link,
    List<ScanHit>? hits,
    bool? scanning,
    Reading? Function()? reading,
    int? activeRules,
    int? awayEvents,
    String? Function()? error,
    bool? fanBusy,
    String? Function()? fanError,
  }) =>
      DeviceState(
        link: link ?? this.link,
        hits: hits ?? this.hits,
        scanning: scanning ?? this.scanning,
        reading: reading != null ? reading() : this.reading,
        activeRules: activeRules ?? this.activeRules,
        awayEvents: awayEvents ?? this.awayEvents,
        error: error != null ? error() : this.error,
        fanBusy: fanBusy ?? this.fanBusy,
        fanError: fanError != null ? fanError() : this.fanError,
      );
}

class DeviceBloc extends Bloc<DeviceUiEvent, DeviceState> {
  DeviceBloc(this._api, this._transport,
      {DeviceState initial = const DeviceState(), this._scanFor = const Duration(seconds: 8)})
      : super(initial) {
    on<ScanRequested>(_onScan);
    on<_Hits>((e, emit) => emit(state.copyWith(hits: e.hits)));
    on<DeviceChosen>(_onChosen);
    on<DisconnectRequested>((e, emit) => _api.disconnect());
    on<AwayBannerDismissed>((e, emit) => emit(state.copyWith(awayEvents: 0)));
    on<RulesChanged>((e, emit) => _refreshRules(emit));
    on<FanSetRequested>(_onFan);
    on<_Link>(_onLink);
    on<_ReadingArrived>((e, emit) => emit(state.copyWith(reading: () => e.reading)));
    _subs
      ..add(_api.linkState.listen((s) => add(_Link(s))))
      ..add(_api.readings.listen((r) => add(_ReadingArrived(r))));
  }

  final DeviceApi _api;
  final BleTransport _transport;
  final Duration _scanFor;
  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<List<ScanHit>>? _scan;

  Future<void> _onScan(ScanRequested e, Emitter<DeviceState> emit) async {
    await _scan?.cancel();
    emit(state.copyWith(scanning: true, hits: const [], error: () => null));
    final failed = Completer<bool>();
    final timer = Timer(_scanFor, () {
      if (!failed.isCompleted) failed.complete(false);
    });
    final scan = _transport.scan().listen(
          (h) => add(_Hits(h)),
          onError: (Object err) {
            if (!failed.isCompleted) failed.complete(true);
          },
        );
    _scan = scan;
    if (await failed.future) {
      timer.cancel();
      await scan.cancel();
      emit(state.copyWith(scanning: false, error: () => 'scan_failed'));
      return;
    }
    // Say so when nothing turned up, unless the user already picked a device.
    final nothing = state.hits.isEmpty && state.link == LinkState.disconnected;
    emit(state.copyWith(scanning: false, error: nothing ? () => 'none_found' : null));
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

  Future<void> _onFan(FanSetRequested e, Emitter<DeviceState> emit) async {
    if (state.fanBusy) return;
    emit(state.copyWith(fanBusy: true, fanError: () => null));
    try {
      await _api.setOutput(on: e.on);
      // The device acked the new state; show it now instead of waiting up to
      // 2 s for the next reading.
      final r = state.reading;
      emit(state.copyWith(
        fanBusy: false,
        reading: () => r == null ? null : Reading(t: r.t, h: r.h, ts: r.ts, fanOn: e.on, err: r.err),
      ));
    } on DeviceException catch (err) {
      emit(state.copyWith(fanBusy: false, fanError: () => err.reason));
    }
  }

  void _onLink(_Link e, Emitter<DeviceState> emit) {
    if (e.state == LinkState.disconnected) {
      emit(state.copyWith(link: LinkState.disconnected, reading: () => null, fanError: () => null));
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
