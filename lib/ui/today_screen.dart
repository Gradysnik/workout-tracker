import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers.dart';
import 'exercise_screen.dart';
import 'format.dart';
import 'program_editor_screen.dart';
import 'summary_screen.dart';

const doneColor = Color(0xFF4ADE80);
const partialColor = Color(0xFFFACC15);

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(todayProvider);
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          final report = await ref.read(syncRunnerProvider).run();
          if (report?.failure != null && context.mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(
                  content: Text(
                      'Не удалось синхронизировать: ${report!.failure}')));
          }
        },
        child: switch (data) {
          AsyncValue(:final value?) => _Body(value),
          AsyncValue(:final error?) => _Message('Не удалось открыть данные: $error'),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(24),
        children: [Text(text, textAlign: TextAlign.center)],
      );
}

class _Body extends ConsumerWidget {
  const _Body(this.data);
  final TodayData data;

  Future<void> _edit(BuildContext context, WidgetRef ref, String workout) async {
    final store = ref.read(programStoreProvider);
    final program = await store.program();
    final schedule = await store.schedule();
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProgramEditorScreen(
            program: program, schedule: schedule, focus: workout)));
  }

  /// Открывает итог; с невыполненными упражнениями сначала переспрашивает.
  /// Ничего не сохраняет: тренировку можно доделать и после этого.
  Future<void> _finish(BuildContext context, String workout) async {
    if (!data.exercises.every((e) => e.done)) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text('Есть ещё незаконченные упражнения, ты что слабак?',
              style: Theme.of(context).textTheme.titleMedium),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Да, завершить')),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Нет, доделаю')),
          ],
        ),
      );
      if (sure != true || !context.mounted) return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) =>
            WorkoutSummaryScreen(workout: workout, date: data.date)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final workout = data.workout;
    if (workout == null) return const _EmptyProgram();

    final done = data.exercises.where((e) => e.done).length;
    final choice = data.choice;
    final missed = data.manual ? null : choice?.missedWorkout;
    final subtitle = [
      formatLongDate(data.date),
      '$done из ${data.exercises.length} выполнено',
      if (!data.manual && choice!.early) 'Следующая по расписанию',
    ].join(' · ');

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        const SyncStatus(),
        Row(children: [
          Expanded(child: Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton<String>(
          tooltip: 'Выбрать тренировку',
          onSelected: (w) =>
              ref.read(selectedWorkoutProvider.notifier).select(w),
          itemBuilder: (_) => [
            for (final w in data.workouts) PopupMenuItem(value: w, child: Text(w))
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Flexible(
                  child: Text(workout,
                      key: const Key('workout-title'),
                      style: theme.textTheme.headlineSmall),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ))),
          TextButton.icon(
            key: const Key('edit-workout'),
            onPressed: () => _edit(context, ref, workout),
            icon: const Icon(Icons.edit, size: 18),
            label: const Text('Изменить'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(subtitle,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
        if (missed != null)
          Card(
            color: theme.colorScheme.tertiaryContainer,
            margin: const EdgeInsets.only(top: 12),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.history),
              title: Text('$missed не выполнена — сделать сегодня?'),
              onTap: () =>
                  ref.read(selectedWorkoutProvider.notifier).select(missed),
            ),
          ),
        const SizedBox(height: 8),
        for (final e in data.exercises) _ExerciseTile(e, data.date),
        if (data.exercises.any((e) => e.setsDone > 0))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.tonalIcon(
              key: const Key('finish-workout'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              onPressed: () => _finish(context, workout),
              icon: const Icon(Icons.flag),
              label: const Text('Завершить тренировку'),
            ),
          ),
      ],
    );
  }
}

class _ExerciseTile extends StatelessWidget {
  const _ExerciseTile(this.status, this.date);
  final ExerciseStatus status;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final e = status.exercise;
    final best = bestText(status.last);
    final subtitle = status.today.isNotEmpty
        ? [
            if (status.partial) '${status.setsDone} из ${e.sets} подходов',
            formatSets(status.today),
          ].join(' · ')
        : [targetText(e), if (best != null) 'прошлый раз $best'].join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        title: Text(e.name),
        subtitle: Text(subtitle),
        trailing: status.done
            ? const Icon(Icons.check_circle, color: doneColor)
            : status.partial
                ? const Icon(Icons.timelapse, color: partialColor)
                : const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ExerciseScreen(exercise: e, date: date))),
      ),
    );
  }
}

class _EmptyProgram extends ConsumerWidget {
  const _EmptyProgram();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SyncStatus(),
        const SizedBox(height: 48),
        const Icon(Icons.table_chart_outlined, size: 48),
        const SizedBox(height: 16),
        Text('Заполните лист «Программа» в таблице',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
            'Упражнения и расписание задаются в Google-таблице. '
            'После правки потяните этот экран вниз, чтобы обновить.',
            textAlign: TextAlign.center),
        const SizedBox(height: 16),
        if (sync != null)
          Center(
            child: FilledButton.tonal(
              onPressed: () async {
                final url = await sync.spreadsheetUrl();
                if (url != null) {
                  await launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication);
                } else if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Сначала войдите в Google в настройках')));
                }
              },
              child: const Text('Открыть таблицу'),
            ),
          ),
      ],
    );
  }
}

/// Плашка о проблемах последней синхронизации: сбой связи или доступа
/// и ошибки заполнения листов. Без неё они оставались бы незамеченными.
class SyncStatus extends ConsumerWidget {
  const SyncStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: ref.watch(syncRunnerProvider).lastReport,
      builder: (context, report, _) {
        final errors = report?.programErrors ?? const <String>[];
        if (report == null || (report.failure == null && errors.isEmpty)) {
          return const SizedBox.shrink();
        }
        final style = theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onErrorContainer);
        return Card(
          key: const Key('sync-problem'),
          color: theme.colorScheme.errorContainer,
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (report.failure != null)
                  Text(
                      'Не удалось синхронизировать. Подходы сохранены на '
                      'телефоне и уйдут в таблицу позже.\n${report.failure}',
                      style: style),
                if (errors.isNotEmpty) ...[
                  Text('Ошибки в таблице:',
                      style: style?.copyWith(fontWeight: FontWeight.bold)),
                  for (final e in errors.take(5)) Text(e, style: style),
                  if (errors.length > 5)
                    Text('…и ещё ${errors.length - 5}', style: style),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
