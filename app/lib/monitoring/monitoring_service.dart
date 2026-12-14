import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../ble/ble_transport.dart';
import '../ble/device_api.dart';
import 'alert_notifier.dart';

/// Keeps the app process alive while connected (a "connectedDevice"
/// foreground service with a persistent notification) and turns live device
/// events into alert notifications. Rules do not depend on this: they run on
/// the device.
class MonitoringService {
  MonitoringService(this._api, this._notifier);

  final DeviceApi _api;
  final AlertNotifier _notifier;
  final _subs = <StreamSubscription<Object?>>[];

  void start() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'monitoring',
        channelName: 'Monitoring',
        channelDescription: 'Shown while DeviceMate is connected to your device',
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(eventAction: ForegroundTaskEventAction.nothing()),
    );
    _subs
      ..add(_api.linkState.listen(_onLink))
      ..add(_api.liveEvents.listen((e) => _notifier.onLiveEvent(e)));
  }

  Future<void> _onLink(LinkState s) async {
    try {
      if (s == LinkState.connected) {
        await FlutterForegroundTask.startService(
          serviceTypes: [ForegroundServiceTypes.connectedDevice],
          notificationTitle: 'DeviceMate is monitoring',
          notificationText: 'Connected to your device. Rules also run on the device itself.',
          callback: startMonitoringCallback,
        );
      } else if (s == LinkState.disconnected) {
        await FlutterForegroundTask.stopService();
      }
    } on Object catch (e) {
      debugPrint('foreground service: $e');
    }
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
  }
}

/// Entry point for the foreground task isolate. It does no work: the BLE
/// link lives in the main isolate; the service only keeps the process alive.
@pragma('vm:entry-point')
void startMonitoringCallback() => FlutterForegroundTask.setTaskHandler(_KeepAlive());

class _KeepAlive extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

/// [NotificationSink] on flutter_local_notifications.
class LocalNotificationSink implements NotificationSink {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  @override
  Future<void> show(int id, String title, String body) async {
    if (!_ready) return;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'alerts',
          'Alerts',
          channelDescription: 'Rule alerts from your DeviceMate',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
