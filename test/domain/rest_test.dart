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

  test('по умолчанию: на время 0:20, силовое 3:00, авто выключено, у кардио отдыха нет', () async {
    expect(await store.of(plank), const RestSettings(seconds: 20));
    expect(await store.of(pull), const RestSettings(seconds: 180));
    expect(const RestSettings().enabled, isTrue);
    expect(const RestSettings().auto, isFalse);
    expect(await store.of(run), isNull);
  });

  test('настройка своя у каждого упражнения, опознаётся без учёта регистра', () async {
    const own = RestSettings(enabled: false, seconds: 45, auto: true);
    await store.set(plank, own);
    expect(await store.of(ex(' ПЛАНКА ', ExerciseType.timed)), own);
    expect(await store.of(pull), const RestSettings(seconds: 180));
    expect(await RestStore(meta).of(plank), own);
  });

  test('одновременные изменения не теряются, об изменении сообщается', () async {
    var changes = 0;
    store.changes.listen((_) => changes++);
    await Future.wait([
      store.set(plank, const RestSettings(seconds: 25)),
      store.set(pull, const RestSettings(seconds: 90)),
    ]);
    await pumpEventQueue();
    expect((await store.of(plank))!.seconds, 25);
    expect((await store.of(pull))!.seconds, 90);
    expect(changes, 2);
  });

  test('испорченные данные читаются как значения по умолчанию', () async {
    await meta.set(RestStore.metaKey, '{не json');
    expect(await store.of(plank), const RestSettings(seconds: 20));
    await meta.set(RestStore.metaKey, '{"планка": {"seconds": 999999}, "тяга": 5}');
    expect(await store.of(plank), const RestSettings(seconds: 20));
    expect(await store.of(pull), const RestSettings(seconds: 180));
  });
}
