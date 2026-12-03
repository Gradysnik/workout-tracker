import 'package:flutter/widgets.dart';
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
  void start(int seconds) => timer()
      .start(TimerKind.rest, owner: 'x', total: Duration(seconds: seconds));

  testWidgets('по окончании — один сигнал, экран отпускается', (t) async {
    setUpContainer(t);
    start(10);
    await t.pump();
    expect(signal.screenOn, isTrue);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(c.read(timerProvider), isNull);
    expect(signal.plays, ['play beep vib']);
    expect(signal.screenOn, isFalse);
    c.dispose();
  });

  testWidgets('новый таймер заменяет прежний, +30 с переносит сигнал', (t) async {
    setUpContainer(t);
    start(60);
    start(90);
    timer().extend(const Duration(seconds: 30));
    expect(c.read(timerProvider)!.total, const Duration(seconds: 120));
    await t.pump(const Duration(seconds: 119));
    expect(signal.plays, isEmpty);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(signal.plays, hasLength(1));
    c.dispose();
  });

  testWidgets('стоп возвращает прошедшее время и не сигналит', (t) async {
    setUpContainer(t);
    start(60);
    await t.pump(const Duration(seconds: 25));
    expect(timer().stop(), const Duration(seconds: 25));
    await t.pump(const Duration(minutes: 2));
    expect(c.read(timerProvider), isNull);
    expect(signal.plays, isEmpty);
    expect(signal.screenOn, isFalse);
    c.dispose();
  });

  testWidgets('давно прошедший отсчёт после сна приложения не сигналит', (t) async {
    setUpContainer(t);
    var late = Duration.zero;
    final other = ProviderContainer(overrides: [
      metaStoreProvider.overrideWithValue(MemoryMetaStore()),
      timerSignalProvider.overrideWithValue(signal),
      timerClockProvider.overrideWithValue(() => t.binding.clock.now().add(late)),
    ]);
    other.read(timerProvider.notifier)
        .start(TimerKind.rest, owner: 'x', total: const Duration(seconds: 10));
    late = const Duration(minutes: 5);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(signal.plays, isEmpty);
    other.dispose();
    c.dispose();
  });

  testWidgets('сломанный сигнал не мешает отсчёту', (t) async {
    setUpContainer(t);
    signal.broken = true;
    start(10);
    expect(c.read(timerProvider), isNotNull);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(c.read(timerProvider), isNull);
    c.dispose();
  });

  Future<void> lifecycle(WidgetTester t, List<AppLifecycleState> states) async {
    for (final s in states) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  Future<void> hide(WidgetTester t) => lifecycle(t,
      [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
  Future<void> show(WidgetTester t) => lifecycle(t,
      [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);

  testWidgets('на экране уведомлений нет, при погашенном — на момент окончания', (t) async {
    setUpContainer(t);
    final begin = t.binding.clock.now();
    start(60);
    await t.pump();
    expect(signal.alerts, isEmpty);
    await hide(t);
    expect(signal.alerts.map((a) => (a.at, a.title)),
        [(begin.add(const Duration(seconds: 60)), 'Отдых окончен')]);
    await show(t);
    expect(signal.alerts, isEmpty);
    await t.pump(const Duration(seconds: 61));
    await t.pump();
    expect(signal.plays, hasLength(1));
    c.dispose();
  });

  testWidgets('прозвучавшее уведомление не повторяется звуком в приложении', (t) async {
    setUpContainer(t);
    start(10);
    await hide(t);
    await t.pump(const Duration(seconds: 12));
    await show(t);
    expect(c.read(timerProvider), isNull);
    expect(signal.plays, isEmpty);
    c.dispose();
  });

  testWidgets('без разрешения в фоне остаётся звук приложения', (t) async {
    setUpContainer(t);
    signal.permission = false;
    start(10);
    await hide(t);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(signal.plays, hasLength(1));
    await show(t);
    c.dispose();
  });

  testWidgets('шторка уведомлений и пауза ничего не планируют', (t) async {
    setUpContainer(t);
    start(60);
    await lifecycle(t, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(signal.alerts, isEmpty);
    timer().pause();
    await hide(t);
    expect(signal.alerts, isEmpty);
    await show(t);
    timer().stop();
    c.dispose();
  });

  testWidgets('быстрый возврат не оставляет запланированного уведомления', (t) async {
    setUpContainer(t);
    start(60);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden,
        AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect(signal.alerts, isEmpty);
    timer().stop();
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
