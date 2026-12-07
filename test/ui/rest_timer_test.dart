import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_tracker/domain/models.dart';
import 'package:workout_tracker/domain/rest.dart';
import 'package:workout_tracker/sheets/sheet_codec.dart';
import 'package:workout_tracker/sheets/sync_service.dart';
import 'package:workout_tracker/ui/exercise_screen.dart';

import '../sheets/fake_gateway.dart';
import 'harness.dart';

const single = ProgramExercise(
    workout: wA, order: 1, name: 'Жим', type: ExerciseType.strength, sets: 1);

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.seed();
  });
  final panel = timerView;
  Future<void> enable() async {
    final rest = RestStore(h.meta);
    for (final e in [pulldown, seatedRow, single]) {
      await rest.set(e, const RestSettings(enabled: true));
    }
  }
  Future<void> open(WidgetTester t, ProgramExercise e) =>
      h.pump(t, ExerciseScreen(exercise: e, date: nov(17)));
  Future<void> tapText(WidgetTester t, String text) async {
    await minimizeTimer(t);
    await t.ensureVisible(find.text(text));
    await t.tap(find.text(text));
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 600));
  }

  testWidgets('по умолчанию отдых выключен', (t) async {
    await open(t, pulldown);
    await tapText(t, 'Готово — подход 1');
    expect(panel, findsNothing);
    expect(h.signal.calls, isEmpty);
  });

  testWidgets('запускается после «Готово», идёт, продлевается и останавливается', (t) async {
    await enable();
    await open(t, pulldown);
    await t.tap(find.text('Готово — подход 1'));
    await t.pumpAndSettle();
    expect(find.descendant(of: panel, matching: find.text('3:00')), findsOneWidget);
    await t.pump(const Duration(seconds: 60));
    expect(find.text('2:00'), findsOneWidget);
    await t.tap(find.byKey(const Key('timer-extend')));
    await t.pump();
    expect(find.text('2:30'), findsOneWidget);
    await t.tap(find.byKey(const Key('timer-stop')));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(h.signal.plays, isEmpty);
  });

  testWidgets('панель переживает переход к другому упражнению и гаснет в конце', (t) async {
    await enable();
    await open(t, pulldown);
    await tapText(t, 'Готово — подход 1');
    await t.ensureVisible(find.byKey(const Key('next-exercise')));
    await t.tap(find.byKey(const Key('next-exercise')));
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    await t.pump(const Duration(minutes: 4));
    expect(panel, findsNothing);
  });

  testWidgets('не запускается при правке подхода', (t) async {
    await enable();
    await h.journal.upsert(jr(17, pulldown, 1, w: 60, r: 10));
    await open(t, pulldown);
    await tapText(t, '60×10');
    await tapText(t, 'Сохранить');
    expect(panel, findsNothing);
  });

  testWidgets('не запускается, когда тренировка закончена', (t) async {
    await enable();
    await h.program.replace(const [single], const []);
    await open(t, single);
    await tapText(t, 'Готово — подход 1');
    expect(find.byKey(const Key('summary-title')), findsOneWidget);
    expect(h.signal.calls, isEmpty);
  });

  for (final finishBy in ['Готово — дроп-часть 2', 'Без дроп-части']) {
    testWidgets('ждёт запланированную дроп-часть: «$finishBy»', (t) async {
      await enable();
      for (var i = 1; i <= 3; i++) {
        await h.journal.upsert(jr(17, seatedRow, i, w: 60, r: 10));
      }
      await open(t, seatedRow);
      await tapText(t, 'Готово — подход 4');
      expect(panel, findsNothing);
      await tapText(t, finishBy);
      expect(panel, findsOneWidget);
    });
  }

  testWidgets('отказ от открытой вручную дроп-части не перезапускает отдых', (t) async {
    await enable();
    for (var i = 1; i <= 3; i++) {
      await h.journal.upsert(jr(17, seatedRow, i, w: 60, r: 10));
    }
    await h.journal.delete((await h.journal.rowsOn(nov(10)))
        .firstWhere((r) => r.partNo == 2)
        .id);
    await h.program.replace(const [seatedRow, pulldown], const []);
    await h.journal.upsert(jr(17, seatedRow, 4, w: 60, r: 10));
    await open(t, seatedRow);
    await tapText(t, '+ часть дроп-сета');
    await tapText(t, 'Без дроп-части');
    expect(find.text('Готово — подход 5'), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('3:00')), findsNothing);
  });

  Future<void> openForm(WidgetTester t) async {
    await t.tap(find.byKey(const Key('edit-exercise')));
    await t.pumpAndSettle();
  }

  Future<void> tapInForm(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<ProgramExercise> inProgram(String name) async =>
      (await h.program.program()).singleWhere((e) => e.name == name);

  testWidgets('на экране упражнения нет строки отдыха и ручного запуска', (t) async {
    await enable();
    await open(t, pulldown);
    expect(find.textContaining('Отдых'), findsNothing);
    expect(find.byKey(const Key('rest-start')), findsNothing);
    expect(find.byKey(const Key('rest-auto')), findsNothing);
  });

  testWidgets('отдых включается в «Изменить» и стартует после «Готово»', (t) async {
    await open(t, pulldown);
    await openForm(t);
    expect(find.text('3:00'), findsOneWidget);
    await tapInForm(t, find.byKey(const Key('rest-enabled')));
    await tapInForm(t, find.byKey(const Key('rest-minus')));
    await tapInForm(t, find.byKey(const Key('ex-ok')));
    expect(await RestStore(h.meta).of(pulldown),
        const RestSettings(enabled: true, seconds: 175));
    expect((await RestStore(h.meta).of(seatedRow))!.enabled, isFalse);
    expect(h.signal.calls, ['permission']);
    await t.tap(find.text('Готово — подход 1'));
    await t.pumpAndSettle();
    expect(find.descendant(of: panel, matching: find.text('2:55')), findsOneWidget);
  });

  testWidgets('«Отмена» в форме ничего не меняет', (t) async {
    await open(t, pulldown);
    await openForm(t);
    await tapInForm(t, find.byKey(const Key('rest-enabled')));
    await tapInForm(t, find.text('Отмена'));
    expect(await RestStore(h.meta).entries(), isEmpty);
  });

  testWidgets('«Изменить» меняет упражнение в программе и на экране', (t) async {
    await open(t, pulldown);
    await openForm(t);
    expect(find.byKey(const Key('ex-delete')), findsNothing);
    await tapInForm(
        t,
        find.descendant(
            of: find.byKey(const Key('stepper-sets')),
            matching: find.byIcon(Icons.add)));
    await tapInForm(t, find.byKey(const Key('ex-ok')));
    expect((await inProgram(pulldown.name)).sets, 5);
    expect(find.textContaining('подход 1 из 5'), findsOneWidget);
    expect(await RestStore(h.meta).entries(), isEmpty);
    expect(await h.program.schedule(), hasLength(3));
    expect(await h.program.program(), hasLength(6));
  });

  testWidgets('переименование переносит настройку отдыха', (t) async {
    await enable();
    await open(t, pulldown);
    await openForm(t);
    await t.enterText(find.byKey(const Key('ex-name')), 'Тяга сверху');
    await tapInForm(t, find.byKey(const Key('ex-ok')));
    expect(find.text('Тяга сверху'), findsOneWidget);
    final renamed = await inProgram('Тяга сверху');
    expect(renamed.order, pulldown.order);
    expect((await RestStore(h.meta).of(renamed))!.enabled, isTrue);
  });

  testWidgets('занятое название не сохраняется', (t) async {
    await open(t, pulldown);
    await openForm(t);
    await t.enterText(find.byKey(const Key('ex-name')), seatedRow.name);
    await tapInForm(t, find.byKey(const Key('ex-ok')));
    expect(find.textContaining('уже есть'), findsOneWidget);
    expect((await inProgram(pulldown.name)).sets, 4);
  });

  testWidgets('упражнение, которого нет в программе, изменить нельзя', (t) async {
    await h.program.replace(const [seatedRow], const []);
    await open(t, pulldown);
    await openForm(t);
    expect(find.textContaining('нет в программе'), findsOneWidget);
    expect(find.byKey(const Key('ex-name')), findsNothing);
  });

  testWidgets('у планки по умолчанию отдых 0:20', (t) async {
    await open(t, plank);
    await openForm(t);
    expect(find.text('0:20'), findsOneWidget);
  });

  testWidgets('у кардио настроек отдыха нет', (t) async {
    await open(t, rowing);
    await openForm(t);
    expect(find.byKey(const Key('rest-enabled')), findsNothing);
    await tapInForm(t, find.byKey(const Key('ex-ok')));
    await tapText(t, 'Готово без таймера');
    expect(panel, findsNothing);
  });

  testWidgets('со входом в Google правка уходит в таблицу, при сбое ничего не меняется', (t) async {
    final gw = FakeSheetsGateway();
    h.sync = SyncService(gw, h.journal, h.program, h.meta);
    await h.sync!.savePlan(await h.program.program(), await h.program.schedule());
    await open(t, plank);
    await tapOn(t, find.byKey(const Key('timer-start')));
    await minimizeTimer(t);
    Future<void> rename() async {
      await openForm(t);
      await t.enterText(find.byKey(const Key('ex-name')), 'Боковая планка');
      await tapInForm(t, find.byKey(const Key('ex-ok')));
    }

    gw.offline = true;
    await rename();
    expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
    expect(await inProgram(plank.name), isNotNull);
    expect(panel, findsOneWidget);
    gw.offline = false;
    await rename();
    expect(gw.only[programSheet]!.map((r) => r.length > 2 ? r[2] : null),
        contains('Боковая планка'));
    expect(await inProgram('Боковая планка'), isNotNull);
    // Отсчёт под старым названием остановлен.
    expect(panel, findsNothing);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
  });

  testWidgets('заметка — в самом низу', (t) async {
    await open(t, pulldown);
    await t.scrollUntilVisible(find.byKey(const Key('note')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    expect(t.getCenter(find.byKey(const Key('note'))).dy,
        greaterThan(t.getCenter(find.byKey(const Key('next-exercise'))).dy));
  });
}
