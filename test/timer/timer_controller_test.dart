import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/data/memory_stores.dart';
import 'package:workout_tracker/providers.dart';
import 'package:workout_tracker/timer/timer_controller.dart';
import 'package:workout_tracker/timer/timer_settings.dart';
import 'package:workout_tracker/timer/timer_signal.dart';

import '../ui/harness.dart';

void main() {
  late FakeTimerSignal signal;
  late ProviderContainer c;

  void setUpContainer(WidgetTester t) {
    signal = FakeTimerSignal();
    c = ProviderContainer(overrides: [
      metaStoreProvider.overrideWithValue(MemoryMetaStore()),
      timerSignalProvider.overrideWithValue(signal),
      timerClockProvider.overrideWithValue(() => t.binding.clock.now()),
    ]);
  }

  TimerController timer() => c.read(timerProvider.notifier);
  Future<bool> start(int seconds) => timer().start(TimerKind.rest,
      owner: 'x', total: Duration(seconds: seconds), title: 'Отдых окончен');

  testWidgets('новый таймер заменяет прежний, +30 с переносит сигнал', (t) async {
    setUpContainer(t);
    final begin = t.binding.clock.now();
    expect(await start(60), isTrue);
    expect(signal.scheduledAt, begin.add(const Duration(seconds: 60)));
    await start(90);
    expect(signal.calls.where((x) => x == 'cancel'), hasLength(1));
    await timer().extend(const Duration(seconds: 30));
    expect(signal.scheduledAt, begin.add(const Duration(seconds: 120)));
    expect(c.read(timerProvider)!.total, const Duration(seconds: 120));
    timer().stop();
    c.dispose();
  });

  testWidgets('стоп возвращает прошедшее время и отменяет сигнал', (t) async {
    setUpContainer(t);
    await start(60);
    await t.pump(const Duration(seconds: 25));
    expect(timer().stop(), const Duration(seconds: 25));
    await t.pump();
    expect(c.read(timerProvider), isNull);
    expect(signal.calls.last, 'cancel');
    c.dispose();
  });

  testWidgets('по окончании состояние пустеет, сигнал не отменяется', (t) async {
    setUpContainer(t);
    await start(10);
    await t.pump(const Duration(seconds: 11));
    expect(c.read(timerProvider), isNull);
    expect(signal.calls, isNot(contains('cancel')));
    c.dispose();
  });

  testWidgets('сломанный сигнал не мешает отсчёту', (t) async {
    setUpContainer(t);
    signal.broken = true;
    expect(await start(10), isFalse);
    expect(c.read(timerProvider), isNotNull);
    timer().stop();
    await t.pump();
    c.dispose();
  });

  testWidgets('стоп во время запроса разрешения не оставляет сигнала', (t) async {
    setUpContainer(t);
    final pending = start(60);
    timer().stop();
    await pending;
    await t.pump();
    expect(signal.scheduledAt, isNull);
    c.dispose();
  });

  test('настройки: значения по умолчанию, сохранение и испорченные данные', () async {
    final meta = MemoryMetaStore();
    var s = await TimerSettings.load(meta);
    expect((s.restEnabled, s.restSeconds, s.sound, s.vibration, s.tone),
        (false, 180, true, true, AlertTone.beep));
    await s.copyWith(restEnabled: true, restSeconds: 90, tone: AlertTone.double_).save(meta);
    s = await TimerSettings.load(meta);
    expect((s.restEnabled, s.restSeconds, s.tone), (true, 90, AlertTone.double_));
    for (final bad in ['мусор', '[]', '{"restSeconds":"x","tone":"нет","restEnabled":1}', '{"restSeconds":-5}']) {
      await meta.set(TimerSettings.metaKey, bad);
      s = await TimerSettings.load(meta);
      expect((s.restEnabled, s.restSeconds, s.tone), (false, 180, AlertTone.beep), reason: bad);
    }
  });
}
