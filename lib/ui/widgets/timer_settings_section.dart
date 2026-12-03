import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../timer/timer_controller.dart';
import '../../timer/timer_settings.dart';
import '../../timer/timer_signal.dart';
import '../format.dart';
import 'timer_panel.dart';

/// Настройки таймера отдыха и сигнала.
class TimerSettingsSection extends ConsumerWidget {
  const TimerSettingsSection({super.key});

  Future<bool> _permitted(TimerSignal signal) async {
    try {
      return await signal.requestPermission();
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(timerSettingsProvider).value;
    if (s == null) return const SizedBox.shrink();
    final signal = ref.watch(timerSignalProvider);
    void set(TimerSettings value) =>
        ref.read(timerSettingsProvider.notifier).set(value);
    void rest(int delta) => set(s.copyWith(
        restSeconds: (s.restSeconds + delta)
            .clamp(TimerSettings.minRest, TimerSettings.maxRest)));
    Future<void> ask() =>
        warnWithoutSignal(ScaffoldMessenger.of(context), _permitted(signal));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.timer_outlined),
          title: const Text('Таймер отдыха'),
          subtitle: const Text('Запускается после каждого подхода'),
          value: s.restEnabled,
          onChanged: (v) {
            set(s.copyWith(restEnabled: v));
            if (v) ask();
          },
        ),
        ListTile(
          leading: const SizedBox(width: 24),
          title: const Text('Длительность отдыха'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const Key('rest-minus'),
                onPressed: () => rest(-TimerSettings.restStep),
                icon: const Icon(Icons.remove),
              ),
              Text(formatClock(Duration(seconds: s.restSeconds)),
                  style: Theme.of(context).textTheme.titleMedium),
              IconButton(
                key: const Key('rest-plus'),
                onPressed: () => rest(TimerSettings.restStep),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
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
          onTap: () async {
            final messenger = ScaffoldMessenger.of(context);
            final allowed = _permitted(signal);
            await warnWithoutSignal(messenger, allowed);
            if (!await allowed) return;
            try {
              await signal.preview(s);
            } catch (_) {
              await warnWithoutSignal(messenger, Future.value(false));
            }
          },
        ),
      ],
    );
  }
}
