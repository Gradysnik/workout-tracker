import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'timer_settings.dart';

/// Уведомление на случай, если к этому моменту приложения не будет на экране.
class TimerAlert {
  const TimerAlert(this.at, this.title);
  final DateTime at;
  final String title;
}

/// Сигнал таймера. Пока приложение на экране — звук, вибрация и негаснущий
/// экран; когда экран погашен или приложение свёрнуто — системные уведомления.
abstract class TimerSignal {
  Future<void> play(TimerSettings s);
  Future<void> keepScreenOn(bool on);

  /// false — уведомлений не будет.
  Future<bool> requestPermission();

  /// Заменяет запланированные уведомления. false — показать их нельзя.
  Future<bool> schedule(List<TimerAlert> alerts, TimerSettings s);

  /// Отменяет запланированные и убирает уже показанные.
  Future<void> cancelScheduled();
}

/// Платформы без сигнала (веб-демо).
class NoopTimerSignal implements TimerSignal {
  const NoopTimerSignal();
  @override
  Future<void> play(TimerSettings s) async {}
  @override
  Future<void> keepScreenOn(bool on) async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool> schedule(List<TimerAlert> alerts, TimerSettings s) async => false;
  @override
  Future<void> cancelScheduled() async {}
}

final timerSignalProvider =
    Provider<TimerSignal>((_) => const NoopTimerSignal());
