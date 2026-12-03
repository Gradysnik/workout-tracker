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

String _kindLabel(ActiveTimer t) =>
    t.kind == TimerKind.rest ? 'Отдых' : 'Упражнение';

/// Перерисовывается, пока на экране: остаток считается от часов.
mixin _Ticking<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
        const Duration(milliseconds: 200), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }
}

/// Идущий таймер полосой внизу: остаток, пауза, «+30 с» и «Стоп». Без таймера
/// не занимает места.
class TimerPanel extends ConsumerStatefulWidget {
  const TimerPanel({super.key, this.onStop, this.onExpand});

  /// Кто сам останавливает таймер, чтобы забрать прошедшее время.
  final VoidCallback? onStop;

  /// Разворачивает большой таймер.
  final VoidCallback? onExpand;

  @override
  ConsumerState<TimerPanel> createState() => _TimerPanelState();
}

class _TimerPanelState extends ConsumerState<TimerPanel> with _Ticking {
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
              Expanded(
                child: InkWell(
                  key: const Key('timer-expand'),
                  onTap: widget.onExpand,
                  child: Row(
                    children: [
                      Text(_kindLabel(timer),
                          style: theme.textTheme.bodyMedium),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(formatClock(left),
                            style: theme.textTheme.headlineSmall),
                      ),
                    ],
                  ),
                ),
              ),
              _PauseButton(timer),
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

class _PauseButton extends ConsumerWidget {
  const _PauseButton(this.timer, {this.large = false});
  final ActiveTimer timer;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(timerProvider.notifier);
    final running = timer.paused == null;
    final onPressed = running ? controller.pause : controller.resume;
    final icon = Icon(running ? Icons.pause : Icons.play_arrow);
    const key = Key('timer-pause');
    final tooltip = running ? 'Пауза' : 'Дальше';
    return large
        ? IconButton.filled(
            key: key,
            tooltip: tooltip,
            iconSize: 48,
            padding: const EdgeInsets.all(20),
            onPressed: onPressed,
            icon: icon)
        : IconButton(
            key: key, tooltip: tooltip, onPressed: onPressed, icon: icon);
  }
}

/// Таймер на весь экран: крупное время в убывающем кольце.
class BigTimer extends ConsumerStatefulWidget {
  const BigTimer(
      {super.key,
      required this.subtitle,
      required this.onMinimize,
      required this.onStop});

  final String subtitle;
  final VoidCallback onMinimize;
  final VoidCallback onStop;

  @override
  ConsumerState<BigTimer> createState() => _BigTimerState();
}

class _BigTimerState extends ConsumerState<BigTimer> with _Ticking {
  @override
  Widget build(BuildContext context) {
    final timer = ref.watch(timerProvider);
    if (timer == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final controller = ref.read(timerProvider.notifier);
    final left = timer.remaining(ref.read(timerClockProvider)());
    final share = timer.total > Duration.zero
        ? left.inMilliseconds / timer.total.inMilliseconds
        : 0.0;
    return Material(
      key: const Key('timer-big'),
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                key: const Key('timer-minimize'),
                tooltip: 'Свернуть',
                iconSize: 32,
                onPressed: widget.onMinimize,
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
            ),
            Text(_kindLabel(timer), style: theme.textTheme.headlineMedium),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
              child: Text(widget.subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: share.clamp(0.0, 1.0),
                          strokeWidth: 14,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                        Padding(
                          padding: const EdgeInsets.all(40),
                          child: FittedBox(
                            child: Text(formatClock(left),
                                style: theme.textTheme.displayLarge?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ])),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  FilledButton.tonal(
                    onPressed: () =>
                        controller.extend(const Duration(seconds: 30)),
                    child: const Text('+30 с'),
                  ),
                  _PauseButton(timer, large: true),
                  FilledButton.tonal(
                    onPressed: widget.onStop,
                    child: const Text('Стоп'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
