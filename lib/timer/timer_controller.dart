import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'timed_set.dart';
import 'timer_settings.dart';
import 'timer_signal.dart';

class _Lifecycle with WidgetsBindingObserver {
  _Lifecycle(this.onChange);
  final void Function(AppLifecycleState) onChange;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onChange(state);
}

enum TimerKind { rest, exercise }

const _staleAfter = Duration(minutes: 1);

/// Насколько может опоздать конец отдыха, чтобы следующий подход ещё начался.
const _lateStart = Duration(seconds: 2);

class ActiveTimer {
  const ActiveTimer({
    required this.kind,
    required this.owner,
    required this.total,
    required this.endsAt,
    this.paused,
    this.job,
    this.chain = false,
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

  /// Отдых после досчитанного подхода: по его окончании экран запускает
  /// следующий.
  final bool chain;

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
        chain: chain,
      );
}

/// Сообщение экрану: подход записан по окончании отсчёта.
class AutoRecord {
  const AutoRecord(this.owner,
      {required this.openSummary, required this.completed});
  final String owner;
  final bool openSummary;

  /// Это был последний заданный подход упражнения.
  final bool completed;
}

class AutoRecords extends Notifier<AutoRecord?> {
  @override
  AutoRecord? build() => null;

  void publish(AutoRecord record) => state = record;
}

final autoRecordProvider =
    NotifierProvider<AutoRecords, AutoRecord?>(AutoRecords.new);

/// Сообщение экрану: отдых между отсчитанными подходами закончился на глазах.
class RestOver {
  RestOver(this.owner);
  final String owner;
}

class RestOvers extends Notifier<RestOver?> {
  @override
  RestOver? build() => null;

  void publish(RestOver event) => state = event;
}

final restOverProvider =
    NotifierProvider<RestOvers, RestOver?>(RestOvers.new);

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

  /// Приложения нет на экране: погашен или открыто другое.
  var _background = false;

  /// Моменты, к которым запланированы уведомления: в них приложение молчит.
  final _alerted = <DateTime>{};

  /// Планирование и отмена идут строго по очереди, иначе быстрый возврат в
  /// приложение оставил бы уведомление запланированным.
  Future<void> _queue = Future.value();

  @override
  ActiveTimer? build() {
    final lifecycle = _Lifecycle(_onLifecycle);
    WidgetsBinding.instance.addObserver(lifecycle);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(lifecycle);
      _expiry?.cancel();
    });
    return null;
  }

  /// `inactive` не считается: это шторка уведомлений или запрос разрешения.
  void _onLifecycle(AppLifecycleState s) {
    if (s == AppLifecycleState.hidden || s == AppLifecycleState.paused) {
      if (_background) return;
      _background = true;
      _scheduleAlerts();
    } else if (s == AppLifecycleState.resumed && _background) {
      _background = false;
      _cancelAlerts();
    }
  }

  void _enqueue(Future<void> Function() action) {
    _queue = _queue.then((_) async {
      if (!ref.mounted) return;
      try {
        await action();
      } catch (_) {
        // Без уведомления остаётся звук приложения.
      }
    });
  }

  void _scheduleAlerts() {
    final timer = state;
    if (timer == null || timer.paused != null) return;
    final signal = ref.read(timerSignalProvider);
    _enqueue(() async {
      final settings = await TimerSettings.load(ref.read(metaStoreProvider));
      final job = timer.job;
      final rest =
          job == null ? null : await ref.read(restStoreProvider).of(job.exercise);
      final alerts = [
        TimerAlert(timer.endsAt,
            job == null ? 'Отдых окончен' : 'Время вышло: ${job.exercise.name}'),
        // Подход запишется только после возвращения, поэтому конец отдыха
        // за ним планируется сразу.
        if (job != null &&
            rest != null &&
            rest.enabled &&
            !await wouldFinishWorkout(ref, job))
          TimerAlert(timer.endsAt.add(Duration(seconds: rest.seconds)),
              'Отдых окончен'),
      ];
      if (!_background) return;
      if (await signal.schedule(alerts, settings)) {
        _alerted.addAll(alerts.map((a) => a.at));
      }
    });
  }

  void _cancelAlerts() {
    final signal = ref.read(timerSignalProvider);
    final back = _now();
    _enqueue(() async {
      // Будущие уведомления отменяются; прозвучавшие остаются в памяти, чтобы
      // приложение не повторило их сигнал.
      _alerted.removeWhere((at) => at.isAfter(back));
      await signal.cancelScheduled();
    });
  }

  /// Спрашивает разрешение на уведомления; false — в фоне сигнала не будет.
  Future<bool> askPermission() async {
    try {
      return await ref.read(timerSignalProvider).requestPermission();
    } catch (_) {
      return false;
    }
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
    if (!_alerted.remove(timer.endsAt) && overdue <= _staleAfter) _play();
    if (timer.job != null) _complete(timer);
    // Только на активном экране: после погашенного упражнение само не пойдёт.
    if (timer.chain && !_background && overdue <= _lateStart) {
      ref.read(restOverProvider.notifier).publish(RestOver(timer.owner));
    }
  }

  /// Записывает отсчитанный подход и начинает отдых.
  Future<void> _complete(ActiveTimer timer) async {
    try {
      final result = await recordTimedSet(ref, timer.job!, timer.total);
      if (!ref.mounted) return;
      ref.read(autoRecordProvider.notifier).publish(AutoRecord(timer.owner,
          openSummary: result.workoutDone && result.completedExercise,
          completed: result.completedExercise));
      if (result.workoutDone) return;
      final own = await ref.read(restStoreProvider).of(timer.job!.exercise);
      if (!ref.mounted || own == null || !own.enabled) return;
      // Отдых идёт с конца упражнения, даже если приложение это проспало.
      final rest = Duration(seconds: own.seconds);
      final end = timer.endsAt.add(rest);
      // Пока записывали, пользователь мог запустить другой отсчёт.
      if (state != null || !end.isAfter(_now())) return;
      _arm(ActiveTimer(
          kind: TimerKind.rest,
          owner: timer.owner,
          total: rest,
          endsAt: end,
          chain: true));
      _screen(true);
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
