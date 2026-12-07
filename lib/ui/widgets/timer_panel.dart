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

/// Идущий таймер полосой внизу: остаток, «+30 с», пауза и «Стоп». Без таймера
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
              _TimerButtons(
                  timer: timer, onStop: widget.onStop ?? controller.stop),
            ],
          ),
        ),
      ),
    );
  }
}

/// «+30 с», пауза и «Стоп» одного вида. [large] — крупные, с подписями.
class _TimerButtons extends ConsumerWidget {
  const _TimerButtons(
      {required this.timer, required this.onStop, this.large = false});
  final ActiveTimer timer;
  final VoidCallback onStop;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(timerProvider.notifier);
    final running = timer.paused == null;
    final buttons = [
      _RoundButton(
          key: const Key('timer-extend'),
          icon: Icons.more_time,
          label: '+30 с',
          large: large,
          onPressed: () => controller.extend(const Duration(seconds: 30))),
      _RoundButton(
          key: const Key('timer-pause'),
          icon: running ? Icons.pause : Icons.play_arrow,
          label: running ? 'Пауза' : 'Дальше',
          large: large,
          main: true,
          onPressed: running ? controller.pause : controller.resume),
      _RoundButton(
          key: const Key('timer-stop'),
          icon: Icons.stop,
          label: 'Стоп',
          large: large,
          onPressed: onStop),
    ];
    return Row(
      mainAxisSize: large ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: buttons,
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(
      {super.key,
      required this.icon,
      required this.label,
      required this.onPressed,
      required this.large,
      this.main = false});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool large;

  /// Средняя кнопка — крупнее и ярче соседних.
  final bool main;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = main ? scheme.primary : scheme.secondaryContainer;
    final ink = main ? scheme.onPrimary : scheme.onSecondaryContainer;
    if (!large) {
      return IconButton(
        tooltip: label,
        style: IconButton.styleFrom(
            backgroundColor: fill, foregroundColor: ink),
        onPressed: onPressed,
        icon: Icon(icon),
      );
    }
    final size = main ? 88.0 : 64.0;
    // Касаются и значка, и подписи под ним.
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 88,
              child: Center(
                child: Container(
                  width: size,
                  height: size,
                  decoration:
                      BoxDecoration(color: fill, shape: BoxShape.circle),
                  child: Icon(icon, color: ink, size: main ? 48 : 30),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}

/// Таймер на весь экран: крупное время в убывающем кольце.
class BigTimer extends ConsumerStatefulWidget {
  const BigTimer(
      {super.key,
      required this.title,
      required this.subtitle,
      required this.onMinimize,
      required this.onStop});

  final String title;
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(widget.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium),
            ),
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
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: _TimerButtons(
                  timer: timer, onStop: widget.onStop, large: true),
            ),
          ],
        ),
      ),
    );
  }
}
