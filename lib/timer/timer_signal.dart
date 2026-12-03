import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'timer_settings.dart';

/// Сигнал об окончании таймера, который сработает и без открытого приложения.
abstract class TimerSignal {
  /// false — сигнала в фоне не будет.
  Future<bool> requestPermission();

  /// Заменяет ранее запланированный сигнал.
  Future<void> schedule(DateTime at, String title, TimerSettings s);
  Future<void> cancel();

  /// Подаёт сигнал сразу — для проверки в настройках.
  Future<void> preview(TimerSettings s);
}

/// Платформы без фонового сигнала (веб-демо).
class NoopTimerSignal implements TimerSignal {
  const NoopTimerSignal();
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> schedule(DateTime at, String title, TimerSettings s) async {}
  @override
  Future<void> cancel() async {}
  @override
  Future<void> preview(TimerSettings s) async {}
}

final timerSignalProvider =
    Provider<TimerSignal>((_) => const NoopTimerSignal());
