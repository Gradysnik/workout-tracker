import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'timer_settings.dart';
import 'timer_signal.dart';

enum TimerKind { rest, exercise }

class ActiveTimer {
  const ActiveTimer({
    required this.kind,
    required this.owner,
    required this.title,
    required this.total,
    required this.endsAt,
  });
  final TimerKind kind;

  /// Кому принадлежит отсчёт: «дата|упражнение».
  final String owner;

  /// Текст сигнала.
  final String title;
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

  /// Обращения к сигналу идут строго по очереди, иначе «Стоп» во время запроса
  /// разрешения оставил бы запланированный сигнал.
  Future<void> _queue = Future.value();

  @override
  ActiveTimer? build() {
    ref.onDispose(() => _expiry?.cancel());
    return null;
  }

  DateTime _now() => ref.read(timerClockProvider)();

  /// Запускает отсчёт вместо прежнего. false — сигнала в фоне не будет.
  Future<bool> start(TimerKind kind,
      {required String owner,
      required Duration total,
      required String title}) {
    if (state != null) _cancelSignal();
    if (kind == TimerKind.exercise) _finished = null;
    final timer = ActiveTimer(
        kind: kind,
        owner: owner,
        title: title,
        total: total,
        endsAt: _now().add(total));
    _arm(timer);
    return _scheduleSignal(timer);
  }

  Future<bool> extend(Duration by) {
    final t = state;
    if (t == null) return Future.value(true);
    final timer = ActiveTimer(
        kind: t.kind,
        owner: t.owner,
        title: t.title,
        total: t.total + by,
        endsAt: t.endsAt.add(by));
    _arm(timer);
    return _scheduleSignal(timer);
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
          kind: t.kind,
          owner: t.owner,
          title: t.title,
          total: elapsed,
          endsAt: _now());
    }
    state = null;
    _cancelSignal();
    return elapsed;
  }

  void _arm(ActiveTimer timer) {
    _expiry?.cancel();
    state = timer;
    // Сигнал не отменяется: он и должен прозвучать в этот момент.
    _expiry = Timer(timer.remaining(_now()), () {
      if (timer.kind == TimerKind.exercise) _finished = timer;
      state = null;
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  void _cancelSignal() {
    final signal = ref.read(timerSignalProvider);
    _enqueue(() => signal.cancel()).ignore();
  }

  Future<bool> _scheduleSignal(ActiveTimer timer) {
    final signal = ref.read(timerSignalProvider);
    final meta = ref.read(metaStoreProvider);
    return _enqueue(() async {
      try {
        if (!await signal.requestPermission()) return false;
        // Пока спрашивали разрешение, таймер могли остановить или заменить.
        if (!ref.mounted || !identical(state, timer)) return true;
        await signal.schedule(
            timer.endsAt, timer.title, await TimerSettings.load(meta));
        return true;
      } catch (_) {
        return false;
      }
    });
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
