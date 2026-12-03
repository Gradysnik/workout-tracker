# Exercise UX, Drop Sets and Timers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Merge up-next UI, show partly done exercises, allow finishing an exercise early, prefill drop sets, add rest and exercise timers with an Android signal.

**Architecture:** Pure logic goes to `lib/domain/`, timers to `lib/timer/` behind a `TimerSignal` interface so tests never touch the plugin. Early finish and timer settings live in `MetaStore`; the sheet format does not change.

**Tech Stack:** Flutter, flutter_riverpod 3, material_ui, flutter_local_notifications 23, timezone 0.11.

**Spec:** `docs/superpowers/specs/2026-12-03-exercise-ux-and-timers-design.md`

## Global Constraints

- UI copy is Russian, exactly as quoted in the spec.
- Android `minSdk = 26`. Web demo must still build; it uses `NoopTimerSignal`.
- No changes to the Google Sheet format or `lib/sheets/sheet_codec.dart`.
- Rest timer defaults: off, 180 s, step 15 s. Sound and vibration default on. Three bundled tones.
- Only one timer at a time; remaining time is computed from the end instant.
- Work on branch `feat/exercise-ux-timers`. Each task ends with `flutter test` and `flutter analyze` clean, then a commit.

## Review Focus

1. «Готово» pressed while the exercise timer is running: timer stops, the elapsed time is saved (Task 5).
2. Leaving the exercise screen during an exercise timer and returning: countdown still shown, field holds the timer's total (Task 5).
3. Notification permission denied or the plugin throwing: sets still save, countdown still works, a snackbar says «Сигнала в фоне не будет» (Task 4).
4. Corrupt or missing values in `MetaStore` (settings, finished marks): defaults apply, no crash (Tasks 1 and 4).
5. Deleting a set or part while the drop form is open: form recomputes from the remaining rows (Task 3).

---

### Task 1: Finish an exercise early, partial marker on «Сегодня»

**Files:** Create `lib/domain/finished.dart`; modify `lib/providers.dart`, `lib/ui/today_screen.dart`, `lib/ui/exercise_screen.dart`, `lib/ui/summary_screen.dart` (call site); test `test/domain/finished_test.dart`, `test/ui/today_screen_test.dart`, `test/ui/exercise_screen_test.dart`.

**Interfaces — produces:**
- `Future<Set<String>> loadFinished(MetaStore meta, DateTime date)` and `Future<void> setFinished(MetaStore meta, DateTime date, String exerciseKey, bool value)`; meta key `finished:yyyy-MM-dd`, value a JSON string list.
- `ExerciseStatus(exercise, today, last, {bool closed = false})`; `done => closed || setsDone >= exercise.sets`; `bool get partial => !done && setsDone > 0`.
- `loadExercises(JournalStore journal, MetaStore meta, List<ProgramExercise> program, String workout, DateTime date)`.
- `marksProvider` (a `Notifier<int>` with `bump()`), watched by `todayProvider` and the exercise screen's plan provider.

- [ ] Write failing tests:
  - `finished_test`: set then load returns `{key}`; unset returns empty; other date unaffected; stored `'не json'` loads as empty.
  - today: with 2 of 4 sets of `pulldown` on `h.today`, tile shows text containing `2 из 4 подходов` and `Icons.timelapse`; after `setFinished` it shows `Icons.check_circle` and the header counts it as выполнено.
  - exercise: tap key `finish-exercise` («Закончить упражнение») with zero sets → mark stored, next unfinished exercise opens; on the last unfinished one → `WorkoutSummaryScreen`; reopening a closed exercise shows «Вернуть в работу», tapping removes the mark; button absent when all sets are logged.
- [ ] Run `flutter test test/domain/finished_test.dart test/ui` — expect FAIL.
- [ ] Implement. Marker color `Color(0xFFFACC15)`, subtitle `'$n из ${e.sets} подходов · ${formatSets(today)}'`. Button is a `TextButton` at the very bottom of the list.
- [ ] Run tests and analyze — PASS. Commit `feat: finish exercise early and mark partly done exercises`.

### Task 2: Merged up-next card, «Прошлый раз» opens the chart

**Files:** modify `lib/ui/exercise_screen.dart`; test `test/ui/exercise_screen_test.dart`.

**Interfaces — produces:** keys `up-next` (the card), `next-exercise` (filled button inside it), `last-time` (top card).

- [ ] Write/adjust failing tests:
  - `next-exercise` is a descendant of `up-next`; the first following name appears exactly once in the card; remaining ones are `ListTile`s; flags «пропущено» / «недоделано: n из m» show for the first item too; «Показать все (n)» appears when more than three follow.
  - tapping `last-time` opens `ProgressScreen`; without history the card reads «График прогресса»; no other «График прогресса» button exists when history is present.
  - no following exercises → `finish-workout` button, no card.
- [ ] Run — FAIL. Implement: card title «Далее по плану», first item as `FilledButton.tonalIcon` with two-line label (name, flag and target); top card is an `InkWell` with `Icons.show_chart` trailing and is always shown.
- [ ] Run tests and analyze — PASS. Commit `feat: merge next button with up-next list, chart from last-time card`.

### Task 3: Drop-set prefill

**Files:** create `lib/domain/drop_set.dart`; modify `lib/ui/exercise_screen.dart`; test `test/domain/drop_set_test.dart`, `test/ui/exercise_screen_test.dart`.

**Interfaces — produces:**
- `bool hasPlannedPart(List<JournalRow> lastSession, int setNo, int partNo)`
- `SetDraft prefillDropPart({required int setNo, required int partNo, required List<JournalRow> today, required List<JournalRow> lastSession, required double weightStep})`. Order: last session `(setNo, partNo)`; today's nearest earlier set with that `partNo`; else previous part of `setNo` today with `weight - weightStep` (not below 0) and the same reps.

- [ ] Write failing tests:
  - domain: one test per source in the order above; `weight 2, step 2.5` gives `0`.
  - widget (`seatedRow`, history set 4 has part 2 = 40×10): after logging sets up to 4, fields show 40 and 10, primary button «Готово — дроп-часть 2», secondary «Без дроп-части»; saving writes `setNo 4, partNo 2`.
  - widget: for a non-final set with a planned part the secondary reads «К подходу N» and tapping it shows set N's prefill.
  - widget: «+ часть дроп-сета» writes nothing, opens the form with one step less weight; «Готово — дроп-часть 2» writes it.
  - widget: deleting the main set while the drop form is open returns to «Готово — подход N».
  - widget: non-drop-set exercise never shows the drop form even if history has parts.
  - widget: last set of last exercise with planned part opens the summary only after the part or «Без дроп-части».
- [ ] Run — FAIL. Implement: drop mode is derived (planned part exists for last set and that set not skipped) or manual (`+` pressed); skip state is in memory. Update the old test «часть дроп-сета добавляется к последнему подходу» to the two-step flow.
- [ ] Run tests and analyze — PASS. Commit `feat: prefill drop-set parts from the previous drop set`.

### Task 4: Timer core, settings and rest timer

**Files:** create `lib/timer/timer_settings.dart`, `lib/timer/timer_signal.dart`, `lib/timer/timer_controller.dart`, `lib/ui/widgets/timer_panel.dart`; modify `lib/providers.dart`, `lib/ui/settings_screen.dart`, `lib/ui/exercise_screen.dart`, `test/ui/harness.dart`; test `test/timer/timer_controller_test.dart`, `test/ui/rest_timer_test.dart`, `test/ui/settings_screen_test.dart`.

**Interfaces — produces:**
- `enum AlertTone { beep, bell, double_ }` with labels «Сигнал», «Колокол», «Двойной».
- `class TimerSettings { bool restEnabled; int restSeconds; bool sound; bool vibration; AlertTone tone; }` with `copyWith`, `static Future<TimerSettings> load(MetaStore)`, `Future<void> save(MetaStore)`; `timerSettingsProvider` (async notifier with `update(TimerSettings)`).
- `abstract class TimerSignal { Future<bool> requestPermission(); Future<void> schedule(DateTime at, String title, TimerSettings s); Future<void> cancel(); Future<void> preview(TimerSettings s); }`, `NoopTimerSignal`, `timerSignalProvider` (default noop), `timerClockProvider` (`DateTime Function()`, default `DateTime.now`).
- `enum TimerKind { rest, exercise }`; `class ActiveTimer { TimerKind kind; String owner; Duration total; DateTime endsAt; Duration remaining(DateTime now); }`.
- `timerProvider`: `NotifierProvider<TimerController, ActiveTimer?>` with `start(TimerKind, {required String owner, required Duration total, required String title})` returning `Future<bool>` (false = no background signal), `extend(Duration)`, and `Duration stop()` returning elapsed. State becomes null at `endsAt`. Signal errors are caught.

- [ ] Write failing tests (`FakeTimerSignal` in harness records calls; clock = `tester.binding.clock.now`):
  - controller: start schedules at now+total; second start cancels the first; `extend(30s)` reschedules; `stop` returns elapsed and cancels; expiry nulls the state without calling cancel; a signal that throws makes `start` return false and still counts down.
  - settings: defaults as in Global Constraints; save/load round trip; garbage values load as defaults. Screen: switch «Таймер отдыха», duration «3:00» with ±15 s, switches «Звук», «Вибрация», tone choice, «Проверить сигнал» calls `preview`; enabling the rest timer calls `requestPermission`.
  - rest: disabled → «Готово» shows no panel; enabled → key `timer-panel` shows `3:00`, after pumping 60 s `2:00`; «+30 с», «Стоп» work; no start when editing a set, when the workout becomes complete, or while a planned drop part is pending (starts after the part or the skip); panel survives switching to another exercise; permission false shows snackbar «Сигнала в фоне не будет».
- [ ] Run — FAIL. Implement.
- [ ] Run tests and analyze — PASS. Commit `feat: rest timer between sets with settings`.

### Task 5: Exercise timer for timed and cardio

**Files:** modify `lib/ui/exercise_screen.dart`, `lib/ui/widgets/timer_panel.dart`; test `test/ui/exercise_timer_test.dart`.

**Interfaces — consumes:** Task 4's `timerProvider`; `owner` is `'<yyyy-MM-dd>|<exerciseKey>'`.

- [ ] Write failing tests (`plank` seconds, `rowing` minutes):
  - «Старт» (key `timer-start`) counts down from the field value; hidden for strength; disabled at value 0.
  - after expiry the field keeps the target; «Стоп» after 25 s of 40 puts `25` in seconds; for cardio, 90 s of 5 min gives `1.5` minutes (one decimal).
  - «Готово» while running stops the timer and saves the elapsed value.
  - leave and reopen the screen mid-countdown: panel shown, field holds the total.
  - starting it replaces a running rest timer.
- [ ] Run — FAIL. Implement. Run tests and analyze — PASS. Commit `feat: countdown for timed and cardio exercises`.

### Task 6: Android signal

**Files:** create `lib/timer/android_signal.dart`, `tool/make_tones.py`, `android/app/src/main/res/raw/{beep,bell,double_beep}.wav`, `android/app/src/main/res/raw/keep.xml`; modify `pubspec.yaml`, `lib/main.dart`, `android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml`, `README.md`; test `test/timer/android_signal_test.dart`.

**Interfaces — produces:** `class AndroidTimerSignal implements TimerSignal`; `String channelIdFor(TimerSettings s)` → `timer_<tone|silent>_<vib|novib>`.

- [ ] Write failing test: `channelIdFor` gives distinct ids for each sound/vibration/tone combination, and one id for all tones when sound is off. Run — FAIL.
- [ ] `flutter pub add flutter_local_notifications timezone`. Read the installed package's README and follow its Android setup: core library desugaring, scheduled-notification receivers, permissions `POST_NOTIFICATIONS`, `VIBRATE`, `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM` (maxSdkVersion 32), `USE_EXACT_ALARM`.
- [ ] Implement with `zonedSchedule`, exact-allow-while-idle, instant in UTC, max importance channel. Generate the three short tones with `tool/make_tones.py` (stdlib `wave` only); `keep.xml` protects `@raw/*` from shrinking. Override `timerSignalProvider` in `main.dart` only on Android.
- [ ] Verify: `flutter test`, `flutter analyze`, `flutter build apk --release`, `flutter build web --dart-define=DEMO=true` all succeed.
- [ ] Verify in the web demo that all five screens changes work; on an Android emulator or device if available, check the signal with the screen off. Report if not checked.
- [ ] Commit `feat: Android notification signal for timers`.
