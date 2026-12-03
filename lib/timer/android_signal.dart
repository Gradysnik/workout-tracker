import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'timer_settings.dart';
import 'timer_signal.dart';

/// Канал к MainActivity: звук, вибрация и экран в открытом приложении.
const timerChannel = MethodChannel('workout_tracker/timer');

/// Уведомлений не больше двух: конец упражнения и конец отдыха после него.
const _alertIds = [1, 2];
const _icon = 'ic_stat_timer';

/// Каналы Android после создания не меняются, поэтому у каждого сочетания
/// настроек свой канал.
String channelIdFor(TimerSettings s) =>
    'timer_${s.sound ? s.tone.name : 'silent'}_'
    '${s.vibration ? 'vib' : 'novib'}';

/// Категория «будильник» намеренно не задана: с ней уведомление проходило бы
/// сквозь «Не беспокоить».
NotificationDetails detailsFor(TimerSettings s) => NotificationDetails(
      android: AndroidNotificationDetails(
        channelIdFor(s),
        'Таймер: ${s.sound ? s.tone.label : 'без звука'}'
            '${s.vibration ? ', вибрация' : ''}',
        importance: Importance.max,
        priority: Priority.max,
        playSound: s.sound,
        sound: s.sound ? RawResourceAndroidNotificationSound(s.tone.file) : null,
        enableVibration: s.vibration,
        timeoutAfter: const Duration(minutes: 1).inMilliseconds,
      ),
    );

class AndroidTimerSignal implements TimerSignal {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin
      .initialize(
          settings: const InitializationSettings(
              android: AndroidInitializationSettings(_icon)))
      .then<void>((_) {}, onError: (Object e) {
        _ready = null;
        throw e;
      });

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> play(TimerSettings s) => timerChannel.invokeMethod(
      'play', {'tone': s.sound ? s.tone.file : null, 'vibration': s.vibration});

  @override
  Future<void> keepScreenOn(bool on) =>
      timerChannel.invokeMethod('keepScreenOn', {'on': on});

  @override
  Future<bool> requestPermission() async {
    await _init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<bool> schedule(List<TimerAlert> alerts, TimerSettings s) async {
    await _init();
    if (!(await _android?.areNotificationsEnabled() ?? false)) return false;
    await cancelScheduled();
    for (final (i, alert) in alerts.take(_alertIds.length).indexed) {
      // Плагин не принимает прошедшее время.
      if (!alert.at.isAfter(DateTime.now())) continue;
      await _plugin.zonedSchedule(
        id: _alertIds[i],
        title: alert.title,
        scheduledDate: tz.TZDateTime.from(alert.at.toUtc(), tz.UTC),
        notificationDetails: detailsFor(s),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    }
    return true;
  }

  @override
  Future<void> cancelScheduled() async {
    await _init();
    for (final id in _alertIds) {
      await _plugin.cancel(id: id);
    }
  }
}
