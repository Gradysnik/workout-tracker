import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_tracker/domain/models.dart';
import 'package:workout_tracker/timer/timer_settings.dart';
import 'package:workout_tracker/ui/exercise_screen.dart';

import 'harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.seed();
  });
  final panel = find.byKey(const Key('timer-panel'));
  Future<void> enable() => const TimerSettings(restEnabled: true).save(h.meta);
  Future<void> open(WidgetTester t, ProgramExercise e) =>
      h.pump(t, ExerciseScreen(exercise: e, date: nov(17)));
  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.tap(find.text(text));
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 600));
  }

  testWidgets('по умолчанию выключен', (t) async {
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
    await t.tap(find.text('+30 с'));
    await t.pump();
    expect(find.text('2:30'), findsOneWidget);
    await t.tap(find.text('Стоп'));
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
    await h.program.replace(const [rowing], const []);
    await open(t, rowing);
    await tapText(t, 'Готово');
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
    await open(t, seatedRow);
    await tapText(t, 'Готово — подход 1');
    await t.pump(const Duration(seconds: 60));
    await tapText(t, '+ часть дроп-сета');
    await tapText(t, 'К подходу 2');
    expect(find.text('Готово — подход 2'), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('3:00')), findsNothing);
  });

  testWidgets('на экране упражнения отдых запускается вручную', (t) async {
    await open(t, pulldown);
    expect(find.text('Отдых 3:00'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('rest-start')));
    await t.tap(find.byKey(const Key('rest-start')));
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    expect(await h.journal.rowsOn(nov(17)), isEmpty);
    await t.pump(const Duration(minutes: 4));
    await t.pumpAndSettle();
    expect(h.signal.plays, ['play beep vib']);
  });

  testWidgets('переключатель на экране упражнения включает автозапуск', (t) async {
    await open(t, pulldown);
    await t.ensureVisible(find.byKey(const Key('rest-auto')));
    await t.tap(find.byKey(const Key('rest-auto')));
    await t.pumpAndSettle();
    expect((await TimerSettings.load(h.meta)).restEnabled, isTrue);
    await tapText(t, 'Готово — подход 1');
    expect(panel, findsOneWidget);
  });

  testWidgets('таймер отдыха стоит над «Готово», заметка — в самом низу', (t) async {
    await open(t, pulldown);
    final restY = t.getCenter(find.byKey(const Key('rest-start'))).dy;
    expect(restY, lessThan(t.getCenter(find.text('Готово — подход 1')).dy));
    await t.scrollUntilVisible(find.byKey(const Key('note')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    expect(t.getCenter(find.byKey(const Key('note'))).dy,
        greaterThan(t.getCenter(find.byKey(const Key('finish-exercise'))).dy));
  });
}
