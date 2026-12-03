import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/exercise_key.dart';
import '../domain/models.dart';
import '../domain/rest.dart';
import '../providers.dart';
import 'format.dart';
import 'widgets/exercise_form.dart';

const _weekdayLong = [
  'Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота',
  'Воскресенье',
];

class _Workout {
  _Workout(this.name, this.items);
  String name;
  List<ProgramExercise> items;
}

/// Редактор программы и расписания. Сохранение пишет в Google-таблицу
/// (если вход выполнен) и в локальное хранилище.
class ProgramEditorScreen extends ConsumerStatefulWidget {
  const ProgramEditorScreen(
      {super.key, required this.program, required this.schedule, this.focus});
  final List<ProgramExercise> program;
  final List<ScheduleEntry> schedule;

  /// Тренировка, с которой пришли: показывается первой, над расписанием.
  /// Порядок сохранения от этого не меняется.
  final String? focus;

  @override
  ConsumerState<ProgramEditorScreen> createState() =>
      _ProgramEditorScreenState();
}

class _ProgramEditorScreenState extends ConsumerState<ProgramEditorScreen> {
  late final List<_Workout> _workouts;

  /// Тренировка на каждый день недели (1..7); null — отдых.
  late final Map<int, String?> _days;
  var _saving = false;

  /// Отдых, изменённый в формах, по ключам упражнений; применяется при
  /// сохранении.
  final _rest = <String, RestSettings>{};

  @override
  void initState() {
    super.initState();
    _workouts = [
      for (final w in workoutsOf(widget.program))
        _Workout(w, exercisesOf(widget.program, w))
    ];
    _days = {for (var d = 1; d <= 7; d++) d: null};
    for (final s in widget.schedule) {
      _days.putIfAbsent(s.weekday, () => null);
      _days[s.weekday] ??= s.workout;
    }
  }

  String? _workoutNameFor(String? name) {
    if (name == null) return null;
    for (final w in _workouts) {
      if (exerciseKey(w.name) == exerciseKey(name)) return w.name;
    }
    return null;
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<String?> _askName(String title, [String initial = '']) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('name-field'),
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('ОК')),
        ],
      ),
    );
  }

  bool _nameTaken(String name, [_Workout? except]) => _workouts.any(
      (w) => w != except && exerciseKey(w.name) == exerciseKey(name));

  Future<void> _addWorkout() async {
    final name = (await _askName('Новая тренировка'))?.trim();
    if (name == null || name.isEmpty) return;
    if (_nameTaken(name)) return _snack('Тренировка «$name» уже есть');
    setState(() => _workouts.add(_Workout(name, [])));
    await _editExercise(_workouts.last, null);
  }

  Future<void> _renameWorkout(_Workout w) async {
    final name = (await _askName('Название тренировки', w.name))?.trim();
    if (name == null || name.isEmpty || name == w.name) return;
    if (_nameTaken(name, w)) return _snack('Тренировка «$name» уже есть');
    setState(() {
      final old = w.name;
      for (final d in _days.keys) {
        if (_days[d] != null && exerciseKey(_days[d]!) == exerciseKey(old)) {
          _days[d] = name;
        }
      }
      w.name = name;
    });
  }

  Future<void> _deleteWorkout(_Workout w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Удалить «${w.name}»?'),
        content: const Text(
            'Тренировка уберётся из программы и расписания. '
            'Записанные подходы в журнале останутся.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _workouts.remove(w);
      for (final d in _days.keys) {
        if (_days[d] != null && exerciseKey(_days[d]!) == exerciseKey(w.name)) {
          _days[d] = null;
        }
      }
    });
  }

  /// [index] == null — новое упражнение в конец.
  Future<void> _editExercise(_Workout w, int? index) async {
    final initial = index == null ? null : w.items[index];
    final rest = initial == null
        ? null
        : _rest[exerciseKey(initial.name)] ??
            await storedRest(ref, initial.name);
    if (!mounted) return;
    final result = await showExerciseForm(context,
        workout: w.name, initial: initial, rest: rest);
    if (result == null) return;
    final chosen = result.rest;
    if (chosen != null) _rest[exerciseKey(result.exercise!.name)] = chosen;
    setState(() {
      if (result.delete) {
        w.items = [...w.items]..removeAt(index!);
      } else if (index == null) {
        w.items = [...w.items, result.exercise!];
      } else {
        w.items = [...w.items]..[index] = result.exercise!;
      }
    });
  }

  void _move(_Workout w, int index, int delta) {
    final to = index + delta;
    if (to < 0 || to >= w.items.length) return;
    setState(() {
      final list = [...w.items];
      list.insert(to, list.removeAt(index));
      w.items = list;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    for (final w in _workouts) {
      if (w.items.isEmpty) {
        return _snack('В тренировке «${w.name}» нет упражнений');
      }
      final seen = <String>{};
      for (final e in w.items) {
        if (!seen.add(exerciseKey(e.name))) {
          return _snack('«${e.name}» повторяется в «${w.name}»');
        }
      }
    }
    final program = <ProgramExercise>[
      for (final w in _workouts)
        for (final (i, e) in w.items.indexed)
          ProgramExercise(
            workout: w.name,
            order: i + 1,
            name: e.name,
            type: e.type,
            sets: e.sets,
            repsTarget: e.repsTarget,
            dropSet: e.dropSet,
            weightStep: e.weightStep,
            note: e.note,
          )
    ];
    final schedule = <ScheduleEntry>[
      for (var d = 1; d <= 7; d++)
        if (_workoutNameFor(_days[d]) != null)
          ScheduleEntry(weekday: d, workout: _workoutNameFor(_days[d])!)
    ];
    setState(() => _saving = true);
    try {
      final sync = ref.read(syncServiceProvider);
      if (sync != null && ref.read(syncRunnerProvider).available) {
        await sync.savePlan(program, schedule);
      } else {
        await ref.read(programStoreProvider).replace(program, schedule);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      return _snack('Не удалось сохранить в таблицу: $e');
    }
    if (!mounted) return;
    await applyRest(ref, ScaffoldMessenger.of(context), [
      for (final e in program)
        if (_rest[exerciseKey(e.name)] case final rest?) (e, rest),
    ]);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = {
      for (final w in _workouts) w.name,
    }.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Редактор программы'),
        actions: [
          TextButton(
            key: const Key('save-program'),
            onPressed: _saving ? null : _save,
            child: const Text('Сохранить'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: widget.focus == null
            ? [..._scheduleSection(theme, options), const Divider(height: 32),
                ..._workoutsSection(theme)]
            : [..._workoutsSection(theme), const Divider(height: 32),
                ..._scheduleSection(theme, options)],
      ),
    );
  }

  List<Widget> _scheduleSection(ThemeData theme, List<String> options) => [
          Text('Расписание', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          for (var d = 1; d <= 7; d++)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(_weekdayLong[d - 1]),
              trailing: DropdownButton<String?>(
                key: Key('day-$d'),
                value: _workoutNameFor(_days[d]),
                hint: const Text('Отдых'),
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Отдых')),
                  for (final o in options)
                    DropdownMenuItem<String?>(value: o, child: Text(o)),
                ],
                onChanged: (v) => setState(() => _days[d] = v),
              ),
            ),
  ];

  List<Widget> _workoutsSection(ThemeData theme) => [
          Row(
            children: [
              Expanded(
                  child: Text('Тренировки', style: theme.textTheme.titleMedium)),
              TextButton.icon(
                key: const Key('add-workout'),
                onPressed: _addWorkout,
                icon: const Icon(Icons.add),
                label: const Text('Тренировка'),
              ),
            ],
          ),
          for (final w in _shown) _workoutCard(theme, w),
        ];

  /// Тренировки в порядке показа: сначала та, с которой пришли.
  List<_Workout> get _shown {
    final focus = widget.focus;
    if (focus == null) return _workouts;
    bool mine(_Workout w) => exerciseKey(w.name) == exerciseKey(focus);
    return [..._workouts.where(mine), ..._workouts.where((w) => !mine(w))];
  }

  Widget _workoutCard(ThemeData theme, _Workout w) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
              child: Row(
                children: [
                  Expanded(
                      child: Text(w.name, style: theme.textTheme.titleSmall)),
                  IconButton(
                    tooltip: 'Переименовать',
                    icon: const Icon(Icons.edit, size: 20),
                    onPressed: () => _renameWorkout(w),
                  ),
                  IconButton(
                    tooltip: 'Удалить тренировку',
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => _deleteWorkout(w),
                  ),
                ],
              ),
            ),
            for (final (i, e) in w.items.indexed)
              ListTile(
                key: Key('ex-${w.name}-$i'),
                dense: true,
                title: Text(e.name),
                subtitle: Text(targetText(e)),
                onTap: () => _editExercise(w, i),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Выше',
                      icon: const Icon(Icons.arrow_upward, size: 20),
                      onPressed: i == 0 ? null : () => _move(w, i, -1),
                    ),
                    IconButton(
                      tooltip: 'Ниже',
                      icon: const Icon(Icons.arrow_downward, size: 20),
                      onPressed:
                          i == w.items.length - 1 ? null : () => _move(w, i, 1),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: TextButton.icon(
                key: Key('add-exercise-${w.name}'),
                onPressed: () => _editExercise(w, null),
                icon: const Icon(Icons.add),
                label: const Text('Упражнение'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
