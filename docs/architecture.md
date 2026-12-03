# Карта проекта

## Поток данных

```
UI ─► JournalStore / ProgramStore / MetaStore ◄─ SyncService ─► SheetsGateway (Google)
 ▲            │ changes()
 └── revisionProvider (экраны перечитывают данные)
```

- Программа и расписание: таблица → телефон; редактор в приложении пишет в обе стороны.
- Журнал: пишется на телефоне, строки ждут отправки (`pending`) и уходят в таблицу
  с задержкой 5 с (`SyncRunner`). Строка в листе находится по колонке ID.
- Листы: «Программа», «Расписание», «Журнал». Строка журнала — одна **часть** подхода
  (`setNo` + `partNo`; у дроп-сета частей несколько).
- Типы упражнений: силовое (вес, повторы), время (секунды), кардио (минуты, ккал).

## Файлы

| Файл | Что внутри |
|---|---|
| `lib/main.dart` | Сборка зависимостей: демо или drift + Google, сигнал таймера |
| `lib/app.dart` | Тема, вкладки «Сегодня / История / Программа», синхронизация при возврате |
| `lib/providers.dart` | Общие провайдеры, `ExerciseStatus`, `loadExercises`, `todayProvider`, `SyncRunner` |
| **domain** | |
| `models.dart` | `ProgramExercise`, `ScheduleEntry`, `JournalRow`, `dateOnly` |
| `exercise_key.dart` | Нормализация названий |
| `today_selector.dart` | Какая тренировка сегодня, пропущенные |
| `prefill.dart` / `drop_set.dart` | Значения полей для подхода / для дроп-части |
| `finished.dart` | Отметка «закончено вручную» (MetaStore, ключ на дату) |
| `summary.dart` / `progress.dart` | Итог тренировки / точки графика |
| **data** | |
| `stores.dart` | Интерфейсы хранилищ |
| `drift/`, `memory_stores.dart` | SQLite / память (тесты, демо) |
| `demo_data.dart` | Образец данных |
| **sheets** | |
| `sheet_codec.dart` | Заголовки листов, разбор и запись строк |
| `sync_service.dart` | Синхронизация; операции с таблицей идут по очереди |
| `sheets_gateway.dart`, `google_sheets_gateway.dart`, `google_auth.dart` | Доступ к Google |
| **timer** | |
| `timer_controller.dart` | Единственный идущий таймер (с паузой), настройки-провайдер |
| `timed_set.dart` | Автозапись подхода по окончании отсчёта |
| `timer_settings.dart` | Настройки и мелодии (`AlertTone`) |
| `timer_signal.dart`, `android_signal.dart` | Интерфейс сигнала / канал к `MainActivity.kt` и уведомления для фона |
| **ui** | |
| `today_screen.dart` | Список упражнений дня, плашка синхронизации |
| `exercise_screen.dart` (≈700 строк, читай частями) | Ввод подходов, дроп-части, «Далее по плану», таймеры, закрытие упражнения |
| `summary_screen.dart`, `progress_screen.dart`, `history_screen.dart` | Итог, график, история |
| `program_screen.dart`, `program_editor_screen.dart` | Программа и её редактор |
| `settings_screen.dart`, `widgets/timer_settings_section.dart` | Настройки |
| `widgets/stepper_field.dart`, `widgets/timer_panel.dart`, `format.dart` | Поле «−/+», панель таймера, тексты |
| **прочее** | |
| `lib/migration/`, `tool/migrate.dart` | Разовый перенос старой таблицы |
| `tool/make_tones.py` | Генерация мелодий в `android/app/src/main/res/raw` |

## Правила поведения экрана упражнения

- Выполнено: записано не меньше заданных подходов **или** отметка «закончено».
- Подход считается по первой части; запланированная дроп-часть (была в прошлый раз)
  предлагается сразу после подхода.
- Таймер отдыха стартует после подхода или последней дроп-части, но не когда
  тренировка закончена и не при правке записи.
- Таймер один на всё приложение; остаток считается от времени окончания, пауза его
  замораживает.
- Досчитанный отсчёт упражнения сам записывает подход (даже без открытого экрана) и
  запускает отдых независимо от «авто». Остановленное кнопкой «Стоп» время помнится,
  пока подход не записан кнопкой «Готово».
- Уведомления есть только пока приложения нет на экране; прозвучавшее не дублируется
  звуком. За отсчётом упражнения сразу планируется и конец отдыха.
- Порядок на экране: поля, «Старт», строка отдыха, «Готово», «Далее по плану»,
  «Закончить упражнение», заметка.

## Тесты

- `test/ui/harness.dart`: программа из трёх тренировок, «сегодня» — `nov(17)`,
  хранилища в памяти, `FakeTimerSignal`, часы таймера идут с `tester.pump`.
- После записи подхода повторное касание игнорируется 500 мс:
  `await t.pump(const Duration(milliseconds: 600))`.
- Списки ленивые: до элемента внизу экрана — `scrollUntilVisible` / `ensureVisible`.

## Где добавлять

| Задача | Файлы |
|---|---|
| Новое поле подхода | `models.dart`, оба хранилища, `database.dart` (миграция), `sheet_codec.dart`, `prefill.dart`, `exercise_screen.dart`, `format.dart` |
| Новая настройка таймера | `timer_settings.dart`, `timer_settings_section.dart`; для сигнала — `android_signal.dart` и `MainActivity.kt` |
| Новая мелодия | `tool/make_tones.py`, `AlertTone`, `playTone` в `MainActivity.kt` |
| Правило выбора тренировки | `today_selector.dart` и его тест |
