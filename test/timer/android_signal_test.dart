import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/timer/android_signal.dart';
import 'package:workout_tracker/timer/timer_settings.dart';

void main() {
  test('свой канал на каждое сочетание звука, мелодии и вибрации', () {
    final ids = {
      for (final sound in [true, false])
        for (final vibration in [true, false])
          for (final tone in AlertTone.values)
            channelIdFor(TimerSettings(sound: sound, vibration: vibration, tone: tone)),
    };
    // 3 мелодии × 2 вибрации со звуком и 2 беззвучных.
    expect(ids, hasLength(8));
    expect(channelIdFor(const TimerSettings(sound: false)),
        channelIdFor(const TimerSettings(sound: false, tone: AlertTone.bell)));
  });

  test('уведомление не выдаёт себя за будильник: «Не беспокоить» действует', () {
    expect(detailsFor(const TimerSettings()).android!.category, isNull);
  });

  test('мелодии и значок лежат в ресурсах и защищены от сжатия', () {
    for (final tone in AlertTone.values) {
      expect(File('android/app/src/main/res/raw/${tone.file}.wav').existsSync(), isTrue);
    }
    expect(File('android/app/src/main/res/drawable/ic_stat_timer.xml').existsSync(), isTrue);
    final keep = File('android/app/src/main/res/raw/keep.xml').readAsStringSync();
    expect(keep, contains('@raw/*'));
    expect(keep, contains('@drawable/ic_stat_timer'));
  });
}
