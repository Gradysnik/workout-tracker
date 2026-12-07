import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_tracker/domain/models.dart';
import 'package:workout_tracker/domain/rest.dart';
import 'package:workout_tracker/ui/exercise_screen.dart';
import 'package:workout_tracker/ui/today_screen.dart';

import 'harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.seed();
    await RestStore(h.meta).set(
        plank, const RestSettings(enabled: true));
  });
  final panel = timerView;
  final startButton = find.byKey(const Key('timer-start'));
  String value(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key('stepper-$key-value'))).data!;
  Future<void> open(WidgetTester t, ProgramExercise e) =>
      h.pump(t, ExerciseScreen(exercise: e, date: nov(17)));
  Future<void> tapOn(WidgetTester t, Finder f) async {
    await minimizeTimer(t);
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<List<JournalRow>> logged() => h.journal.rowsOn(nov(17));
  Future<void> expire(WidgetTester t, Duration d) async {
    await t.pump(d);
    await t.pumpAndSettle();
  }

  testWidgets('по окончании подход записывается сам и начинается отдых', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    expect(find.descendant(of: panel, matching: find.text('0:40')), findsOneWidget);
    expect(startButton, findsNothing);
    await expire(t, const Duration(seconds: 41));
    expect((await logged()).map((r) => (r.setNo, r.seconds)), [(1, 40)]);
    expect(find.textContaining('подход 2 из 3'), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Отдых')), findsOneWidget);
    expect(h.signal.plays, hasLength(1));
    await tapOn(t, find.byKey(const Key('timer-stop')));
    await expire(t, const Duration(minutes: 4));
    expect(await logged(), hasLength(1));
  });

  testWidgets('кардио записывается с ккал и заметкой, введёнными во время отсчёта', (t) async {
    await open(t, rowing);
    await tapOn(t, startButton);
    final kcal = find.descendant(
        of: find.byKey(const Key('stepper-kcal')), matching: find.byIcon(Icons.add));
    await tapOn(t, kcal);
    await t.scrollUntilVisible(find.byKey(const Key('note')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('note')), 'легко');
    await expire(t, const Duration(minutes: 6));
    final row = (await logged()).single;
    expect((row.minutes, row.kcal, row.note), (5.0, 72, 'легко'));
  });

  testWidgets('последний подход тренировки: без отдыха, открывается итог', (t) async {
    await h.program.replace(const [rowing], const []);
    await open(t, rowing);
    await tapOn(t, startButton);
    await expire(t, const Duration(minutes: 6));
    expect(find.byKey(const Key('summary-title')), findsOneWidget);
    expect(panel, findsNothing);
  });

  testWidgets('пауза замораживает отсчёт, «Дальше» продолжает', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 10));
    await tapOn(t, find.byKey(const Key('timer-pause')));
    expect(h.signal.screenOn, isFalse);
    await expire(t, const Duration(minutes: 5));
    expect(find.descendant(of: panel, matching: find.text('0:30')), findsOneWidget);
    expect(await logged(), isEmpty);
    await tapOn(t, find.byKey(const Key('timer-pause')));
    expect(h.signal.screenOn, isTrue);
    await expire(t, const Duration(seconds: 31));
    expect((await logged()).single.seconds, 40);
  });

  testWidgets('«+30 с» и «Стоп» на паузе', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 10));
    await tapOn(t, find.byKey(const Key('timer-pause')));
    await tapOn(t, find.byKey(const Key('timer-extend')));
    expect(find.descendant(of: panel, matching: find.text('1:00')), findsOneWidget);
    await t.pump(const Duration(minutes: 2));
    await tapOn(t, find.byKey(const Key('timer-stop')));
    expect(value(t, 'seconds'), '10');
  });

  testWidgets('досрочный «Стоп» подставляет прошедшие секунды', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 25));
    await tapOn(t, find.byKey(const Key('timer-stop')));
    expect(value(t, 'seconds'), '25');
    expect(await h.journal.rowsOn(nov(17)), isEmpty);
  });

  testWidgets('кардио: прошедшее время в минутах с одним знаком', (t) async {
    await open(t, rowing);
    await tapOn(t, startButton);
    expect(find.text('5:00'), findsOneWidget);
    await t.pump(const Duration(seconds: 90));
    await tapOn(t, find.byKey(const Key('timer-stop')));
    expect(value(t, 'minutes'), '1,5');
  });

  testWidgets('«Готово» во время отсчёта останавливает таймер и пишет прошедшее', (t) async {
    await RestStore(h.meta).set(plank, const RestSettings());
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 25));
    await tapOn(t, find.text('Готово — подход 1'));
    expect((await h.journal.rowsOn(nov(17))).single.seconds, 25);
    expect(panel, findsNothing);
  });

  testWidgets('«Готово» во время отсчёта запускает таймер отдыха взамен', (t) async {
    await RestStore(h.meta).set(plank, const RestSettings(enabled: true));
    await open(t, plank);
    await tapOn(t, startButton);
    await t.pump(const Duration(seconds: 20));
    await tapOn(t, find.text('Готово — подход 1'));
    expect(find.descendant(of: panel, matching: find.text('Отдых')), findsOneWidget);
    await tapOn(t, startButton);
    expect(find.descendant(of: panel, matching: find.text('подход 2')), findsOneWidget);
  });

  for (final wait in [const Duration(seconds: 10), const Duration(seconds: 50)]) {
    testWidgets('уход с экрана на ${wait.inSeconds} с: отсчёт идёт и записывается', (t) async {
      await h.pump(t, const Scaffold(body: TodayScreen()));
      await h.program.replace(const [plank], const []);
      await t.pumpAndSettle();
      await tapOn(t, find.text('Планка'));
      await tapOn(t, find.byIcon(Icons.add).first);
      await tapOn(t, startButton);
      await minimizeTimer(t);
      await t.pageBack();
      await t.pumpAndSettle();
      await expire(t, wait);
      await tapOn(t, find.text('Планка'));
      if (wait.inSeconds < 45) {
        expect(value(t, 'seconds'), '45');
        expect(panel, findsOneWidget);
        await tapOn(t, find.byKey(const Key('timer-stop')));
      } else {
        expect((await logged()).single.seconds, 45);
        expect(find.textContaining('подход 2 из 3'), findsOneWidget);
      }
    });
  }

  testWidgets('«Стоп» с экрана другого упражнения сохраняет прошедшее время', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await h.program.replace(const [plank, bench], const []);
    await t.pumpAndSettle();
    await tapOn(t, find.text('Планка'));
    await tapOn(t, startButton);
    await minimizeTimer(t);
    await t.pageBack();
    await t.pumpAndSettle();
    await tapOn(t, find.text('Жим гантелей лёжа'));
    await t.pump(const Duration(seconds: 25));
    await tapOn(t, find.byKey(const Key('timer-stop')));
    await minimizeTimer(t);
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

  Future<void> lifecycle(WidgetTester t, List<AppLifecycleState> states) async {
    for (final s in states) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  const hidden = [AppLifecycleState.inactive, AppLifecycleState.hidden];
  const visible = [AppLifecycleState.inactive, AppLifecycleState.resumed];

  testWidgets('планка с погашенным экраном: два уведомления и правильный остаток отдыха', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await lifecycle(t, hidden);
    expect(h.signal.alerts.map((a) => a.title), ['Время вышло: Планка', 'Отдых окончен']);
    expect(h.signal.alerts[1].at.difference(h.signal.alerts[0].at),
        const Duration(minutes: 3));
    await t.pump(const Duration(seconds: 100));
    await lifecycle(t, visible);
    await t.pumpAndSettle();
    expect((await logged()).single.seconds, 40);
    expect(find.descendant(of: panel, matching: find.text('Отдых')), findsOneWidget);
    // 40 с планки и 180 с отдыха, прошло чуть больше 100 с.
    final left = find.descendant(of: panel, matching: find.textContaining(RegExp(r'^1:5|^2:0')));
    expect(left, findsOneWidget);
    expect(h.signal.plays, isEmpty);
    await tapOn(t, find.byKey(const Key('timer-stop')));
  });

  testWidgets('последний подход тренировки: второго уведомления нет', (t) async {
    await h.program.replace(const [rowing], const []);
    await open(t, rowing);
    await tapOn(t, startButton);
    await lifecycle(t, hidden);
    expect(h.signal.alerts.map((a) => a.title), ['Время вышло: Гребной тренажёр']);
    await lifecycle(t, visible);
    await tapOn(t, find.byKey(const Key('timer-stop')));
  });

  testWidgets('без разрешения — предупреждение при запуске', (t) async {
    h.signal.permission = false;
    await open(t, plank);
    await tapOn(t, startButton);
    expect(find.text('Сигнала в фоне не будет'), findsOneWidget);
    await tapOn(t, find.byKey(const Key('timer-stop')));
  });

  Finder panelText(String text) =>
      find.descendant(of: panel, matching: find.text(text));

  testWidgets('после отдыха сам начинается следующий подход — до последнего', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    for (var set = 1; set <= 3; set++) {
      await expire(t, const Duration(seconds: 41));
      expect(await logged(), hasLength(set));
      expect(panelText('Отдых'), findsOneWidget);
      await expire(t, const Duration(seconds: 180));
      expect(panelText('подход ${set + 1}'),
          set < 3 ? findsOneWidget : findsNothing);
    }
    await expire(t, const Duration(minutes: 5));
    expect((await logged()).map((r) => (r.setNo, r.seconds)),
        [(1, 40), (2, 40), (3, 40)]);
  });

  testWidgets('с погашенным экраном следующий подход не начинается', (t) async {
    await open(t, plank);
    await tapOn(t, startButton);
    await expire(t, const Duration(seconds: 41));
    await lifecycle(t, hidden);
    await t.pump(const Duration(seconds: 200));
    await lifecycle(t, visible);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    await expire(t, const Duration(minutes: 2));
    expect(await logged(), hasLength(1));
  });

  testWidgets('на другом экране следующий подход не начинается', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await h.program.replace(const [plank, bench], const []);
    await t.pumpAndSettle();
    await tapOn(t, find.text('Планка'));
    await tapOn(t, startButton);
    await expire(t, const Duration(seconds: 41));
    await minimizeTimer(t);
    await t.pageBack();
    await t.pumpAndSettle();
    await expire(t, const Duration(seconds: 200));
    await expire(t, const Duration(minutes: 2));
    expect(await logged(), hasLength(1));
    expect(h.signal.screenOn, isFalse);
  });

  testWidgets('отдых после ручного «Готово» подход не запускает', (t) async {
    await RestStore(h.meta).set(plank, const RestSettings(enabled: true));
    await open(t, plank);
    await tapOn(t, find.text('Готово без таймера'));
    await expire(t, const Duration(seconds: 200));
    expect(panel, findsNothing);
  });

  testWidgets('после кардио отдыха нет, и уведомление о нём не планируется', (t) async {
    await open(t, rowing);
    await tapOn(t, startButton);
    await lifecycle(t, hidden);
    expect(h.signal.alerts, hasLength(1));
    await lifecycle(t, visible);
    await expire(t, const Duration(minutes: 6));
    expect(await logged(), hasLength(1));
    expect(panel, findsNothing);
  });

  testWidgets('с выключенным отдыхом планка только записывается', (t) async {
    await RestStore(h.meta).set(plank, const RestSettings(enabled: false));
    await open(t, plank);
    await tapOn(t, startButton);
    await lifecycle(t, hidden);
    expect(h.signal.alerts, hasLength(1));
    await lifecycle(t, visible);
    await expire(t, const Duration(seconds: 41));
    expect(await logged(), hasLength(1));
    expect(panel, findsNothing);
  });
}
