import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/data/memory_stores.dart';
import 'package:workout_tracker/domain/finished.dart';

void main() {
  final day = DateTime.utc(2026, 11, 17);

  test('отметка сохраняется, снимается и не задевает другие даты', () async {
    final meta = MemoryMetaStore();
    await setFinished(meta, day, 'планка', true);
    expect(await loadFinished(meta, day), {'планка'});
    expect(await loadFinished(meta, DateTime.utc(2026, 11, 18)), isEmpty);
    await setFinished(meta, day, 'планка', false);
    expect(await loadFinished(meta, day), isEmpty);
  });

  test('испорченное значение читается как пустое', () async {
    final meta = MemoryMetaStore();
    for (final bad in ['не json', '{"a":1}', '[1,2]']) {
      await meta.set('finished:2026-11-17', bad);
      expect(await loadFinished(meta, day), isEmpty, reason: bad);
    }
  });
}
