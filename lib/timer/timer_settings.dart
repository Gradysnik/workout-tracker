import 'dart:convert';

import '../data/stores.dart';

/// Встроенные мелодии сигнала; [file] — имя ресурса в android/res/raw
/// (и ветка в MainActivity).
enum AlertTone {
  beep('Сигнал', 'beep'),
  bell('Колокол', 'bell'),
  double_('Двойной', 'double_beep');

  const AlertTone(this.label, this.file);
  final String label;
  final String file;
}

class TimerSettings {
  const TimerSettings({
    this.restEnabled = false,
    this.restSeconds = 180,
    this.sound = true,
    this.vibration = true,
    this.tone = AlertTone.beep,
  });

  static const metaKey = 'timer.settings';
  static const restStep = 15, minRest = 15, maxRest = 3600;

  final bool restEnabled;
  final int restSeconds;
  final bool sound;
  final bool vibration;
  final AlertTone tone;

  TimerSettings copyWith({
    bool? restEnabled,
    int? restSeconds,
    bool? sound,
    bool? vibration,
    AlertTone? tone,
  }) =>
      TimerSettings(
        restEnabled: restEnabled ?? this.restEnabled,
        restSeconds: restSeconds ?? this.restSeconds,
        sound: sound ?? this.sound,
        vibration: vibration ?? this.vibration,
        tone: tone ?? this.tone,
      );

  /// Отсутствующие и испорченные значения заменяются значениями по умолчанию.
  static Future<TimerSettings> load(MetaStore meta) async {
    const d = TimerSettings();
    Object? json;
    try {
      json = jsonDecode(await meta.get(metaKey) ?? '{}');
    } on FormatException {
      return d;
    }
    if (json is! Map) return d;
    T read<T>(String key, T fallback) {
      final v = (json as Map)[key];
      return v is T ? v : fallback;
    }

    final seconds = read('restSeconds', d.restSeconds);
    return TimerSettings(
      restEnabled: read('restEnabled', d.restEnabled),
      restSeconds:
          seconds < minRest || seconds > maxRest ? d.restSeconds : seconds,
      sound: read('sound', d.sound),
      vibration: read('vibration', d.vibration),
      tone: AlertTone.values.asNameMap()[json['tone']] ?? d.tone,
    );
  }

  Future<void> save(MetaStore meta) => meta.set(
      metaKey,
      jsonEncode({
        'restEnabled': restEnabled,
        'restSeconds': restSeconds,
        'sound': sound,
        'vibration': vibration,
        'tone': tone.name,
      }));
}
