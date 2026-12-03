import 'dart:math';

import 'models.dart';
import 'prefill.dart';

JournalRow? _find(List<JournalRow> rows, int setNo, int partNo) {
  for (final r in rows) {
    if (r.setNo == setNo && r.partNo == partNo) return r;
  }
  return null;
}

/// Была ли в прошлую тренировку часть [partNo] у подхода [setNo].
bool hasPlannedPart(List<JournalRow> lastSession, int setNo, int partNo) =>
    _find(lastSession, setNo, partNo) != null;

/// Значения для части [partNo] (дроп) подхода [setNo]: из прошлой тренировки,
/// иначе из предыдущего дроп-сета сегодня, иначе на шаг легче предыдущей части.
SetDraft prefillDropPart({
  required int setNo,
  required int partNo,
  required List<JournalRow> today,
  required List<JournalRow> lastSession,
  required double weightStep,
}) {
  var source = _find(lastSession, setNo, partNo);
  for (var n = setNo - 1; source == null && n > 0; n--) {
    source = _find(today, n, partNo);
  }
  if (source != null) {
    return SetDraft(weight: source.weight ?? 0, reps: source.reps ?? 0);
  }
  final previous = _find(today, setNo, partNo - 1);
  return SetDraft(
      weight: max(0, (previous?.weight ?? 0) - weightStep).toDouble(),
      reps: previous?.reps ?? 0);
}
