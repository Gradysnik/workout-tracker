import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/exercise_key.dart';
import '../../domain/models.dart';
import '../../domain/rest.dart';
import '../../providers.dart';
import '../../timer/timer_controller.dart';
import '../format.dart';
import 'timer_panel.dart';

/// Настройки отдыха упражнения; null — отдыха не бывает или ещё не прочитаны.
RestSettings? watchRest(WidgetRef ref, ProgramExercise e) {
  final fallback = defaultRest(e.type);
  final entries = ref.watch(restEntriesProvider).value;
  if (fallback == null || entries == null) return null;
  return entries[exerciseKey(e.name)]?.settings ?? fallback;
}

void saveRest(WidgetRef ref, ProgramExercise e, RestSettings s) {
  ref.read(restStoreProvider).set(e, s);
  ref.read(syncRunnerProvider).schedule();
}

/// Включает или выключает запуск после «Готово»; при включении спрашивает
/// разрешение на уведомления.
void setRestAuto(BuildContext context, WidgetRef ref, ProgramExercise e,
    RestSettings s, bool auto) {
  saveRest(ref, e, s.copyWith(auto: auto));
  if (auto) {
    warnWithoutSignal(ScaffoldMessenger.of(context),
        ref.read(timerProvider.notifier).askPermission());
  }
}

class RestSettingsSheet extends ConsumerWidget {
  const RestSettingsSheet(this.exercise, {super.key});
  final ProgramExercise exercise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = watchRest(ref, exercise);
    if (s == null) return const SizedBox.shrink();
    void change(int delta) => saveRest(
        ref,
        exercise,
        s.copyWith(
            seconds: (s.seconds + delta)
                .clamp(RestSettings.minSeconds, RestSettings.maxSeconds)));
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(exercise.name,
                style: Theme.of(context).textTheme.titleMedium),
          ),
          SwitchListTile(
            key: const Key('rest-enabled'),
            title: const Text('Отдых после подхода'),
            value: s.enabled,
            onChanged: (v) => saveRest(ref, exercise, s.copyWith(enabled: v)),
          ),
          ListTile(
            enabled: s.enabled,
            title: const Text('Длительность'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('rest-minus'),
                  onPressed:
                      s.enabled ? () => change(-RestSettings.step) : null,
                  icon: const Icon(Icons.remove),
                ),
                Text(formatClock(Duration(seconds: s.seconds)),
                    style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  key: const Key('rest-plus'),
                  onPressed: s.enabled ? () => change(RestSettings.step) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('Запускать после «Готово»'),
            value: s.auto,
            onChanged: s.enabled
                ? (v) => setRestAuto(context, ref, exercise, s, v)
                : null,
          ),
        ],
      ),
    );
  }
}
