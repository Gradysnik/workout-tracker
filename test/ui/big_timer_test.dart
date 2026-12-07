import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_tracker/domain/rest.dart';
import 'package:workout_tracker/ui/exercise_screen.dart';

import 'harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.seed();
    for (final e in [pulldown, plank]) {
      await RestStore(h.meta).set(e, const RestSettings(enabled: true));
    }
  });
  final big = find.byKey(const Key('timer-big'));
  final panel = find.byKey(const Key('timer-panel'));
  Finder inBig(String text) => find.descendant(of: big, matching: find.text(text));
  Future<void> tapOn(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 600));
  }

  Future<void> openPlank(WidgetTester t) async {
    await h.pump(t, ExerciseScreen(exercise: plank, date: nov(17)));
    await tapOn(t, find.byKey(const Key('timer-start')));
  }

  testWidgets('«Старт» открывает большой таймер поверх экрана', (t) async {
    await openPlank(t);
    expect(big, findsOneWidget);
    expect(panel, findsNothing);
    expect(inBig('Планка'), findsOneWidget);
    expect(inBig('подход 1'), findsOneWidget);
    // Кнопки одного вида: значок и подпись.
    for (final label in ['+30 с', 'Пауза', 'Стоп']) {
      expect(inBig(label), findsOneWidget);
    }
    expect(inBig('0:40'), findsOneWidget);
    final ring = t.widget<CircularProgressIndicator>(
        find.descendant(of: big, matching: find.byType(CircularProgressIndicator)));
    expect(ring.value, closeTo(39.4 / 40, 0.02));
    expect(t.getSize(big), t.view.physicalSize / t.view.devicePixelRatio);
  });

  testWidgets('«Свернуть» оставляет панель, касание разворачивает', (t) async {
    await openPlank(t);
    await tapOn(t, find.byKey(const Key('timer-minimize')));
    expect(big, findsNothing);
    expect(panel, findsOneWidget);
    await tapOn(t, find.byKey(const Key('timer-expand')));
    expect(big, findsOneWidget);
  });

  testWidgets('«Назад» сворачивает таймер, не уходя с экрана', (t) async {
    await openPlank(t);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(big, findsNothing);
    expect(panel, findsOneWidget);
    expect(find.byType(ExerciseScreen), findsOneWidget);
  });

  testWidgets('пауза, «+30 с» и «Стоп» работают в большом таймере', (t) async {
    await openPlank(t);
    await tapOn(t, find.byKey(const Key('timer-pause')));
    await t.pump(const Duration(seconds: 100));
    await tapOn(t, find.byKey(const Key('timer-extend')));
    expect(inBig('1:10'), findsOneWidget);
    await tapOn(t, find.byKey(const Key('timer-stop')));
    expect(big, findsNothing);
    expect(panel, findsNothing);
  });

  testWidgets('отдых после отсчёта открывается заново, даже если таймер свернули', (t) async {
    await openPlank(t);
    await tapOn(t, find.byKey(const Key('timer-minimize')));
    await t.pump(const Duration(seconds: 41));
    await t.pumpAndSettle();
    expect(inBig('Отдых'), findsOneWidget);
    expect(inBig('Планка · дальше подход 2'), findsOneWidget);
  });

  testWidgets('повторный запуск отдыха снова разворачивает таймер', (t) async {
    await h.pump(t, ExerciseScreen(exercise: pulldown, date: nov(17)));
    await tapOn(t, find.text('Готово — подход 1'));
    await tapOn(t, find.byKey(const Key('timer-minimize')));
    await tapOn(t, find.text('Готово — подход 2'));
    expect(big, findsOneWidget);
  });

  testWidgets('у отсчёта с одним подходом номер не пишется', (t) async {
    await h.pump(t, ExerciseScreen(exercise: rowing, date: nov(17)));
    await tapOn(t, find.byKey(const Key('timer-start')));
    expect(inBig('Гребной тренажёр'), findsOneWidget);
    expect(find.descendant(of: big, matching: find.textContaining('подход')),
        findsNothing);
  });

  testWidgets('идущий таймер на другом упражнении показан панелью', (t) async {
    await h.pump(t, ExerciseScreen(exercise: pulldown, date: nov(17)));
    await tapOn(t, find.text('Готово — подход 1'));
    expect(big, findsOneWidget);
    await tapOn(t, find.byKey(const Key('timer-minimize')));
    await tapOn(t, find.byKey(const Key('next-exercise')));
    expect(big, findsNothing);
    expect(panel, findsOneWidget);
  });
}
