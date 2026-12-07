import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../domain/drop_set.dart';
import '../domain/exercise_key.dart';
import '../domain/models.dart';
import '../domain/prefill.dart';
import '../domain/rest.dart';
import '../providers.dart';
import '../sheets/sheet_codec.dart' show programToCells;
import '../timer/timed_set.dart';
import '../timer/timer_controller.dart';
import 'format.dart';
import 'progress_screen.dart';
import 'summary_screen.dart';
import 'today_screen.dart' show doneColor;
import 'widgets/stepper_field.dart';
import 'widgets/exercise_form.dart';
import 'widgets/timer_panel.dart';

typedef _Rows = ({List<JournalRow> today, List<JournalRow> last});

/// Подходы упражнения за день и прошлая тренировка с ним.
final _rowsProvider = FutureProvider.autoDispose
    .family<_Rows, ({String key, DateTime date})>((ref, arg) async {
  ref.watch(revisionProvider);
  final journal = ref.watch(journalStoreProvider);
  final day = await journal.rowsOn(arg.date);
  return (
    today: [for (final r in day) if (exerciseKey(r.exercise) == arg.key) r],
    last: await journal.lastSessionOf(arg.key, before: arg.date),
  );
});

/// Все упражнения тренировки с подходами за день: по ним строится
/// «Далее по плану».
final _planProvider = FutureProvider.autoDispose
    .family<List<ExerciseStatus>, ({String workout, DateTime date})>(
        (ref, arg) async {
  ref.watch(revisionProvider);
  final journal = ref.watch(journalStoreProvider);
  final program = await ref.watch(programStoreProvider).program();
  return loadExercises(journal, program, arg.workout, arg.date);
});

/// Ввод подходов упражнения [exercise] за дату [date].
class ExerciseScreen extends ConsumerStatefulWidget {
  const ExerciseScreen(
      {super.key,
      required this.exercise,
      required this.date,
      this.advanced = false});
  final ProgramExercise exercise;
  final DateTime date;

  /// Открыт автопереходом после последнего подхода предыдущего.
  final bool advanced;

  @override
  ConsumerState<ExerciseScreen> createState() => _ExerciseScreenState();
}

class _ExerciseScreenState extends ConsumerState<ExerciseScreen> {
  final _note = TextEditingController();
  double _weight = 0, _reps = 0, _seconds = 0, _minutes = 0, _kcal = 0;

  /// Подход и часть, для которых заполнены поля; null — нужно заполнить.
  (int, int)? _draftFor;

  /// Форма дроп-части открыта кнопкой, а не по прошлой тренировке.
  var _manualDrop = false;

  /// Открытая вручную часть ещё не закончила подход: отдых и переход ждут её.
  var _setOpen = false;

  /// Подход, у которого от запланированной дроп-части отказались.
  int? _skippedDrop;

  /// Редактируемая запись или null, если вводится новый подход.
  JournalRow? _editing;

  var _planExpanded = false;

  /// Упражнение, изменённое прямо с этого экрана.
  ProgramExercise? _changed;

  ProgramExercise get _ex => _changed ?? widget.exercise;

  @override
  void initState() {
    super.initState();
    // Заметка, набранная во время ещё идущего отсчёта.
    final running = ref.read(timerProvider);
    if (running?.owner == _timerOwner) _note.text = running?.job?.note ?? '';
    if (widget.advanced) {
      // Отдых прошлого упражнения остаётся на весь экран, а второе касание
      // «Готово» не должно записать подход уже этому.
      _expanded = true;
      _saving = true;
      _startCooldown();
    }
  }

  void _startCooldown() => _cooldown =
      Timer(const Duration(milliseconds: 500), () => _saving = false);

  @override
  void dispose() {
    _cooldown?.cancel();
    _note.dispose();
    super.dispose();
  }

  void _fill({double? weight, int? reps, int? seconds, double? minutes, int? kcal}) {
    _weight = weight ?? 0;
    _reps = (reps ?? 0).toDouble();
    _seconds = (seconds ?? 0).toDouble();
    _minutes = minutes ?? 0;
    _kcal = (kcal ?? 0).toDouble();
  }

  JournalRow _row(String id, int setNo, int partNo, {String? workout}) {
    final strength = _ex.type == ExerciseType.strength;
    return JournalRow(
      id: id,
      date: dateOnly(widget.date),
      // При правке старой записи тренировка остаётся прежней, даже если
      // упражнение с тех пор перенесли в другой день.
      workout: workout ?? _ex.workout,
      exercise: _ex.name,
      setNo: setNo,
      partNo: partNo,
      weight: strength ? _weight : null,
      reps: strength ? _reps.round() : null,
      seconds: _ex.type == ExerciseType.timed ? _seconds.round() : null,
      minutes: _ex.type == ExerciseType.cardio ? _minutes : null,
      kcal: _ex.type == ExerciseType.cardio ? _kcal.round() : null,
      note: _note.text.trim(),
    );
  }

  /// Идёт сохранение или только что закончилось: повторное касание кнопки
  /// игнорируется, чтобы случайный двойной тап не записал два подхода.
  var _saving = false;
  Timer? _cooldown;

  /// Возвращает false, если касание проигнорировано.
  Future<bool> _save(JournalRow Function(List<JournalRow> today) build,
      {bool keepDrop = false}) async {
    if (_saving) return false;
    _saving = true;
    try {
      final journal = ref.read(journalStoreProvider);
      // Номер подхода считается по свежим данным, а не по тому, что успел
      // нарисовать экран.
      await journal.upsert(build(await _freshToday()));
      ref.read(syncRunnerProvider).schedule();
    } catch (_) {
      _saving = false;
      rethrow;
    }
    _startCooldown();
    if (mounted) _resetForm(keepDrop: keepDrop);
    return true;
  }

  /// [keepDrop] — правка записи не должна закрывать открытую дроп-часть.
  void _resetForm({bool keepDrop = false}) => setState(() {
        _editing = null;
        _draftFor = null;
        if (!keepDrop) _manualDrop = _setOpen = false;
        _note.clear();
      });

  /// Открывает следующую дроп-часть, не заканчивая подход.
  void _openDrop() => setState(() => _manualDrop = _setOpen = true);

  Future<List<JournalRow>> _freshToday() async {
    final key = exerciseKey(_ex.name);
    return [
      for (final r in await ref
          .read(journalStoreProvider)
          .rowsOn(dateOnly(widget.date)))
        if (exerciseKey(r.exercise) == key) r
    ];
  }

  static int _lastPartNo(List<JournalRow> rows, int setNo) => rows.fold<int>(
      0, (m, r) => r.setNo == setNo && r.partNo > m ? r.partNo : m);

  /// Номер дроп-части, которую прошлая тренировка велит сделать следом.
  int? _plannedPart(List<JournalRow> today, List<JournalRow> last) {
    final setNo = _lastSetNo(today);
    if (!_ex.dropSet || setNo == 0 || setNo == _skippedDrop) return null;
    final part = _lastPartNo(today, setNo) + 1;
    return hasPlannedPart(last, setNo, part) ? part : null;
  }

  static int _lastSetNo(List<JournalRow> rows) =>
      rows.fold<int>(0, (m, r) => r.setNo > m ? r.setNo : m);

  /// Идёт ли отсчёт этого упражнения.
  bool _isMine(ActiveTimer? t) =>
      t != null && t.kind == TimerKind.exercise && t.owner == _timerOwner;

  void _fillElapsed(Duration d) {
    if (_ex.type == ExerciseType.timed) {
      _seconds = d.inSeconds.toDouble();
    } else {
      _minutes = (d.inSeconds / 6).round() / 10;
    }
  }

  /// «Стоп» на панели: у своего отсчёта прошедшее время уходит в поле.
  void _stopTimer() {
    final controller = ref.read(timerProvider.notifier);
    final mine = _isMine(ref.read(timerProvider));
    final elapsed = controller.stop();
    if (mine && _editing == null) setState(() => _fillElapsed(elapsed));
  }

  void _startExerciseTimer() {
    _runExerciseTimer();
    _askPermission();
  }

  void _runExerciseTimer() {
    ref.read(timerProvider.notifier).start(TimerKind.exercise,
        owner: _timerOwner,
        total: _fieldDuration,
        job: TimedSet(
            exercise: _ex,
            date: widget.date,
            kcal: _kcal.round(),
            note: _note.text));
  }

  /// Отсчёт записал подход сам: форма переходит к следующему.
  void _onAutoRecord(AutoRecord? record) {
    if (record == null || record.owner != _timerOwner) return;
    if (_editing == null) _resetForm();
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (record.openSummary) {
      _openSummary(replace: false);
    } else if (record.completed && _editing == null) {
      _freshPlan().then((plan) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
          _advance(plan);
        }
      });
    }
  }

  /// Ведёт к следующему невыполненному упражнению.
  void _advance(List<ExerciseStatus> plan) {
    final following = _following(plan);
    if (following.isNotEmpty) _openExercise(following.first, advanced: true);
  }

  /// Отдых после отсчитанного подхода кончился: начинается следующий, если
  /// экран открыт и подходы ещё остались.
  Future<void> _onRestOver(RestOver? event) async {
    if (event == null || event.owner != _timerOwner) return;
    final plan = await _freshPlan();
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final key = exerciseKey(_ex.name);
    if (plan.any((s) => exerciseKey(s.exercise.name) == key && s.done)) return;
    if (_editing != null || _fieldDuration <= Duration.zero) return;
    // Пока читали план, пользователь мог запустить отсчёт сам.
    if (ref.read(timerProvider) != null) return;
    _runExerciseTimer();
  }

  Duration get _fieldDuration => Duration(
      seconds: _ex.type == ExerciseType.timed
          ? _seconds.round()
          : (_minutes * 60).round());

  /// [drop] — следом идёт дроп-часть этого подхода.
  Future<void> _saveNewSet({bool drop = false}) async {
    if (_saving) return;
    if (_isMine(ref.read(timerProvider))) _stopTimer();
    ref.read(timerProvider.notifier).forget(_timerOwner);
    if (await _save((today) =>
        _row(const Uuid().v4(), _lastSetNo(today) + 1, 1))) {
      await _finishSet(drop);
    }
  }

  Future<void> _saveDropPart({bool more = false}) async {
    if (await _save((today) {
      final setNo = _lastSetNo(today);
      return _row(const Uuid().v4(), setNo, _lastPartNo(today, setNo) + 1);
    })) {
      await _finishSet(more);
    }
  }

  Future<void> _finishSet(bool drop) async {
    if (!drop) return _afterSet();
    if (mounted) _openDrop();
  }

  /// Отказ от части, открытой вручную.
  Future<void> _cancelDrop() async {
    final open = _setOpen;
    _resetForm();
    if (open) await _afterSet();
  }

  Future<void> _skipDrop(int setNo) async {
    _skippedDrop = setNo;
    _resetForm();
    await _afterSet();
  }

  /// Подход закончен целиком (все запланированные части записаны или
  /// пропущены). Конец тренировки — итог, конец упражнения — следующее.
  Future<void> _afterSet() async {
    if (!mounted) return;
    final today = await _freshToday();
    final last = await ref.read(journalStoreProvider).lastSessionOf(
        exerciseKey(_ex.name),
        before: dateOnly(widget.date));
    if (!mounted || _plannedPart(today, last) != null) return;
    final plan = await _freshPlan();
    if (!mounted) return;
    final completed = plan.any((s) =>
        exerciseKey(s.exercise.name) == exerciseKey(_ex.name) &&
        s.setsDone == _ex.sets);
    if (plan.every((s) => s.done)) {
      if (completed) _openSummary(replace: false);
      return;
    }
    await _startRest();
    if (completed && mounted) _advance(plan);
  }

  String get _timerOwner =>
      '${dateOnly(widget.date).toIso8601String().substring(0, 10)}|'
      '${exerciseKey(_ex.name)}';

  Future<void> _startRest() async {
    final rest = await ref.read(restStoreProvider).of(_ex);
    if (!mounted || rest == null || !rest.enabled) return;
    _runRest(rest);
  }

  void _runRest(RestSettings settings) {
    ref.read(timerProvider.notifier).start(TimerKind.rest,
        owner: _timerOwner, total: Duration(seconds: settings.seconds));
    // Отдых вместо отдыха — тоже новый запуск.
    setState(() => _expanded = true);
    _askPermission();
  }

  void _askPermission() => warnWithoutSignal(ScaffoldMessenger.of(context),
      ref.read(timerProvider.notifier).askPermission());

  /// Большой таймер открыт. Идущий таймер, с которым пришли на экран, остаётся
  /// полосой внизу; новый запуск разворачивает.
  var _expanded = false;

  void _onTimer(ActiveTimer? previous, ActiveTimer? next) {
    if (next == null) {
      if (_expanded) setState(() => _expanded = false);
    } else if (previous?.kind != next.kind || previous?.owner != next.owner) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _expanded = true);
    }
  }

  /// Заголовок большого таймера: у отсчёта — название упражнения.
  String _timerTitle((TimerKind, String) timer) {
    final (kind, owner) = timer;
    if (kind == TimerKind.rest) return 'Отдых';
    return owner == _timerOwner
        ? _ex.name
        : ref.read(timerProvider)?.job?.exercise.name ?? '';
  }

  /// Подпись большого таймера: какой подход идёт или следующий.
  String _timerSubtitle((TimerKind, String) timer, _Rows? rows) {
    final (kind, owner) = timer;
    if (owner != _timerOwner) {
      return kind == TimerKind.rest ? 'Дальше: ${_ex.name}' : '';
    }
    if (rows == null) return '';
    final next = _lastSetNo(rows.today) + 1;
    if (kind == TimerKind.rest) {
      return next > _ex.sets ? _ex.name : '${_ex.name} · дальше подход $next';
    }
    return _ex.sets > 1 && next <= _ex.sets ? 'подход $next' : '';
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// «Изменить»: форма упражнения из программы и сохранение изменений.
  Future<void> _editExercise() async {
    final program = await ref.read(programStoreProvider).program();
    bool sameKey(String a, String b) => exerciseKey(a) == exerciseKey(b);
    final old = program
        .where((e) =>
            sameKey(e.workout, _ex.workout) && sameKey(e.name, _ex.name))
        .firstOrNull;
    if (!mounted) return;
    if (old == null) return _snack('Этого упражнения нет в программе');
    final rest = await storedRest(ref, old.name);
    if (!mounted) return;
    final result = await showExerciseForm(context,
        workout: old.workout, initial: old, rest: rest, canDelete: false);
    final next = result?.exercise;
    if (next == null || !mounted) return;
    final renamed = !sameKey(old.name, next.name);
    if (renamed &&
        program.any((e) =>
            sameKey(e.workout, old.workout) && sameKey(e.name, next.name))) {
      return _snack('«${next.name}» уже есть в «${old.workout}»');
    }
    final changed = !listEquals(programToCells(old), programToCells(next));
    if (changed) {
      try {
        await _saveExercise(program, old, next);
      } catch (e) {
        if (mounted) _snack('Не удалось сохранить в таблицу: $e');
        return;
      }
      if (!mounted) return;
      // Идущий отсчёт записал бы подход под старым названием или типом.
      if ((renamed || old.type != next.type) &&
          _isMine(ref.read(timerProvider))) {
        ref.read(timerProvider.notifier).stop();
      }
      setState(() {
        _changed = next;
        _editing = null;
        _draftFor = null;
        _manualDrop = _setOpen = false;
        _skippedDrop = null;
      });
    }
    final chosen = result!.rest;
    if (chosen != null) {
      await applyRest(ref, ScaffoldMessenger.of(context), [(next, chosen)]);
    }
  }

  Future<void> _saveExercise(List<ProgramExercise> program,
      ProgramExercise old, ProgramExercise next) async {
    final sync = ref.read(syncServiceProvider);
    if (sync != null && ref.read(syncRunnerProvider).available) {
      return sync.updateExercise(old, next);
    }
    final store = ref.read(programStoreProvider);
    await store.replace([for (final e in program) e == old ? next : e],
        await store.schedule());
  }

  Future<List<ExerciseStatus>> _freshPlan() async => loadExercises(
      ref.read(journalStoreProvider),
      await ref.read(programStoreProvider).program(),
      _ex.workout,
      dateOnly(widget.date));

  void _openSummary({required bool replace}) {
    final route = MaterialPageRoute<void>(
        builder: (_) =>
            WorkoutSummaryScreen(workout: _ex.workout, date: widget.date));
    final nav = Navigator.of(context);
    replace ? nav.pushReplacement(route) : nav.push(route);
  }

  void _openExercise(ProgramExercise e, {bool advanced = false}) =>
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => ExerciseScreen(
              exercise: e, date: widget.date, advanced: advanced)));

  /// Листание: сосед по порядку программы, без перехода по кругу.
  void _swipe(List<ExerciseStatus> plan, int step) {
    final i = _position(plan);
    final next = i + step;
    if (i < 0 || next < 0 || next >= plan.length) return;
    final screen =
        ExerciseScreen(exercise: plan[next].exercise, date: widget.date);
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => screen,
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(begin: Offset(step.toDouble(), 0), end: Offset.zero)
            .chain(CurveTween(curve: Curves.easeOut))
            .animate(animation),
        child: child,
      ),
    ));
  }

  int _position(List<ExerciseStatus> plan) => plan.indexWhere(
      (s) => exerciseKey(s.exercise.name) == exerciseKey(_ex.name));

  /// Жест «вниз» начат в самом верху списка; сколько уже оттянули.
  var _pullArmed = false;
  var _pulled = 0.0;

  /// Оттянули список вниз от верха — возврат на «Сегодня». Прокрутка из
  /// середины списка, дошедшая до верха, не считается.
  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification) {
      _pullArmed = n.dragDetails != null &&
          n.metrics.pixels <= n.metrics.minScrollExtent;
      _pulled = 0;
    } else if (_pullArmed) {
      if (n is OverscrollNotification &&
          n.dragDetails != null &&
          n.overscroll < 0) {
        _pulled -= n.overscroll;
      } else if (n is ScrollUpdateNotification && n.dragDetails != null) {
        // Пружинящая прокрутка уходит в отрицательные значения.
        final beyond = n.metrics.minScrollExtent - n.metrics.pixels;
        if (beyond > 0) _pulled = beyond;
      }
      if (_pulled > 100) {
        _pullArmed = false;
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    }
    return false;
  }

  /// Невыполненные упражнения тренировки: сначала пропущенные и недоделанные
  /// (те, что стоят в плане раньше текущего), затем идущие после него.
  List<ProgramExercise> _following(List<ExerciseStatus> plan) {
    final i = plan.indexWhere(
        (s) => exerciseKey(s.exercise.name) == exerciseKey(_ex.name));
    final ordered =
        i < 0 ? plan : [...plan.sublist(0, i), ...plan.sublist(i + 1)];
    return [
      for (final s in ordered)
        if (!s.done && exerciseKey(s.exercise.name) != exerciseKey(_ex.name))
          s.exercise
    ];
  }

  Widget _upNext(ThemeData theme, List<ProgramExercise> following,
      List<ExerciseStatus> plan) {
    final cur = plan.indexWhere(
        (s) => exerciseKey(s.exercise.name) == exerciseKey(_ex.name));
    String? flag(ProgramExercise e) {
      final idx = plan.indexWhere(
          (s) => exerciseKey(s.exercise.name) == exerciseKey(e.name));
      if (idx < 0 || cur < 0 || idx > cur) return null;
      final n = plan[idx].setsDone;
      return n == 0 ? 'пропущено' : 'недоделано: $n из ${e.sets}';
    }

    String details(ProgramExercise e) => [
          if (flag(e) != null) flag(e)!,
          targetText(e),
        ].join(' · ');

    final first = following.first;
    final rest = (_planExpanded ? following : following.take(3)).skip(1);
    return Card(
      key: const Key('up-next'),
      margin: const EdgeInsets.only(top: 4),
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text('Далее по плану', style: theme.textTheme.titleSmall),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: FilledButton.tonalIcon(
                key: const Key('next-exercise'),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16))),
                onPressed: () => _openExercise(first),
                icon: const Icon(Icons.skip_next),
                label: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(first.name, overflow: TextOverflow.ellipsis),
                    Text(details(first),
                        style: theme.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
            for (final e in rest)
              ListTile(
                dense: true,
                title: Text(e.name),
                subtitle: Text(details(e)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openExercise(e),
              ),
            if (following.length > 3)
              Center(
                child: TextButton(
                  onPressed: () =>
                      setState(() => _planExpanded = !_planExpanded),
                  child: Text(_planExpanded
                      ? 'Свернуть'
                      : 'Показать все (${following.length})'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(JournalRow row) async {
    await ref.read(journalStoreProvider).delete(row.id);
    ref.read(syncRunnerProvider).schedule();
    if (mounted) _resetForm();
  }

  void _startEdit(JournalRow row) => setState(() {
        _editing = row;
        _fill(weight: row.weight, reps: row.reps, seconds: row.seconds,
            minutes: row.minutes, kcal: row.kcal);
        _note.text = row.note;
      });

  @override
  Widget build(BuildContext context) {
    ref.listen(autoRecordProvider, (_, record) => _onAutoRecord(record));
    ref.listen(restOverProvider, (_, event) => _onRestOver(event));
    ref.listen<ActiveTimer?>(timerProvider, _onTimer);
    final rows = ref.watch(_rowsProvider(
        (key: exerciseKey(_ex.name), date: dateOnly(widget.date))));
    final running =
        ref.watch(timerProvider.select((t) => t == null ? null : (t.kind, t.owner)));
    final big = _expanded && running != null;
    final plan = ref
        .watch(_planProvider((workout: _ex.workout, date: dateOnly(widget.date))))
        .value;
    final position = plan == null ? -1 : _position(plan);
    return PopScope(
      canPop: !big,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _expanded = false);
      },
      child: Scaffold(
        appBar: big
            ? null
            : AppBar(
                title: Text(position < 0
                    ? _ex.workout
                    : '${position + 1} из ${plan!.length}'),
                actions: [
        IconButton(
          key: const Key('edit-exercise'),
          tooltip: 'Изменить',
          onPressed: _editExercise,
          icon: const Icon(Icons.edit),
        ),
      ]),
        bottomNavigationBar: big
            ? null
            : TimerPanel(
                onStop: _stopTimer,
                onExpand: () => setState(() => _expanded = true)),
        body: Stack(
          fit: StackFit.expand,
          children: [
            SafeArea(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: (d) {
                  final speed = d.primaryVelocity ?? 0;
                  if (plan != null && speed.abs() > 300) {
                    _swipe(plan, speed < 0 ? 1 : -1);
                  }
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: switch (rows) {
                    AsyncValue(:final value?) => _body(context, value),
                    AsyncValue(:final error?) => Center(
                        child: Text('Не удалось открыть данные: $error')),
                    _ => const Center(child: CircularProgressIndicator()),
                  },
                ),
              ),
            ),
            if (big)
              BigTimer(
                title: _timerTitle(running),
                subtitle: _timerSubtitle(running, rows.value),
                onStop: _stopTimer,
                onMinimize: () => setState(() => _expanded = false),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, _Rows rows) {
    final theme = Theme.of(context);
    final today = rows.today;
    final lastSetNo =
        today.fold<int>(0, (m, r) => r.setNo > m ? r.setNo : m);
    final nextSetNo = lastSetNo + 1;

    final planned = _plannedPart(today, rows.last);
    final dropPart = planned ??
        (_manualDrop && lastSetNo > 0
            ? _lastPartNo(today, lastSetNo) + 1
            : null);
    final target = dropPart == null ? (nextSetNo, 1) : (lastSetNo, dropPart);

    if (_editing == null && _draftFor != target) {
      final d = dropPart == null
          ? prefillSet(
              exercise: _ex,
              setNo: nextSetNo,
              today: today,
              lastSession: rows.last)
          : prefillDropPart(
              setNo: lastSetNo,
              partNo: dropPart,
              today: today,
              lastSession: rows.last,
              weightStep: _ex.weightStep);
      _fill(weight: d.weight, reps: d.reps, seconds: d.seconds,
          minutes: d.minutes, kcal: d.kcal);
      final timed =
          ref.read(timerProvider.notifier).exerciseTotal(_timerOwner);
      if (timed != null) _fillElapsed(timed);
      final job = ref.read(timerProvider)?.job;
      if (job != null && _isMine(ref.read(timerProvider))) {
        _kcal = job.kcal.toDouble();
      }
      _draftFor = target;
    }

    final bySet = <int, List<JournalRow>>{};
    for (final r in today) {
      bySet.putIfAbsent(r.setNo, () => []).add(r);
    }
    final single = _ex.type == ExerciseType.cardio && _ex.sets == 1;
    final editing = _editing;
    final plan = ref
        .watch(_planProvider((workout: _ex.workout, date: dateOnly(widget.date))))
        .value;
    final following = plan == null ? <ProgramExercise>[] : _following(plan);
    final timedStart = editing == null && _ex.type != ExerciseType.strength;
    final counting = timedStart && _isMine(ref.watch(timerProvider));
    // Пока отсчёт не запускали, главная кнопка — «Старт».
    final startFirst = timedStart &&
        !counting &&
        ref.read(timerProvider.notifier).exerciseTotal(_timerOwner) == null;
    final big56 = FilledButton.styleFrom(minimumSize: const Size.fromHeight(56));

    return ListView(
      key: const Key('exercise-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Text(_ex.name, style: theme.textTheme.titleLarge),
        const SizedBox(height: 2),
        Text(
            single
                ? targetText(_ex)
                : dropPart == null
                    ? '${targetText(_ex)} · подход $nextSetNo из ${_ex.sets}'
                    : '${targetText(_ex)} · подход $lastSetNo из ${_ex.sets} · дроп-часть $dropPart',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        Card(
          key: const Key('last-time'),
          margin: const EdgeInsets.only(top: 8),
          color: theme.colorScheme.surfaceContainerHigh,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => ProgressScreen(exerciseName: _ex.name))),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(rows.last.isEmpty
                        ? 'График прогресса'
                        : 'Прошлый раз: ${formatSets(rows.last)}'),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.show_chart, color: theme.colorScheme.primary),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        for (final setNo in bySet.keys.toList()..sort())
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                SizedBox(
                    width: 28,
                    child: Text('$setNo',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant))),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final r in bySet[setNo]!
                        ..sort((a, b) => a.partNo.compareTo(b.partNo)))
                        ActionChip(
                          label: Text(formatSets([r])),
                          side: editing?.id == r.id
                              ? BorderSide(color: theme.colorScheme.primary, width: 2)
                              : null,
                          onPressed: () => _startEdit(r),
                        ),
                      if (bySet[setNo]!.length > 1)
                        // Весь подход одной строкой — как в журнале.
                        Text(formatSets(bySet[setNo]!),
                            style: theme.textTheme.bodySmall),
                      const Icon(Icons.check, size: 18, color: doneColor),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        ..._fields(),
        if (timedStart && !counting)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: startFirst
                ? FilledButton.icon(
                    key: const Key('timer-start'),
                    style: big56,
                    onPressed: _fieldDuration > Duration.zero
                        ? _startExerciseTimer
                        : null,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Старт'),
                  )
                : OutlinedButton.icon(
                    key: const Key('timer-start'),
                    onPressed: _fieldDuration > Duration.zero
                        ? _startExerciseTimer
                        : null,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Старт'),
                  ),
          ),
        const SizedBox(height: 8),
        if (editing != null) ...[
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: () => _save(
                (_) => _row(editing.id, editing.setNo, editing.partNo,
                    workout: editing.workout),
                keepDrop: true),
            child: const Text('Сохранить'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _resetForm(keepDrop: true),
                  child: const Text('Отмена'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.error),
                  onPressed: () => _delete(editing),
                  child: const Text('Удалить'),
                ),
              ),
            ],
          ),
        ] else if (dropPart != null) ...[
          FilledButton(
            style: big56,
            onPressed: _saveDropPart,
            child: Text('Готово — дроп-часть $dropPart'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _saveDropPart(more: true),
            child: const Text('Готово + ещё часть'),
          ),
          TextButton(
            // Отказ от части, добавляемой к уже законченному подходу, отдых
            // не перезапускает.
            onPressed:
                planned == null ? _cancelDrop : () => _skipDrop(lastSetNo),
            child: Text(lastSetNo >= _ex.sets
                ? 'Без дроп-части'
                : 'К подходу $nextSetNo'),
          ),
        ] else ...[
          if (startFirst)
            OutlinedButton(
              onPressed: _saveNewSet,
              child: const Text('Готово без таймера'),
            )
          else
            FilledButton(
              style: big56,
              onPressed: _saveNewSet,
              child: Text(single ? 'Готово' : 'Готово — подход $nextSetNo'),
            ),
          if (_ex.dropSet) ...[
            const SizedBox(height: 8),
            if (lastSetNo < _ex.sets)
              OutlinedButton(
                onPressed: () => _saveNewSet(drop: true),
                child: const Text('Готово + дроп'),
              )
            else
              // Забытая часть последнего подхода.
              OutlinedButton(
                onPressed: () => setState(() => _manualDrop = true),
                child: const Text('+ часть дроп-сета'),
              ),
          ],
        ],
        if (editing == null && plan != null) ...[
          const SizedBox(height: 8),
          if (following.isNotEmpty)
            _upNext(theme, following, plan)
          else
            FilledButton.tonalIcon(
              key: const Key('finish-workout'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              onPressed: () => _openSummary(replace: true),
              icon: const Icon(Icons.flag),
              label: const Text('Завершить тренировку'),
            ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const Key('note'),
          controller: _note,
          onChanged: (v) =>
              ref.read(timerProvider.notifier).updateJob(_timerOwner, note: v),
          decoration: const InputDecoration(
              labelText: 'Заметка', isDense: true, border: OutlineInputBorder()),
        ),
      ],
    );
  }

  List<Widget> _fields() => switch (_ex.type) {
        ExerciseType.strength => [
            StepperField(
                key: const Key('stepper-weight'),
                value: _weight,
                step: _ex.weightStep,
                label: 'кг · шаг ${formatNumber(_ex.weightStep)}',
                onChanged: (v) => setState(() => _weight = v)),
            StepperField(
                key: const Key('stepper-reps'),
                value: _reps,
                step: 1,
                integer: true,
                label: 'повторов',
                onChanged: (v) => setState(() => _reps = v)),
          ],
        ExerciseType.timed => [
            StepperField(
                key: const Key('stepper-seconds'),
                value: _seconds,
                step: 5,
                integer: true,
                label: 'секунды',
                onChanged: (v) => setState(() => _seconds = v)),
          ],
        ExerciseType.cardio => [
            StepperField(
                key: const Key('stepper-minutes'),
                value: _minutes,
                step: 1,
                label: 'минуты',
                onChanged: (v) => setState(() => _minutes = v)),
            StepperField(
                key: const Key('stepper-kcal'),
                value: _kcal,
                step: 1,
                integer: true,
                label: 'ккал',
                onChanged: (v) {
                  setState(() => _kcal = v);
                  ref
                      .read(timerProvider.notifier)
                      .updateJob(_timerOwner, kcal: v.round());
                }),
          ],
      };
}
