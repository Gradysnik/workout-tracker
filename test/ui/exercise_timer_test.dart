import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_tracker/domain/models.dart';
import 'package:workout_tracker/timer/timer_settings.dart';
import 'package:workout_tracker/ui/exercise_screen.dart';
import 'package:workout_tracker/ui/today_screen.dart';

import 'harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.seed();
  });
  final panel = find.byKey(const Key('timer-panel'));
  final startButton = find.byKey(const Key('timer-start'));
  String value(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key('stepper-$key-value'))).data!;
  Future<void> open(WidgetTester t, ProgramExercise e) =>
      h.pump(t, ExerciseScreen(exercise: e, date: nov(17)));
  Future<void> tapOn(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('отсчёт идёт от значения поля, по окончании поле не меняется', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    expect(find.descendant(of: panel, matching: find.text('0:40')), findsOneWidget);
    expect(startButton, findsNothing);
    await t.pump(const Duration(seconds: 41));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(value(t, 'seconds'), '40');
    expect(h.signal.calls, contains('schedule'));
  });

  testWidgets('досрочный «Стоп» подставляет прошедшие секунды', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 25));
    await tapOn(t, find.text('Стоп'));
    expect(value(t, 'seconds'), '25');
    expect(await h.journal.rowsOn(nov(17)), isEmpty);
  });

  testWidgets('кардио: прошедшее время в минутах с одним знаком', (t) async {
    await open(t, rowing);
    await tapOn(t, startButton);
    expect(find.text('5:00'), findsOneWidget);
    await t.pump(const Duration(seconds: 90));
    await tapOn(t, find.text('Стоп'));
    expect(value(t, 'minutes'), '1,5');
  });

  testWidgets('«Готово» во время отсчёта останавливает таймер и пишет прошедшее', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 25));
    await tapOn(t, find.text('Готово — подход 1'));
    expect((await h.journal.rowsOn(nov(17))).single.seconds, 25);
    expect(panel, findsNothing);
  });

  testWidgets('«Готово» во время отсчёта запускает таймер отдыха взамен', (t) async {
    await const TimerSettings(restEnabled: true).save(h.meta);
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 20));
    await tapOn(t, find.text('Готово — подход 1'));
    expect(find.descendant(of: panel, matching: find.text('Отдых')), findsOneWidget);
    await tapOn(t, startButton);
    expect(find.descendant(of: panel, matching: find.text('Упражнение')), findsOneWidget);
  });

  for (final wait in [const Duration(seconds: 10), const Duration(seconds: 90)]) {
    testWidgets('возврат на экран через ${wait.inSeconds} с: поле хранит заданное', (t) async {
      await h.pump(t, const Scaffold(body: TodayScreen()));
      h.today = nov(17);
      await h.program.replace(const [plank], const []);
      await t.pumpAndSettle();
      await tapOn(t, find.text('Планка'));
      await tapOn(t, find.byIcon(Icons.add).first);
      await tapOn(t, startButton);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pump(wait);
      await tapOn(t, find.text('Планка'));
      expect(value(t, 'seconds'), '45');
      expect(panel, wait.inSeconds < 45 ? findsOneWidget : findsNothing);
      if (wait.inSeconds < 45) await tapOn(t, find.text('Стоп'));
    });
  }

  testWidgets('«Стоп» с экрана другого упражнения сохраняет прошедшее время', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await h.program.replace(const [plank, bench], const []);
    await t.pumpAndSettle();
    await tapOn(t, find.text('Планка'));
    await tapOn(t, startButton);
    await t.pageBack();
    await t.pumpAndSettle();
    await tapOn(t, find.text('Жим гантелей лёжа'));
    await t.pump(const Duration(seconds: 25));
    await tapOn(t, find.text('Стоп'));
    await t.pageBack();
    await t.pumpAndSettle();
    await tapOn(t, find.text('Планка'));
    final shown = int.parse(value(t, 'seconds'));
    // Переходы между экранами тоже занимают доли секунды тестовых часов.
    expect(shown, inInclusiveRange(25, 28));
  });

  testWidgets('у силовых кнопки нет, при нуле она выключена', (t) async {
    await open(t, pulldown);
    expect(startButton, findsNothing);
    await h.journal.delete((await h.journal.rowsOn(nov(12)))
        .firstWhere((r) => r.exercise == plank.name).id);
    await h.program.replace(const [
      ProgramExercise(workout: wB, order: 1, name: 'Вис', type: ExerciseType.timed, sets: 1),
    ], const []);
    await open(t, (await h.program.program()).single);
    expect(t.widget<ButtonStyleButton>(startButton).onPressed, isNull);
  });
}
