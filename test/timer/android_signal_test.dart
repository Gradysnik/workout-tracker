import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/timer/android_signal.dart';
import 'package:workout_tracker/timer/timer_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('сигнал и экран передаются в Android', () async {
    final calls = <(String, Object?)>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(timerChannel, (call) async {
      calls.add((call.method, call.arguments));
      return null;
    });
    const signal = AndroidTimerSignal();
    await signal.play(const TimerSettings(tone: AlertTone.double_));
    await signal.play(const TimerSettings(sound: false, vibration: false));
    await signal.keepScreenOn(true);
    expect(calls.map((c) => c.$1), ['play', 'play', 'keepScreenOn']);
    expect(calls[0].$2, {'tone': 'double_beep', 'vibration': true});
    expect(calls[1].$2, {'tone': null, 'vibration': false});
    expect(calls[2].$2, {'on': true});
  });

  test('каждая мелодия лежит в ресурсах и известна Android', () {
    final activity = File(
            'android/app/src/main/kotlin/com/gradysnik/workout_tracker/MainActivity.kt')
        .readAsStringSync();
    expect(activity, contains(timerChannel.name));
    for (final tone in AlertTone.values) {
      expect(File('android/app/src/main/res/raw/${tone.file}.wav').existsSync(), isTrue);
      expect(activity, contains('"${tone.file}" -> R.raw.${tone.file}'));
    }
  });

  test('уведомлений в приложении не осталось', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final gone in ['POST_NOTIFICATIONS', 'EXACT_ALARM', 'flutterlocalnotifications']) {
      expect(manifest, isNot(contains(gone)));
    }
    expect(manifest, contains('android.permission.VIBRATE'));
    expect(File('pubspec.yaml').readAsStringSync(),
        isNot(contains('flutter_local_notifications')));
  });
}
