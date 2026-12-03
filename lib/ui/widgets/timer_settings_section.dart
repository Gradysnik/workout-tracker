import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../timer/timer_controller.dart';
import '../../timer/timer_settings.dart';
import '../../timer/timer_signal.dart';

/// Настройки сигнала таймеров. Отдых настраивается в самом упражнении.
class TimerSettingsSection extends ConsumerWidget {
  const TimerSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(timerSettingsProvider).value;
    if (s == null) return const SizedBox.shrink();
    final signal = ref.watch(timerSignalProvider);
    void set(TimerSettings value) =>
        ref.read(timerSettingsProvider.notifier).set(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.volume_up_outlined),
          title: const Text('Звук'),
          value: s.sound,
          onChanged: (v) => set(s.copyWith(sound: v)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<AlertTone>(
            segments: [
              for (final t in AlertTone.values)
                ButtonSegment(value: t, label: Text(t.label)),
            ],
            selected: {s.tone},
            onSelectionChanged: s.sound
                ? (v) => set(s.copyWith(tone: v.single))
                : null,
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.vibration),
          title: const Text('Вибрация'),
          value: s.vibration,
          onChanged: (v) => set(s.copyWith(vibration: v)),
        ),
        ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: const Text('Проверить сигнал'),
          subtitle: const Text('Громкость — как у музыки. С погашенным экраном '
              'вместо этого придёт уведомление'),
          onTap: () async {
            try {
              await signal.play(s);
            } catch (_) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Не удалось подать сигнал')));
            }
          },
        ),
      ],
    );
  }
}
