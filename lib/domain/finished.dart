import 'dart:convert';

import '../data/stores.dart';

/// Упражнения, закрытые вручную за день. Отметка живёт только на телефоне:
/// в таблицу она не уходит.
String _key(DateTime date) =>
    'finished:${date.toIso8601String().substring(0, 10)}';

Future<Set<String>> loadFinished(MetaStore meta, DateTime date) async {
  final raw = await meta.get(_key(date));
  if (raw == null) return {};
  try {
    return (jsonDecode(raw) as List).cast<String>().toSet();
  } catch (_) {
    return {};
  }
}

Future<void> setFinished(
    MetaStore meta, DateTime date, String exerciseKey, bool value) async {
  final set = await loadFinished(meta, date);
  value ? set.add(exerciseKey) : set.remove(exerciseKey);
  await meta.set(_key(date), set.isEmpty ? null : jsonEncode(set.toList()));
}
