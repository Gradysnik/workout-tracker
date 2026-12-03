import 'package:flutter/services.dart';

import 'timer_settings.dart';
import 'timer_signal.dart';

/// Канал к MainActivity: плагины ради двух вызовов не нужны.
const timerChannel = MethodChannel('workout_tracker/timer');

class AndroidTimerSignal implements TimerSignal {
  const AndroidTimerSignal();

  @override
  Future<void> play(TimerSettings s) => timerChannel.invokeMethod(
      'play', {'tone': s.sound ? s.tone.file : null, 'vibration': s.vibration});

  @override
  Future<void> keepScreenOn(bool on) =>
      timerChannel.invokeMethod('keepScreenOn', {'on': on});
}
