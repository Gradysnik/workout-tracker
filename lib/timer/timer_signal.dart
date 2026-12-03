import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'timer_settings.dart';

/// Сигнал внутри открытого приложения: звук, вибрация и негаснущий экран,
/// чтобы отсчёт не проспал свой конец.
abstract class TimerSignal {
  Future<void> play(TimerSettings s);
  Future<void> keepScreenOn(bool on);
}

/// Платформы без звука и вибрации (веб-демо).
class NoopTimerSignal implements TimerSignal {
  const NoopTimerSignal();
  @override
  Future<void> play(TimerSettings s) async {}
  @override
  Future<void> keepScreenOn(bool on) async {}
}

final timerSignalProvider =
    Provider<TimerSignal>((_) => const NoopTimerSignal());
