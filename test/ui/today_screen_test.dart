import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_tracker/providers.dart';
import 'package:workout_tracker/sheets/sync_service.dart';
import 'package:workout_tracker/ui/exercise_screen.dart';
import 'package:workout_tracker/ui/today_screen.dart';

import '../sheets/fake_gateway.dart';
import 'harness.dart';

Finder tile(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(ListTile));
String title(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('workout-title'))).data!;

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.seed();
  });

  testWidgets('показывает только упражнения тренировки дня, по порядку', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(title(t), wA);
    final names = t.widgetList<ListTile>(find.byType(ListTile))
        .map((l) => (l.title as Text).data).toList();
    expect(names, ['Гребной тренажёр', 'Тяга верхнего блока', 'Тяга горизонтального блока']);
    expect(find.text('Вторник, 17 ноября · 0 из 3 выполнено'), findsOneWidget);
  });

  testWidgets('под упражнением цель и результат прошлого раза', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(find.descendant(of: tile('Тяга горизонтального блока'),
        matching: find.text('4×8–10, дроп-сет · прошлый раз 60×10')), findsOneWidget);
    expect(find.descendant(of: tile('Гребной тренажёр'),
        matching: find.text('5 минут. · прошлый раз 5 мин · 71 ккал')), findsOneWidget);
  });

  testWidgets('начатое упражнение отмечено и показывает счёт подходов', (t) async {
    await h.journal.upsert(jr(17, pulldown, 1, w: 60, r: 10));
    await h.journal.upsert(jr(17, pulldown, 2, w: 60, r: 10));
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(find.descendant(of: tile('Тяга верхнего блока'),
        matching: find.byIcon(Icons.timelapse)), findsOneWidget);
    expect(find.descendant(of: tile('Тяга верхнего блока'),
        matching: find.text('2 из 4 подходов · 60×10 · 60×10')), findsOneWidget);
    expect(find.byIcon(Icons.timelapse), findsOneWidget);
  });

  final finish = find.byKey(const Key('finish-workout'));
  final question = find.text('Есть ещё незаконченные упражнения, ты что слабак?');

  testWidgets('без записанных подходов кнопки завершения нет', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(finish, findsNothing);
  });

  testWidgets('с незаконченными упражнениями завершение переспрашивает', (t) async {
    await h.journal.upsert(jr(17, pulldown, 1, w: 60, r: 10));
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.ensureVisible(finish);
    await t.tap(finish);
    await t.pumpAndSettle();
    expect(question, findsOneWidget);
    await t.tap(find.text('Нет, доделаю'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('summary-title')), findsNothing);
    await t.tap(finish);
    await t.pumpAndSettle();
    await t.tap(find.text('Да, завершить'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('summary-title')), findsOneWidget);
  });

  testWidgets('когда всё выполнено, итог открывается сразу', (t) async {
    await h.program.replace(const [pulldown], const []);
    for (var i = 1; i <= 4; i++) {
      await h.journal.upsert(jr(17, pulldown, i, w: 60, r: 10));
    }
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.tap(finish);
    await t.pumpAndSettle();
    expect(question, findsNothing);
    expect(find.byKey(const Key('summary-title')), findsOneWidget);
  });

  testWidgets('выполненное упражнение отмечено галочкой и показывает сегодняшние подходы', (t) async {
    for (var i = 1; i <= 4; i++) {
      await h.journal.upsert(jr(17, pulldown, i, w: 60, r: 10));
    }
    await h.journal.upsert(jr(17, seatedRow, 1, w: 60, r: 10));
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(find.descendant(of: tile('Тяга верхнего блока'), matching: find.byIcon(Icons.check_circle)), findsOneWidget);
    expect(find.descendant(of: tile('Тяга горизонтального блока'), matching: find.byIcon(Icons.check_circle)), findsNothing);
    expect(find.descendant(of: tile('Тяга верхнего блока'),
        matching: find.text('60×10 · 60×10 · 60×10 · 60×10')), findsOneWidget);
    expect(find.textContaining('1 из 3 выполнено'), findsOneWidget);
  });

  testWidgets('напоминает о пропущенной тренировке и переключается на неё', (t) async {
    h.today = nov(19);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(title(t), wB);
    expect(find.text('$wA не выполнена — сделать сегодня?'), findsOneWidget);
    await t.tap(find.text('$wA не выполнена — сделать сегодня?'));
    await t.pumpAndSettle();
    expect(title(t), wA);
    expect(find.text('Тяга верхнего блока'), findsOneWidget);
  });

  testWidgets('в день без тренировки — следующая по расписанию', (t) async {
    h.today = nov(16);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(title(t), wA);
    expect(find.textContaining('Следующая по расписанию'), findsOneWidget);
  });

  testWidgets('другую тренировку можно выбрать из меню заголовка', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.tap(find.byKey(const Key('workout-title')));
    await t.pumpAndSettle();
    await t.tap(find.text(wC).last);
    await t.pumpAndSettle();
    expect(title(t), wC);
    expect(find.text('Румынская тяга'), findsOneWidget);
    expect(find.text('Тяга верхнего блока'), findsNothing);
  });

  testWidgets('пустая программа — подсказка, а не ошибка', (t) async {
    await h.program.replace(const [], const []);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(find.text('Заполните лист «Программа» в таблице'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('программа без расписания — показывает первую тренировку', (t) async {
    await h.program.replace(const [bench, rdl], const []);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(title(t), wB);
    expect(t.takeException(), isNull);
  });

  testWidgets('жест «потянуть вниз» запускает синхронизацию', (t) async {
    final gw = FakeSheetsGateway();
    h.sync = SyncService(gw, h.journal, h.program, h.meta);
    await h.journal.upsert(jr(17, pulldown, 1, w: 60, r: 10));
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.fling(find.text('Тяга верхнего блока'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(gw.calls, contains('append Журнал 1'));
  });

  testWidgets('касание по упражнению открывает ввод подхода', (t) async {
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.tap(find.text('Тяга верхнего блока'));
    await t.pumpAndSettle();
    expect(find.byType(ExerciseScreen), findsOneWidget);
  });

  testWidgets('неудачная синхронизация видна: сообщение и плашка', (t) async {
    final gw = FakeSheetsGateway()..offline = true;
    h.sync = SyncService(gw, h.journal, h.program, h.meta);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.fling(find.text('Тяга верхнего блока'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.textContaining('Не удалось синхронизировать'), findsWidgets);
    expect(find.byKey(const Key('sync-problem')), findsOneWidget);
  });

  testWidgets('ошибки заполнения таблицы видны на экране «Сегодня»', (t) async {
    final gw = FakeSheetsGateway();
    h.sync = SyncService(gw, h.journal, h.program, h.meta);
    await h.sync!.ensureSpreadsheet();
    gw.only['Программа']!.add(['A', 1, 'Тяга', 'силовая', 4, '8–10']);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    await t.fling(find.text('Тяга верхнего блока'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(find.text('Заполните лист «Программа» в таблице'), findsOneWidget);
    expect(find.textContaining('Программа, строка 2: неизвестный тип «силовая»'), findsOneWidget);
  });

  testWidgets('«Изменить» открывает редактор с текущей тренировкой наверху', (t) async {
    h.today = nov(19);
    await h.pump(t, const Scaffold(body: TodayScreen()));
    expect(title(t), wB);
    await t.tap(find.byKey(const Key('edit-workout')));
    await t.pumpAndSettle();
    expect(find.text('Редактор программы'), findsOneWidget);
    final first = t.getTopLeft(find.byKey(Key('ex-$wB-0'))).dy;
    expect(first, lessThan(300));
    // Порядок тренировок в программе от этого не меняется.
    final before = [for (final e in await h.program.program()) e.name];
    await t.tap(find.byKey(const Key('save-program')));
    await t.pumpAndSettle();
    final after = await h.program.program();
    expect(workoutsOf(after), [wA, wB, wC]);
    expect(after, hasLength(before.length));
    expect(title(t), wB);
  });
}
