import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/data/memory_stores.dart';
import 'package:workout_tracker/domain/models.dart';
import 'package:workout_tracker/domain/rest.dart';

ProgramExercise ex(String name, ExerciseType type) =>
    ProgramExercise(workout: 'A', order: 1, name: name, type: type, sets: 3);

final plank = ex('Планка', ExerciseType.timed);
final pull = ex('Тяга', ExerciseType.strength);
final run = ex('Дорожка', ExerciseType.cardio);

void main() {
  late MemoryMetaStore meta;
  late RestStore store;
  setUp(() {
    meta = MemoryMetaStore();
    store = RestStore(meta);
  });

  test('по умолчанию отдых выключен: на время 0:20, силовое 3:00, у кардио его нет', () async {
    expect(await store.of(plank), const RestSettings(seconds: 20));
    expect(await store.of(pull), const RestSettings(seconds: 180));
    expect(const RestSettings().enabled, isFalse);
    expect(await store.of(run), isNull);
  });

  test('настройка своя у каждого упражнения, опознаётся без учёта регистра', () async {
    const own = RestSettings(enabled: true, seconds: 45);
    await store.set(plank, own);
    expect(await store.of(ex(' ПЛАНКА ', ExerciseType.timed)), own);
    expect(await store.of(pull), const RestSettings(seconds: 180));
    expect(await RestStore(meta).of(plank), own);
  });

  test('одновременные изменения не теряются', () async {
    await Future.wait([
      store.set(plank, const RestSettings(seconds: 25)),
      store.set(pull, const RestSettings(seconds: 90)),
    ]);
    expect((await store.of(plank))!.seconds, 25);
    expect((await store.of(pull))!.seconds, 90);
  });

  test('испорченные данные читаются как значения по умолчанию', () async {
    await meta.set(RestStore.metaKey, '{не json');
    expect(await store.of(plank), const RestSettings(seconds: 20));
    await meta.set(RestStore.metaKey, '{"планка": {"seconds": 999999}, "тяга": 5}');
    expect(await store.of(plank), const RestSettings(seconds: 20));
    expect(await store.of(pull), const RestSettings(seconds: 180));
  });

  test('прежняя настройка включена, только если стояли оба переключателя', () async {
    await meta.set(
        RestStore.metaKey,
        '{"тяга": {"name": "Тяга", "enabled": true, "seconds": 90, "auto": false},'
        ' "планка": {"name": "Планка", "enabled": true, "seconds": 25, "auto": true}}');
    expect(await store.of(pull), const RestSettings(seconds: 90));
    expect(await store.of(plank), const RestSettings(enabled: true, seconds: 25));
  });
}
