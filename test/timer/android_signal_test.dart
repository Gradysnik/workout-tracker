import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/timer/android_signal.dart';
import 'package:workout_tracker/timer/timer_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('звук, вибрация и экран передаются в MainActivity', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(timerChannel, (call) async {
      calls.add(call);
      return null;
    });
    final signal = AndroidTimerSignal();
    await signal.play(const TimerSettings(tone: AlertTone.double_));
    await signal.play(const TimerSettings(sound: false, vibration: false));
    await signal.keepScreenOn(true);
    expect(calls.map((c) => c.method), ['play', 'play', 'keepScreenOn']);
    expect(calls[0].arguments, {'tone': 'double_beep', 'vibration': true});
    expect(calls[1].arguments, {'tone': null, 'vibration': false});
    expect(calls[2].arguments, {'on': true});
  });

  test('свой канал уведомлений на каждое сочетание звука, мелодии и вибрации', () {
    final ids = {
      for (final sound in [true, false])
        for (final vibration in [true, false])
          for (final tone in AlertTone.values)
            channelIdFor(TimerSettings(sound: sound, vibration: vibration, tone: tone)),
    };
    expect(ids, hasLength(8));
  });

  test('уведомление не выдаёт себя за будильник: «Не беспокоить» действует', () {
    final AndroidNotificationDetails android = detailsFor(const TimerSettings()).android!;
    expect(android.category, isNull);
  });

  test('мелодии и значок есть в ресурсах, известны Android и не сжимаются', () {
    final activity = File(
            'android/app/src/main/kotlin/com/gradysnik/workout_tracker/MainActivity.kt')
        .readAsStringSync();
    for (final tone in AlertTone.values) {
      expect(File('android/app/src/main/res/raw/${tone.file}.wav').existsSync(), isTrue);
      expect(activity, contains('"${tone.file}" -> R.raw.${tone.file}'));
    }
    expect(File('android/app/src/main/res/drawable/ic_stat_timer.xml').existsSync(), isTrue);
    final keep = File('android/app/src/main/res/raw/keep.xml').readAsStringSync();
    expect(keep, contains('@raw/*'));
    expect(keep, contains('@drawable/ic_stat_timer'));
  });
}
