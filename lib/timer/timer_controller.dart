import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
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
  });
  final TimerKind kind;

  /// Кому принадлежит отсчёт: «дата|упражнение».
  final String owner;

  final Duration total;
  final DateTime endsAt;

  Duration remaining(DateTime now) {
    final left = endsAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }
}

/// Часы таймера; в тестах подменяются.
final timerClockProvider =
    Provider<DateTime Function()>((_) => DateTime.now);

/// Единственный идущий таймер. Остаток считается от момента окончания,
/// поэтому переходы между экранами и сворачивание его не сбивают.
class TimerController extends Notifier<ActiveTimer?> {
  Timer? _expiry;

  /// Последний законченный или остановленный отсчёт упражнения: его время ещё
  /// не записано, и вернувшийся на экран должен увидеть его в поле.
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

  /// Запускает отсчёт вместо прежнего.
  void start(TimerKind kind,
      {required String owner, required Duration total}) {
    if (kind == TimerKind.exercise) _finished = null;
    _arm(ActiveTimer(
        kind: kind, owner: owner, total: total, endsAt: _now().add(total)));
    _screen(true);
  }

  void extend(Duration by) {
    final t = state;
    if (t == null) return;
    _arm(ActiveTimer(
        kind: t.kind,
        owner: t.owner,
        total: t.total + by,
        endsAt: t.endsAt.add(by)));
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
    _expiry = Timer(timer.remaining(_now()), () => _expire(timer));
  }

  void _expire(ActiveTimer timer) {
    if (timer.kind == TimerKind.exercise) _finished = timer;
    state = null;
    _screen(false);
    // Если приложение проспало конец отсчёта, запоздалый сигнал только пугает.
    if (_now().difference(timer.endsAt) <= _staleAfter) _play();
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
