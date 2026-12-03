import 'dart:async';
import 'dart:convert';

import '../data/stores.dart';
import 'exercise_key.dart';
import 'models.dart';

/// Отдых после подхода одного упражнения.
class RestSettings {
  const RestSettings({this.enabled = true, this.seconds = 180, this.auto = false});

  static const step = 5, minSeconds = 5, maxSeconds = 3600;

  /// Без отдыха нет ни строки на экране, ни запуска.
  final bool enabled;
  final int seconds;

  /// Запускать после «Готово».
  final bool auto;

  RestSettings copyWith({bool? enabled, int? seconds, bool? auto}) =>
      RestSettings(
        enabled: enabled ?? this.enabled,
        seconds: seconds ?? this.seconds,
        auto: auto ?? this.auto,
      );

  @override
  bool operator ==(Object other) =>
      other is RestSettings &&
      other.enabled == enabled &&
      other.seconds == seconds &&
      other.auto == auto;

  @override
  int get hashCode => Object.hash(enabled, seconds, auto);

  @override
  String toString() => 'RestSettings($enabled, $seconds, $auto)';
}

/// Значения, пока пользователь ничего не менял; null — отдыха не бывает.
RestSettings? defaultRest(ExerciseType type) => switch (type) {
      ExerciseType.strength => const RestSettings(),
      ExerciseType.timed => const RestSettings(seconds: 20),
      ExerciseType.cardio => null,
    };

/// Сохранённая настройка; [dirty] — изменена на телефоне и ещё не в таблице.
class RestEntry {
  const RestEntry(this.name, this.settings, {this.dirty = false});
  final String name;
  final RestSettings settings;
  final bool dirty;

  @override
  bool operator ==(Object other) =>
      other is RestEntry &&
      other.name == name &&
      other.settings == settings &&
      other.dirty == dirty;

  @override
  int get hashCode => Object.hash(name, settings, dirty);
}

/// Настройки отдыха по названиям упражнений. Хранятся одной записью MetaStore.
class RestStore {
  RestStore(this._meta);

  static const metaKey = 'timer.rest';

  final MetaStore _meta;
  final _changes = StreamController<void>.broadcast();
  Future<void> _queue = Future.value();

  Stream<void> get changes => _changes.stream;

  /// Записанное по ключам упражнений; испорченное пропускается.
  Future<Map<String, RestEntry>> entries() async {
    Object? json;
    try {
      json = jsonDecode(await _meta.get(metaKey) ?? '{}');
    } on FormatException {
      return {};
    }
    if (json is! Map) return {};
    final result = <String, RestEntry>{};
    for (final MapEntry(:key, :value) in json.entries) {
      if (value
          case {
            'name': final String name,
            'enabled': final bool enabled,
            'seconds': final int seconds,
            'auto': final bool auto,
          }
          when seconds >= RestSettings.minSeconds &&
              seconds <= RestSettings.maxSeconds) {
        result['$key'] = RestEntry(name,
            RestSettings(enabled: enabled, seconds: seconds, auto: auto),
            dirty: value['dirty'] == true);
      }
    }
    return result;
  }

  Future<RestSettings?> of(ProgramExercise e) async {
    final fallback = defaultRest(e.type);
    if (fallback == null) return null;
    return (await entries())[exerciseKey(e.name)]?.settings ?? fallback;
  }

  Future<void> set(ProgramExercise e, RestSettings s) => _update(
      (all) => all[exerciseKey(e.name)] = RestEntry(e.name, s, dirty: true));

  /// Итог синхронизации. Изменённое, пока она шла (отличается от [before]),
  /// остаётся и уйдёт в следующий раз.
  Future<void> applySynced(
          Map<String, RestEntry> before, Map<String, RestEntry> after) =>
      _update((all) {
        for (final MapEntry(:key, :value) in after.entries) {
          if (all[key] == before[key]) all[key] = value;
        }
      });

  /// Изменения идут по очереди: иначе два чтения-записи потеряли бы одно.
  Future<void> _update(void Function(Map<String, RestEntry>) change) {
    final result = _queue.then((_) async {
      final all = await entries();
      final old = Map.of(all);
      change(all);
      if (all.length == old.length &&
          all.entries.every((e) => old[e.key] == e.value)) {
        return;
      }
      await _meta.set(
          metaKey,
          jsonEncode({
            for (final MapEntry(:key, :value) in all.entries)
              key: {
                'name': value.name,
                'enabled': value.settings.enabled,
                'seconds': value.settings.seconds,
                'auto': value.settings.auto,
                'dirty': value.dirty,
              }
          }));
      _changes.add(null);
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
