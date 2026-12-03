import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../domain/exercise_key.dart';
import '../domain/models.dart';
import '../providers.dart';

/// Подход упражнения на время или кардио, который запишется сам, когда отсчёт
/// дойдёт до конца — в том числе если пользователь уже ушёл с экрана.
class TimedSet {
  const TimedSet(
      {required this.exercise,
      required this.date,
      this.kcal = 0,
      this.note = ''});
  final ProgramExercise exercise;
  final DateTime date;
  final int kcal;
  final String note;

  TimedSet copyWith({int? kcal, String? note}) => TimedSet(
      exercise: exercise,
      date: date,
      kcal: kcal ?? this.kcal,
      note: note ?? this.note);
}

/// Записывает очередной подход длительностью [total].
Future<({bool workoutDone, bool completedExercise})> recordTimedSet(
    Ref ref, TimedSet job, Duration total) async {
  final journal = ref.read(journalStoreProvider);
  final meta = ref.read(metaStoreProvider);
  final programStore = ref.read(programStoreProvider);
  final sync = ref.read(syncRunnerProvider);
  final e = job.exercise;
  final key = exerciseKey(e.name);
  final date = dateOnly(job.date);
  var setNo = 1;
  for (final r in await journal.rowsOn(date)) {
    if (exerciseKey(r.exercise) == key && r.setNo >= setNo) setNo = r.setNo + 1;
  }
  final cardio = e.type == ExerciseType.cardio;
  await journal.upsert(JournalRow(
    id: const Uuid().v4(),
    date: date,
    workout: e.workout,
    exercise: e.name,
    setNo: setNo,
    partNo: 1,
    seconds: cardio ? null : total.inSeconds,
    minutes: cardio ? (total.inSeconds / 6).round() / 10 : null,
    kcal: cardio ? job.kcal : null,
    note: job.note.trim(),
  ));
  sync.schedule();
  final plan = await loadExercises(
      journal, meta, await programStore.program(), e.workout, date);
  return (
    workoutDone: plan.every((s) => s.done),
    completedExercise: plan.any(
        (s) => exerciseKey(s.exercise.name) == key && s.setsDone == e.sets),
  );
}

/// Закончит ли тренировку подход, который сейчас отсчитывается: после него
/// отдыха не будет.
Future<bool> wouldFinishWorkout(Ref ref, TimedSet job) async {
  final e = job.exercise;
  final key = exerciseKey(e.name);
  final plan = await loadExercises(
      ref.read(journalStoreProvider),
      ref.read(metaStoreProvider),
      await ref.read(programStoreProvider).program(),
      e.workout,
      dateOnly(job.date));
  return plan.every((s) => exerciseKey(s.exercise.name) == key
      ? s.closed || s.setsDone + 1 >= s.exercise.sets
      : s.done);
}
