import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../timer/timer_controller.dart';
import '../format.dart';

const noSignalMessage = 'Сигнала в фоне не будет';

/// Предупреждает, если уведомления в фоне не разрешены.
Future<void> warnWithoutSignal(
    ScaffoldMessengerState messenger, Future<bool> permitted) async {
  if (await permitted || !messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text(noSignalMessage)));
}

/// Идущий таймер: остаток, пауза, «+30 с» и «Стоп». Без таймера не занимает места.
class TimerPanel extends ConsumerStatefulWidget {
  const TimerPanel({super.key, this.onStop});

  /// Кто сам останавливает таймер, чтобы забрать прошедшее время.
  final VoidCallback? onStop;

  @override
  ConsumerState<TimerPanel> createState() => _TimerPanelState();
}

class _TimerPanelState extends ConsumerState<TimerPanel> {
  late final Timer _tick = Timer.periodic(
      const Duration(milliseconds: 200), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timer = ref.watch(timerProvider);
    if (timer == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final controller = ref.read(timerProvider.notifier);
    final left = timer.remaining(ref.read(timerClockProvider)());
    return Material(
      key: const Key('timer-panel'),
      color: theme.colorScheme.primaryContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Text(timer.kind == TimerKind.rest ? 'Отдых' : 'Упражнение',
                  style: theme.textTheme.bodyMedium),
              const SizedBox(width: 12),
              Expanded(
                child: Text(formatClock(left),
                    style: theme.textTheme.headlineSmall),
              ),
              IconButton(
                key: const Key('timer-pause'),
                tooltip: timer.paused == null ? 'Пауза' : 'Дальше',
                onPressed:
                    timer.paused == null ? controller.pause : controller.resume,
                icon: Icon(
                    timer.paused == null ? Icons.pause : Icons.play_arrow),
              ),
              TextButton(
                onPressed: () => controller.extend(const Duration(seconds: 30)),
                child: const Text('+30 с'),
              ),
              TextButton(
                onPressed: widget.onStop ?? controller.stop,
                child: const Text('Стоп'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
