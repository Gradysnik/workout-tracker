import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'timer_settings.dart';
import 'timer_signal.dart';

const _alarmId = 1, _previewId = 2;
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

/// Сигнал системным уведомлением: звучит и при погашенном экране.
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

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> schedule(DateTime at, String title, TimerSettings s) async {
    await _init();
    await _plugin.cancel(id: _alarmId);
    // Плагин не принимает прошедшее время (например, долго отвечали на запрос
    // разрешения).
    if (!at.isAfter(DateTime.now())) {
      await _plugin.show(
          id: _alarmId, title: title, notificationDetails: detailsFor(s));
      return;
    }
    await _plugin.zonedSchedule(
      id: _alarmId,
      title: title,
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      notificationDetails: detailsFor(s),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel() async {
    await _init();
    await _plugin.cancel(id: _alarmId);
  }

  @override
  Future<void> preview(TimerSettings s) async {
    await _init();
    await _plugin.cancel(id: _previewId);
    await _plugin.show(
        id: _previewId,
        title: 'Проверка сигнала',
        notificationDetails: detailsFor(s));
  }
}
