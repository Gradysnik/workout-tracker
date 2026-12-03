import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/exercise_key.dart';
import '../../domain/models.dart';
import '../../domain/rest.dart';
import '../../providers.dart';
import '../../timer/timer_controller.dart';
import '../format.dart';
import 'stepper_field.dart';
import 'timer_panel.dart';

const _typeLabels = {
  ExerciseType.strength: 'Силовое',
  ExerciseType.timed: 'Время',
  ExerciseType.cardio: 'Кардио',
};

/// Открывает форму упражнения нижним листом.
Future<ExerciseFormResult?> showExerciseForm(BuildContext context,
        {required String workout,
        ProgramExercise? initial,
        RestSettings? rest,
        bool canDelete = true}) =>
    showModalBottomSheet<ExerciseFormResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ExerciseForm(
          workout: workout,
          initial: initial,
          rest: rest,
          canDelete: canDelete),
    );

/// Записанный отдых упражнения с названием [name], без значений по умолчанию.
Future<RestSettings?> storedRest(WidgetRef ref, String name) async =>
    (await ref.read(restStoreProvider).entries())[exerciseKey(name)]?.settings;

/// Сохраняет выбранный отдых, если он отличается от действующего; при
/// включении спрашивает разрешение на уведомления.
Future<void> applyRest(
    WidgetRef ref,
    ScaffoldMessengerState messenger,
    Iterable<(ProgramExercise, RestSettings)> chosen) async {
  final store = ref.read(restStoreProvider);
  final sync = ref.read(syncRunnerProvider);
  final timer = ref.read(timerProvider.notifier);
  var changed = false, turnedOn = false;
  for (final (exercise, rest) in chosen) {
    final current = await store.of(exercise);
    if (current == rest) continue;
    await store.set(exercise, rest);
    changed = true;
    turnedOn |= rest.enabled && !(current?.enabled ?? false);
  }
  if (changed) sync.schedule();
  if (turnedOn) warnWithoutSignal(messenger, timer.askPermission());
}

class ExerciseFormResult {
  const ExerciseFormResult.save(ProgramExercise this.exercise, this.rest)
      : delete = false;
  const ExerciseFormResult.remove()
      : exercise = null,
        rest = null,
        delete = true;
  final ProgramExercise? exercise;

  /// Выбранный отдых; null — у этого типа его нет.
  final RestSettings? rest;
  final bool delete;
}

/// Форма упражнения: поля программы и отдых. Закрывается с
/// [ExerciseFormResult], сама ничего не сохраняет.
class ExerciseForm extends StatefulWidget {
  const ExerciseForm(
      {super.key,
      required this.workout,
      this.initial,
      this.rest,
      this.canDelete = true});
  final String workout;
  final ProgramExercise? initial;

  /// Записанная настройка отдыха; null — действует значение по умолчанию.
  final RestSettings? rest;
  final bool canDelete;

  @override
  State<ExerciseForm> createState() => _ExerciseFormState();
}

class _ExerciseFormState extends State<ExerciseForm> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _reps =
      TextEditingController(text: widget.initial?.repsTarget ?? '');
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  late var _type = widget.initial?.type ?? ExerciseType.strength;
  late var _sets = (widget.initial?.sets ?? 3).toDouble();
  late var _drop = widget.initial?.dropSet ?? false;
  late var _step = widget.initial?.weightStep ?? 2.5;
  String? _error;

  /// Отдых, изменённый в форме.
  RestSettings? _picked;

  RestSettings? get _rest {
    final fallback = defaultRest(_type);
    return fallback == null ? null : _picked ?? widget.rest ?? fallback;
  }

  @override
  void dispose() {
    _name.dispose();
    _reps.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Введите название');
      return;
    }
    final strength = _type == ExerciseType.strength;
    Navigator.of(context).pop(ExerciseFormResult.save(ProgramExercise(
      workout: widget.workout,
      order: widget.initial?.order ?? 0,
      name: name,
      type: _type,
      sets: _sets.round().clamp(1, 99),
      repsTarget: _reps.text.trim(),
      dropSet: strength && _drop,
      weightStep: strength ? _step : 2.5,
      note: _note.text.trim(),
    ), _rest));
  }

  List<Widget> _restFields() {
    final rest = _rest;
    if (rest == null) return const [];
    void change(RestSettings next) => setState(() => _picked = next);
    void add(int delta) => change(rest.copyWith(
        seconds: (rest.seconds + delta)
            .clamp(RestSettings.minSeconds, RestSettings.maxSeconds)));
    return [
      SwitchListTile(
        key: const Key('rest-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Отдых после «Готово»'),
        value: rest.enabled,
        onChanged: (v) => change(rest.copyWith(enabled: v)),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        enabled: rest.enabled,
        title: const Text('Длительность отдыха'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const Key('rest-minus'),
              onPressed: rest.enabled ? () => add(-RestSettings.step) : null,
              icon: const Icon(Icons.remove),
            ),
            Text(formatClock(Duration(seconds: rest.seconds)),
                style: Theme.of(context).textTheme.titleMedium),
            IconButton(
              key: const Key('rest-plus'),
              onPressed: rest.enabled ? () => add(RestSettings.step) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strength = _type == ExerciseType.strength;
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.initial == null ? 'Новое упражнение' : 'Упражнение',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              key: const Key('ex-name'),
              controller: _name,
              autofocus: widget.initial == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                  labelText: 'Название',
                  errorText: _error,
                  helperText: widget.initial == null
                      ? null
                      : 'История и графики привязаны к названию'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<ExerciseType>(
              key: const Key('ex-type'),
              showSelectedIcon: false,
              segments: [
                for (final t in ExerciseType.values)
                  ButtonSegment(value: t, label: Text(_typeLabels[t]!)),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            StepperField(
              key: const Key('stepper-sets'),
              label: 'Подходы',
              value: _sets,
              step: 1,
              integer: true,
              onChanged: (v) => setState(() => _sets = v < 1 ? 1 : v),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('ex-reps'),
              controller: _reps,
              decoration: InputDecoration(
                  labelText: switch (_type) {
                ExerciseType.strength => 'Повторы (например 8–10)',
                ExerciseType.timed => 'Секунды (например 30–45)',
                ExerciseType.cardio => 'Цель',
              }),
            ),
            if (strength) ...[
              const SizedBox(height: 12),
              StepperField(
                key: const Key('stepper-step'),
                label: 'Шаг веса, кг',
                value: _step,
                step: 0.5,
                onChanged: (v) => setState(() => _step = v <= 0 ? 0.5 : v),
              ),
              SwitchListTile(
                key: const Key('ex-drop'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Дроп-сет'),
                value: _drop,
                onChanged: (v) => setState(() => _drop = v),
              ),
            ],
            ..._restFields(),
            const SizedBox(height: 4),
            TextField(
              key: const Key('ex-note'),
              controller: _note,
              decoration: const InputDecoration(labelText: 'Заметка'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.initial != null && widget.canDelete)
                  TextButton(
                    key: const Key('ex-delete'),
                    onPressed: () =>
                        Navigator.of(context).pop(const ExerciseFormResult.remove()),
                    child: const Text('Удалить'),
                  ),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Отмена')),
                const SizedBox(width: 8),
                FilledButton(
                    key: const Key('ex-ok'),
                    onPressed: _submit,
                    child: const Text('Готово')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
