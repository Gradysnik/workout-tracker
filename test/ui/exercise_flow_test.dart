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
  });

  final big = find.byKey(const Key('timer-big'));
  final startButton = find.byKey(const Key('timer-start'));
  Finder inBig(String text) =>
      find.descendant(of: big, matching: find.text(text));

  Future<void> open(WidgetTester t, ProgramExercise e) =>
      h.pump(t, ExerciseScreen(exercise: e, date: nov(17)));

  Future<void> tapOn(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 600));
  }

  Future<void> tapText(WidgetTester t, String text) =>
      tapOn(t, find.text(text));

  Future<List<JournalRow>> logged(ProgramExercise e) async => [
        for (final r in await h.journal.rowsOn(nov(17)))
          if (r.exercise == e.name) r
      ];

  Future<void> logSets(ProgramExercise e, int count) async {
    for (var i = 1; i <= count; i++) {
      await h.journal.upsert(jr(17, e, i, w: 60, r: 10));
    }
  }

  /// Название упражнения, открытого сейчас.
  String shown(WidgetTester t) =>
      t.widget<ExerciseScreen>(find.byType(ExerciseScreen)).exercise.name;

  group('автопереход', () {
    testWidgets('после последнего подхода открывается следующее', (t) async {
      await logSets(pulldown, 3);
      await h.journal.upsert(jr(17, rowing, 1, m: 5, k: 70));
      await open(t, pulldown);
      await tapText(t, 'Готово — подход 4');
      expect(shown(t), seatedRow.name);
    });

    testWidgets('отдых прошлого идёт на весь экран с подписью «Дальше»',
        (t) async {
      await RestStore(h.meta).set(pulldown, const RestSettings(enabled: true));
      await logSets(pulldown, 3);
      await h.journal.upsert(jr(17, rowing, 1, m: 5, k: 70));
      await open(t, pulldown);
      await tapText(t, 'Готово — подход 4');
      expect(shown(t), seatedRow.name);
      expect(inBig('Отдых'), findsOneWidget);
      expect(inBig('Дальше: ${seatedRow.name}'), findsOneWidget);
    });

    testWidgets('пропущенное идёт раньше следующего по плану', (t) async {
      await logSets(pulldown, 3);
      await open(t, pulldown);
      await tapText(t, 'Готово — подход 4');
      expect(shown(t), rowing.name);
    });

    testWidgets('двойное касание не пишет подход следующему упражнению',
        (t) async {
      await logSets(pulldown, 3);
      await h.journal.upsert(jr(17, rowing, 1, m: 5, k: 70));
      await open(t, pulldown);
      await t.ensureVisible(find.text('Готово — подход 4'));
      await t.tap(find.text('Готово — подход 4'));
      // Не дольше защиты от двойного касания.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.tap(find.text('Готово — подход 1'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(await logged(seatedRow), isEmpty);
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('лишний подход выполненного упражнения не уводит', (t) async {
      await logSets(pulldown, 4);
      await open(t, pulldown);
      await tapText(t, 'Готово — подход 5');
      expect(shown(t), pulldown.name);
    });

    testWidgets('отсчитанный последний подход тоже переводит дальше',
        (t) async {
      await RestStore(h.meta).set(plank, const RestSettings(enabled: true));
      await h.journal.upsert(jr(17, plank, 1, s: 40));
      await h.journal.upsert(jr(17, plank, 2, s: 40));
      await open(t, plank);
      await tapOn(t, startButton);
      await t.pump(const Duration(seconds: 41));
      await t.pumpAndSettle();
      expect(shown(t), bench.name);
      expect(inBig('Дальше: ${bench.name}'), findsOneWidget);
    });
  });

  group('дроп-часть', () {
    testWidgets('«Готово + дроп» открывает часть и откладывает отдых',
        (t) async {
      await RestStore(h.meta).set(seatedRow, const RestSettings(enabled: true));
      await open(t, seatedRow);
      expect(find.text('+ часть дроп-сета'), findsNothing);
      await tapText(t, 'Готово + дроп');
      expect(await logged(seatedRow), hasLength(1));
      expect(timerView, findsNothing);
      await tapText(t, 'Готово — дроп-часть 2');
      expect((await logged(seatedRow)).map((r) => (r.setNo, r.partNo)),
          [(1, 1), (1, 2)]);
      expect(big, findsOneWidget);
    });

    testWidgets('«Готово + ещё часть» оставляет форму следующей части',
        (t) async {
      await open(t, seatedRow);
      await tapText(t, 'Готово + дроп');
      await tapText(t, 'Готово + ещё часть');
      expect(find.text('Готово — дроп-часть 3'), findsOneWidget);
    });

    testWidgets('отказ после «Готово + дроп» заканчивает подход', (t) async {
      await RestStore(h.meta).set(seatedRow, const RestSettings(enabled: true));
      await open(t, seatedRow);
      await tapText(t, 'Готово + дроп');
      await tapText(t, 'К подходу 2');
      expect(big, findsOneWidget);
    });

    testWidgets('на последнем подходе переход ждёт дроп-часть', (t) async {
      await h.journal.upsert(jr(17, rowing, 1, m: 5, k: 70));
      await logSets(pulldown, 4);
      await logSets(seatedRow, 3);
      await h.journal.delete((await h.journal.rowsOn(nov(10)))
          .firstWhere((r) => r.partNo == 2)
          .id);
      await h.program.replace(const [rowing, pulldown, seatedRow, hammers], const []);
      await open(t, seatedRow);
      await tapText(t, 'Готово + дроп');
      expect(shown(t), seatedRow.name);
      await tapText(t, 'Готово — дроп-часть 2');
      expect(shown(t), hammers.name);
    });

    testWidgets('правка записи не теряет открытую дроп-часть', (t) async {
      await open(t, seatedRow);
      await tapText(t, 'Готово + дроп');
      await tapText(t, '40×10');
      await tapText(t, 'Сохранить');
      expect(find.text('Готово — дроп-часть 2'), findsOneWidget);
    });
  });

  group('жесты', () {
    Future<void> swipe(WidgetTester t, double dx) async {
      await t.flingFrom(const Offset(216, 200), Offset(dx, 0), 1000);
      await t.pumpAndSettle();
    }

    testWidgets('влево — следующее, вправо — предыдущее, без круга', (t) async {
      await open(t, rowing);
      expect(find.text('1 из 3'), findsOneWidget);
      await swipe(t, 300);
      expect(shown(t), rowing.name);
      await swipe(t, -300);
      expect(shown(t), pulldown.name);
      expect(find.text('2 из 3'), findsOneWidget);
      await swipe(t, -300);
      await swipe(t, -300);
      expect(shown(t), seatedRow.name);
      await swipe(t, 300);
      expect(shown(t), pulldown.name);
    });

    testWidgets('под большим таймером свайп не листает', (t) async {
      await open(t, plank);
      await tapOn(t, startButton);
      await swipe(t, -300);
      expect(shown(t), plank.name);
      await tapOn(t, find.byKey(const Key('timer-stop')));
    });

    Future<void> openFromToday(WidgetTester t) async {
      await h.pump(t, const Scaffold(body: TodayScreen()));
      await t.tap(find.text(pulldown.name));
      await t.pumpAndSettle();
    }

    testWidgets('оттягивание вниз от верха возвращает на «Сегодня»', (t) async {
      await openFromToday(t);
      await t.drag(find.byKey(const Key('exercise-list')), const Offset(0, 300));
      await t.pumpAndSettle();
      expect(find.byType(ExerciseScreen), findsNothing);
      expect(find.byType(TodayScreen), findsOneWidget);
    });

    testWidgets('прокрутка вверх из середины списка не выкидывает', (t) async {
      await openFromToday(t);
      // Низкий экран, чтобы список точно прокручивался.
      t.view.physicalSize = const Size(1080, 1400);
      await t.pumpAndSettle();
      final list = find.byKey(const Key('exercise-list'));
      await t.drag(list, const Offset(0, -300));
      await t.pumpAndSettle();
      expect(
          t.state<ScrollableState>(find
                  .descendant(of: list, matching: find.byType(Scrollable))
                  .first)
              .position
              .pixels,
          greaterThan(0));
      await t.drag(list, const Offset(0, 900));
      await t.pumpAndSettle();
      expect(find.byType(ExerciseScreen), findsOneWidget);
    });
  });

  group('«Старт» и «Готово»', () {
    testWidgets('до отсчёта главная — «Старт»', (t) async {
      await open(t, plank);
      expect(t.widget(startButton), isA<FilledButton>());
      expect(find.widgetWithText(OutlinedButton, 'Готово без таймера'),
          findsOneWidget);
    });

    testWidgets('после «Стоп» главная — «Готово»', (t) async {
      await open(t, plank);
      await tapOn(t, startButton);
      await t.pump(const Duration(seconds: 10));
      await tapOn(t, find.byKey(const Key('timer-stop')));
      expect(t.widget(startButton), isA<OutlinedButton>());
      expect(find.widgetWithText(FilledButton, 'Готово — подход 1'),
          findsOneWidget);
    });
  });
}

const hammers = ProgramExercise(
    workout: wA,
    order: 4,
    name: 'Молотки',
    type: ExerciseType.strength,
    sets: 3);
