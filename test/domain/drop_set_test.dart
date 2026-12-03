import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/domain/drop_set.dart';
import 'package:workout_tracker/domain/models.dart';

import '../ui/harness.dart';

void main() {
  (double?, int?) draft({
    List<JournalRow> today = const [],
    List<JournalRow> last = const [],
    int setNo = 2,
  }) {
    final d = prefillDropPart(
        setNo: setNo, partNo: 2, today: today, lastSession: last, weightStep: 2.5);
    return (d.weight, d.reps);
  }

  final todayRows = [
    jr(17, seatedRow, 1, w: 60, r: 10),
    jr(17, seatedRow, 1, part: 2, w: 35, r: 9),
    jr(17, seatedRow, 2, w: 60, r: 8),
  ];

  test('сначала та же часть того же подхода прошлой тренировки', () {
    expect(
        draft(today: todayRows, last: [jr(10, seatedRow, 2, part: 2, w: 40, r: 12)]),
        (40.0, 12));
  });

  test('иначе та же часть ближайшего предыдущего подхода сегодня', () {
    expect(draft(today: todayRows, last: [jr(10, seatedRow, 4, part: 2, w: 40, r: 12)]),
        (35.0, 9));
  });

  test('иначе на шаг легче предыдущей части, повторы те же', () {
    expect(draft(today: [jr(17, seatedRow, 2, w: 60, r: 8)]), (57.5, 8));
  });

  test('вес не уходит ниже нуля', () {
    expect(draft(today: [jr(17, seatedRow, 2, w: 2, r: 8)]), (0.0, 8));
  });

  test('запланированная часть ищется по номеру подхода и части', () {
    final last = [jr(10, seatedRow, 4, part: 2, w: 40, r: 10)];
    expect(hasPlannedPart(last, 4, 2), isTrue);
    expect(hasPlannedPart(last, 4, 3), isFalse);
    expect(hasPlannedPart(last, 3, 2), isFalse);
  });
}
