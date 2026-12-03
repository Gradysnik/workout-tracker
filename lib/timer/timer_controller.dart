import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'timed_set.dart';
import 'timer_settings.dart';
import 'timer_signal.dart';

enum TimerKind { rest, exercise }

const _staleAfter = Duration(minutes: 1);

class ActiveTimer {
  const ActiveTimer({
    required this.kind,
    required this.owner,
    required this.total,
    required this.endsAt,
    this.paused,
    this.job,
  });
  final TimerKind kind;

  /// Кому принадлежит отсчёт: «дата|упражнение».
  final String owner;
  final Duration total;

  /// Момент окончания; на паузе не действует.
  final DateTime endsAt;

  /// Остаток, замороженный паузой; null — отсчёт идёт.
  final Duration? paused;

  /// Подход, который запишется по окончании отсчёта упражнения.
  final TimedSet? job;

  Duration remaining(DateTime now) {
    if (paused != null) return paused!;
    final left = endsAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  ActiveTimer copyWith(
          {Duration? total,
          DateTime? endsAt,
          Duration? Function()? paused,
          TimedSet? job}) =>
      ActiveTimer(
        kind: kind,
        owner: owner,
        total: total ?? this.total,
        endsAt: endsAt ?? this.endsAt,
        paused: paused == null ? this.paused : paused(),
        job: job ?? this.job,
      );
}

/// Сообщение экрану: подход записан по окончании отсчёта.
class AutoRecord {
  const AutoRecord(this.owner, {required this.openSummary});
  final String owner;
  final bool openSummary;
}

class AutoRecords extends Notifier<AutoRecord?> {
  @override
  AutoRecord? build() => null;

  void publish(AutoRecord record) => state = record;
}

final autoRecordProvider =
    NotifierProvider<AutoRecords, AutoRecord?>(AutoRecords.new);

/// Часы таймера; в тестах подменяются.
final timerClockProvider =
    Provider<DateTime Function()>((_) => DateTime.now);

/// Единственный идущий таймер. Остаток считается от момента окончания,
/// поэтому переходы между экранами и сворачивание его не сбивают.
class TimerController extends Notifier<ActiveTimer?> {
  Timer? _expiry;

  /// Последний остановленный (или не записавшийся) отсчёт упражнения: его время
  /// ещё не записано, и вернувшийся на экран должен увидеть его в поле.
  ActiveTimer? _finished;

  /// Длительность идущего или ещё не записанного отсчёта [owner].
  Duration? exerciseTotal(String owner) {
    final t = state?.kind == TimerKind.exercise ? state : _finished;
    return t?.owner == owner ? t!.total : null;
  }

  void forget(String owner) {
    if (_finished?.owner == owner) _finished = null;
  }

  @override
  ActiveTimer? build() {
    ref.onDispose(() => _expiry?.cancel());
    return null;
  }

  DateTime _now() => ref.read(timerClockProvider)();

  /// Запускает отсчёт вместо прежнего. С [job] подход по окончании запишется
  /// сам.
  void start(TimerKind kind,
      {required String owner, required Duration total, TimedSet? job}) {
    if (kind == TimerKind.exercise) _finished = null;
    _arm(ActiveTimer(
        kind: kind,
        owner: owner,
        total: total,
        endsAt: _now().add(total),
        job: job));
    _screen(true);
  }

  /// Ккал и заметка, изменённые во время отсчёта, должны попасть в подход.
  void updateJob(String owner, {int? kcal, String? note}) {
    final t = state;
    if (t?.job == null || t!.owner != owner) return;
    state = t.copyWith(job: t.job!.copyWith(kcal: kcal, note: note));
  }

  void pause() {
    final t = state;
    if (t == null || t.paused != null) return;
    final left = t.remaining(_now());
    _expiry?.cancel();
    state = t.copyWith(paused: () => left);
    _screen(false);
  }

  void resume() {
    final t = state;
    if (t?.paused == null) return;
    _arm(t!.copyWith(endsAt: _now().add(t.paused!), paused: () => null));
    _screen(true);
  }

  void extend(Duration by) {
    final t = state;
    if (t == null) return;
    if (t.paused != null) {
      state = t.copyWith(total: t.total + by, paused: () => t.paused! + by);
    } else {
      _arm(t.copyWith(total: t.total + by, endsAt: t.endsAt.add(by)));
    }
  }

  /// Останавливает отсчёт и возвращает прошедшее время.
  Duration stop() {
    final t = state;
    if (t == null) return Duration.zero;
    final elapsed = t.total - t.remaining(_now());
    _expiry?.cancel();
    if (t.kind == TimerKind.exercise) {
      // «Стоп» могли нажать на экране другого упражнения.
      _finished = ActiveTimer(
          kind: t.kind, owner: t.owner, total: elapsed, endsAt: _now());
    }
    state = null;
    _screen(false);
    return elapsed;
  }

  void _arm(ActiveTimer timer) {
    _expiry?.cancel();
    state = timer;
    _expiry = Timer(timer.remaining(_now()), _expire);
  }

  void _expire() {
    final timer = state;
    if (timer == null) return;
    state = null;
    _screen(false);
    final overdue = _now().difference(timer.endsAt);
    // Если приложение проспало конец отсчёта, запоздалый сигнал только пугает.
    if (overdue <= _staleAfter) _play();
    if (timer.job != null) _complete(timer, overdue);
  }

  /// Записывает отсчитанный подход и начинает отдых.
  Future<void> _complete(ActiveTimer timer, Duration overdue) async {
    try {
      final result = await recordTimedSet(ref, timer.job!, timer.total);
      if (!ref.mounted) return;
      ref.read(autoRecordProvider.notifier).publish(AutoRecord(timer.owner,
          openSummary: result.workoutDone && result.completedExercise));
      if (result.workoutDone || overdue > _staleAfter) return;
      final settings = await TimerSettings.load(ref.read(metaStoreProvider));
      final rest = Duration(seconds: settings.restSeconds) - overdue;
      // Пока записывали, пользователь мог запустить другой отсчёт.
      if (!ref.mounted || state != null || rest <= Duration.zero) return;
      start(TimerKind.rest, owner: timer.owner, total: rest);
    } catch (_) {
      // Записать не вышло: время остаётся в поле, запишет сам пользователь.
      _finished = timer;
    }
  }

  /// Сбой звука или экрана не должен мешать отсчёту.
  Future<void> _screen(bool on) async {
    final signal = ref.read(timerSignalProvider);
    try {
      await signal.keepScreenOn(on);
    } catch (_) {}
  }

  Future<void> _play() async {
    final signal = ref.read(timerSignalProvider);
    final meta = ref.read(metaStoreProvider);
    try {
      await signal.play(await TimerSettings.load(meta));
    } catch (_) {}
  }
}

final timerProvider =
    NotifierProvider<TimerController, ActiveTimer?>(TimerController.new);

class TimerSettingsController extends AsyncNotifier<TimerSettings> {
  @override
  Future<TimerSettings> build() =>
      TimerSettings.load(ref.watch(metaStoreProvider));

  Future<void> set(TimerSettings value) async {
    state = AsyncData(value);
    await value.save(ref.read(metaStoreProvider));
  }
}

final timerSettingsProvider =
    AsyncNotifierProvider<TimerSettingsController, TimerSettings>(
        TimerSettingsController.new);
