import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/data/memory_stores.dart';
import 'package:workout_tracker/domain/models.dart';
import 'package:workout_tracker/domain/rest.dart';
import 'package:workout_tracker/sheets/sheet_codec.dart';
import 'package:workout_tracker/sheets/sync_service.dart';

import 'fake_gateway.dart';

const plank = ProgramExercise(
    workout: 'A', order: 1, name: 'Планка', type: ExerciseType.timed, sets: 3);
const pull = ProgramExercise(
    workout: 'A', order: 2, name: 'Тяга', type: ExerciseType.strength, sets: 3);
const run = ProgramExercise(
    workout: 'A', order: 3, name: 'Дорожка', type: ExerciseType.cardio, sets: 1);

void main() {
  late FakeSheetsGateway gw;
  late MemoryMetaStore meta;
  late SyncService sync;

  setUp(() async {
    gw = FakeSheetsGateway();
    meta = MemoryMetaStore();
    sync = SyncService(
        gw, MemoryJournalStore(), MemoryProgramStore(), meta);
    await sync.savePlan(const [plank, pull, run], const []);
  });

  List<List<Object?>> sheet() => gw.only[restSheet]!;
  Future<RestSettings?> of(ProgramExercise e) => sync.rest.of(e);
  Future<SyncReport> go() async {
    final report = await sync.syncAll();
    expect(report.failure, isNull);
    return report;
  }

  test('лист создаётся со строкой на каждое упражнение, кроме кардио', () async {
    await go();
    expect(sheet(), [
      restHeader,
      ['Планка', 'нет', 20, 'нет'],
      ['Тяга', 'нет', 180, 'нет'],
    ]);
    await go();
    expect(sheet(), hasLength(3));
  });

  test('настроенное на телефоне уходит в таблицу', () async {
    await go();
    await sync.rest.set(pull, const RestSettings(enabled: true, seconds: 90));
    await go();
    expect(sheet()[2], ['Тяга', 'да', 90, 'да']);
    expect((await sync.rest.entries()).values.every((e) => !e.dirty), isTrue);
  });

  test('правка в таблице приходит на телефон', () async {
    await go();
    sheet()[1] = ['планка', 'Да', '45', 'ДА'];
    await go();
    expect(await of(plank), const RestSettings(enabled: true, seconds: 45));
  });

  test('изменённое на телефоне побеждает таблицу', () async {
    await go();
    sheet()[1] = ['Планка', 'да', 45, 'нет'];
    await sync.rest.set(plank, const RestSettings(seconds: 25));
    await go();
    expect(sheet()[1], ['Планка', 'нет', 25, 'нет']);
    expect((await of(plank))!.seconds, 25);
  });

  test('пустые ячейки — значения по умолчанию', () async {
    await go();
    sheet()[1] = ['Планка'];
    await go();
    expect(await of(plank), const RestSettings(seconds: 20));
    expect(sheet()[1], ['Планка']);
  });

  test('непонятная строка не меняется, не дублируется и попадает в ошибки', () async {
    await go();
    await sync.rest.set(pull, const RestSettings(seconds: 90));
    await go();
    sheet()[2] = ['Тяга', 'может быть', 'две минуты', ''];
    final report = await go();
    expect(report.programErrors.single, startsWith('Отдых, строка 3'));
    expect(sync.lastProgramErrors, report.programErrors);
    expect(sheet(), hasLength(3));
    expect(sheet()[2], ['Тяга', 'может быть', 'две минуты', '']);
    expect((await of(pull))!.seconds, 90);
  });

  test('чужой лист «Отдых» не трогается', () async {
    await sync.ensureSpreadsheet();
    gw.only[restSheet] = [
      ['Мои заметки'],
      ['отпуск'],
    ];
    final report = await go();
    expect(report.programErrors.single, contains('Отдых'));
    expect(sheet(), [
      ['Мои заметки'],
      ['отпуск'],
    ]);
  });

  test('пустому листу добавляется заголовок', () async {
    await sync.ensureSpreadsheet();
    gw.only[restSheet] = [];
    await go();
    expect(sheet().first, restHeader);
    expect(sheet(), hasLength(3));
  });

  test('чужие строки и их порядок сохраняются, удалённая своя появляется снова', () async {
    await go();
    sheet()
      ..removeAt(1)
      ..add(['Старое упражнение', 'да', 60, 'нет']);
    await go();
    expect([for (final r in sheet()) r.first],
        ['Упражнение', 'Тяга', 'Старое упражнение', 'Планка']);
  });

  test('изменённое во время синхронизации не затирается', () async {
    await sync.ensureSpreadsheet();
    gw.onAppend = () async {
      gw.onAppend = null;
      await sync.rest.set(plank, const RestSettings(seconds: 35));
    };
    await go();
    expect((await of(plank))!.seconds, 35);
    await go();
    expect(sheet()[1], ['Планка', 'нет', 35, 'нет']);
  });

  test('сбой листа «Отдых» не мешает программе и журналу', () async {
    await go();
    gw.failSheet = restSheet;
    final report = await sync.syncAll();
    expect(report.failure, isNotNull);
    expect(report.programErrors, isEmpty);
    expect(gw.calls, contains('read $programSheet'));
  });

  test('отдых включён, когда ни в «Отдых», ни в «Авто» нет «нет»', () async {
    await go();
    for (final (cells, on) in [
      (['Планка', 'да', 20, 'нет'], false),
      (['Планка', 'нет', 20, 'да'], false),
      (['Планка', 'да', 20, ''], true),
      (['Планка', '', 20, 'да'], true),
      (['Планка', '', 20, ''], false),
    ]) {
      sheet()[1] = cells;
      await go();
      expect((await of(plank))!.enabled, on, reason: '$cells');
      expect(sheet()[1], cells);
    }
  });
}
