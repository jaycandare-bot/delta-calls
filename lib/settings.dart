import 'dart:convert';
import 'dart:io';

import 'engine.dart';
import 'models.dart';

/// App settings, saved to a small JSON file on the phone.
class AppSettings {
  final ScanParams params = ScanParams();
  int minScore = 55;
  int autoMinutes = 15; // 0 = off
  double riskUsd = 10;

  Map<String, dynamic> toJson() => {
        ...params.toJson(),
        'minScore': minScore,
        'autoMinutes': autoMinutes,
        'riskUsd': riskUsd,
      };

  static File get _file => File('${Directory.systemTemp.path}/delta_calls_settings.json');

  static Future<AppSettings> load() async {
    final s = AppSettings();
    try {
      final f = _file;
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) {
          s.params.loadJson(j);
          s.minScore = (toDouble(j['minScore']) ?? s.minScore).toInt();
          s.autoMinutes = (toDouble(j['autoMinutes']) ?? s.autoMinutes).toInt();
          s.riskUsd = toDouble(j['riskUsd']) ?? s.riskUsd;
        }
      }
    } catch (_) {
      // corrupt or missing file: keep defaults
    }
    return s;
  }

  Future<void> save() async {
    try {
      await _file.writeAsString(jsonEncode(toJson()));
    } catch (_) {}
  }
}
