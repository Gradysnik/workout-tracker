import '../data/stores.dart';
import '../domain/exercise_key.dart';
import '../domain/models.dart';
import '../domain/rest.dart';
import 'sheet_codec.dart';
import 'sheets_gateway.dart';

const spreadsheetTitle = 'Workout Tracker';
const _idKey = 'spreadsheetId';

class SyncReport {
  const SyncReport({this.programErrors = const [], this.pushed = 0, this.failure});
  final List<String> programErrors;
  final int pushed;
  final Object? failure;
}

class SyncService {
  SyncService(this._gateway, this._journal, this._program, this._meta)
      : rest = RestStore(_meta);

  /// Настройки отдыха: их копия лежит в листе «Отдых».
  final RestStore rest;

  final SheetsGateway _gateway;
  final JournalStore _journal;
  final ProgramStore _program;
  final MetaStore _meta;

  /// Ошибки заполнения листов при последней загрузке программы.
  List<String> lastProgramErrors = const [];

  Future<SyncReport>? _running;

  /// Хвост очереди операций с таблицей: синхронизация, отправка и
  /// восстановление выполняются строго по одной, иначе две отправки могли бы
  /// прочитать лист до добавления строк и продублировать их.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Забывает таблицу (при выходе из аккаунта): при следующей синхронизации
  /// она будет найдена или создана заново.
  Future<void> forgetSpreadsheet() => _meta.set(_idKey, null);

  Future<String?> spreadsheetUrl() async {
    final id = await _meta.get(_idKey);
    return id == null ? null : 'https://docs.google.com/spreadsheets/d/$id';
  }

  Future<String> ensureSpreadsheet() async {
    var id = await _meta.get(_idKey);
    if (id != null) return id;
    id = await _gateway.findSpreadsheet(spreadsheetTitle) ??
        await _gateway.createSpreadsheet(spreadsheetTitle, const {
          programSheet: programHeader,
          scheduleSheet: scheduleHeader,
          journalSheet: journalHeader,
        });
    await _meta.set(_idKey, id);
    return id;
  }

  Future<List<String>> pullProgram() => _serial(_pullProgram);

  Future<List<String>> _pullProgram() async {
    final id = await ensureSpreadsheet();
    final program = parseProgram(await _gateway.readSheet(id, programSheet));
    final schedule = parseSchedule(await _gateway.readSheet(id, scheduleSheet));
    await _program.replace(program.items, schedule.items);
    return lastProgramErrors = [...program.errors, ...schedule.errors];
  }

  /// Записывает программу и расписание в таблицу и в локальное хранилище.
  /// При ошибке сети бросает исключение, локальные данные не меняются.
  Future<void> savePlan(
          List<ProgramExercise> program, List<ScheduleEntry> schedule) =>
      _serial(() async {
        final id = await ensureSpreadsheet();
        await _gateway.replaceRows(
            id, programSheet, [for (final e in program) programToCells(e)]);
        await _gateway.replaceRows(
            id, scheduleSheet, [for (final e in schedule) scheduleToCells(e)]);
        await _program.replace(program, schedule);
      });

  /// Переписывает в листе «Программа» только строку упражнения [old] и заново
  /// читает программу. Остальные строки, в том числе непонятные, не трогаются.
  Future<void> updateExercise(ProgramExercise old, ProgramExercise next) =>
      _serial(() async {
        final id = await ensureSpreadsheet();
        final sheet = await _gateway.readSheet(id, programSheet);
        final number = programRowNumber(sheet, old);
        if (number == null) {
          throw StateError('в таблице нет строки «${old.name}» в «${old.workout}»');
        }
        final cells = programToCells(next);
        // Порядок в таблице ведёт пользователь.
        final row = sheet[number - 1];
        cells[1] = row.length > 1 ? row[1] : '';
        await _gateway.updateRow(id, programSheet, number, cells);
        await _pullProgram();
      });

  /// Отправляет ожидающие строки журнала. Возвращает их количество.
  ///
  /// Строки находятся в листе по колонке ID, поэтому повтор после обрыва
  /// обновляет уже добавленные строки, а не создаёт дубликаты.
  Future<int> pushJournal() => _serial(_pushJournal);

  Future<int> _pushJournal() async {
    final pending = await _journal.pending();
    if (pending.isEmpty) return 0;
    final id = await ensureSpreadsheet();
    final sheet = await _gateway.readSheet(id, journalSheet);
    final rowNumbers = <String, int>{
      for (var i = 1; i < sheet.length; i++)
        if (sheet[i].isNotEmpty && '${sheet[i][0] ?? ''}'.isNotEmpty)
          '${sheet[i][0]}': i + 1
    };

    // Порядок важен: правки по номерам строк, затем добавление в конец,
    // и только потом удаление, которое сдвигает номера.
    final toAppend = <List<Object?>>[];
    final toDelete = <int>[];
    for (final p in pending) {
      final rowNumber = rowNumbers[p.row.id];
      if (p.deleted) {
        if (rowNumber != null) toDelete.add(rowNumber);
      } else if (rowNumber != null) {
        await _gateway.updateRow(
            id, journalSheet, rowNumber, journalRowToCells(p.row));
      } else {
        toAppend.add(journalRowToCells(p.row));
      }
    }
    if (toAppend.isNotEmpty) {
      await _gateway.appendRows(id, journalSheet, toAppend);
    }
    if (toDelete.isNotEmpty) {
      await _gateway.deleteRows(id, journalSheet, toDelete);
    }
    await _journal.markSynced(pending);
    return pending.length;
  }

  /// Сводит настройки отдыха с листом: изменённое на телефоне пишется в лист,
  /// остальное берётся из него, недостающим упражнениям добавляются строки.
  /// Строки не удаляются и не переставляются. Возвращает ошибки заполнения.
  Future<List<String>> _syncRest() async {
    final id = await ensureSpreadsheet();
    await _gateway.ensureSheet(id, restSheet, restHeader);
    final sheet = await _gateway.readSheet(id, restSheet);
    if (sheet.every((r) => r.every((c) => '${c ?? ''}'.trim().isEmpty))) {
      await _gateway.updateRow(id, restSheet, 1, restHeader);
    } else if ([for (final c in sheet.first) '${c ?? ''}'.trim()]
            .take(restHeader.length)
            .join('|') !=
        restHeader.join('|')) {
      return ['Лист «$restSheet»: первая строка не похожа на заголовок '
          '(${restHeader.join(', ')}), лист не изменён'];
    }

    final exercises = <String, ProgramExercise>{};
    for (final e in await _program.program()) {
      exercises.putIfAbsent(exerciseKey(e.name), () => e);
    }
    final local = await rest.entries();
    final parsed = parseRest(sheet);
    final next = <String, RestEntry>{};

    for (final MapEntry(:key, value: number) in parsed.names.entries) {
      final own = local[key];
      if (own != null && own.dirty) {
        final name = '${sheet[number - 1].first}'.trim();
        await _gateway.updateRow(
            id, restSheet, number, restToCells(name, own.settings));
        next[key] = RestEntry(name, own.settings);
      }
    }
    for (final row in parsed.rows) {
      final key = exerciseKey(row.name);
      if (next.containsKey(key)) continue;
      final exercise = exercises[key];
      final fallback =
          defaultRest(exercise?.type ?? ExerciseType.strength);
      if (fallback == null) continue;
      next[key] = RestEntry(
          row.name,
          fallback.copyWith(enabled: row.enabled, seconds: row.seconds));
    }

    final missing = <String, RestEntry>{
      for (final MapEntry(:key, :value) in exercises.entries)
        if (defaultRest(value.type) case final fallback?
            when !parsed.names.containsKey(key))
          key: RestEntry(value.name, local[key]?.settings ?? fallback),
      // Настроенное для упражнения, которого уже нет в программе.
      for (final MapEntry(:key, :value) in local.entries)
        if (value.dirty && !parsed.names.containsKey(key))
          key: RestEntry(value.name, value.settings),
    };
    if (missing.isNotEmpty) {
      await _gateway.appendRows(id, restSheet,
          [for (final m in missing.values) restToCells(m.name, m.settings)]);
    }
    // Значения по умолчанию на телефоне не записываются.
    next.addAll({
      for (final MapEntry(:key, :value) in missing.entries)
        if (local.containsKey(key)) key: value
    });
    await rest.applySynced(local, next);
    return parsed.errors;
  }

  /// Заново загружает журнал из таблицы, предварительно отправив своё.
  ///
  /// Возвращает строки листа, которые не удалось разобрать. Если такие есть,
  /// журнал на телефоне не трогается — иначе они молча пропали бы;
  /// с [ignoreErrors] восстанавливаются только разобранные строки.
  Future<List<String>> restoreJournal({bool ignoreErrors = false}) =>
      _serial(() async {
        await _pushJournal();
        final id = await ensureSpreadsheet();
        final parsed = parseJournal(await _gateway.readSheet(id, journalSheet));
        if (parsed.errors.isNotEmpty && !ignoreErrors) return parsed.errors;
        await _journal.replaceAll(parsed.items);
        return const [];
      });

  /// Полная синхронизация. Не бросает: ошибка возвращается в отчёте.
  /// Одновременные вызовы разделяют один и тот же проход.
  Future<SyncReport> syncAll() => _running ??=
      _serial(_syncAll).whenComplete(() => _running = null);

  Future<SyncReport> _syncAll() async {
    try {
      final errors = await _pullProgram();
      final pushed = await _pushJournal();
      // Последним: сбой этого листа не должен задерживать программу и журнал.
      final restErrors = await _syncRest();
      return SyncReport(
          programErrors: lastProgramErrors = [...errors, ...restErrors],
          pushed: pushed);
    } catch (e) {
      return SyncReport(programErrors: lastProgramErrors, failure: e);
    }
  }
}
