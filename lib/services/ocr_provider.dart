import 'dart:convert';
import 'dart:io';

import 'package:exif/exif.dart';
import 'package:intl/intl.dart';
import 'package:yaml_writer/yaml_writer.dart';

import 'photo_storage.dart';

/// Через какой сервис распознавать фото.
enum OcrEngine { gemini, qwen }

extension OcrEngineLabel on OcrEngine {
  String get id => name;

  String get title => switch (this) {
        OcrEngine.gemini => 'Google Gemini',
        OcrEngine.qwen => 'Qwen (Alibaba)',
      };

  String get hint => switch (this) {
        OcrEngine.gemini => 'Не работает из России: Google блокирует по стране',
        OcrEngine.qwen => 'Работает из России',
      };

  static OcrEngine parse(String? s) => OcrEngine.values.firstWhere(
        (e) => e.name == s,
        orElse: () => OcrEngine.qwen,
      );
}

class OcrResult {
  OcrResult({
    required this.meterNumber,
    required this.tariff,
    required this.kwh,
    required this.readingDate,
    required this.raw,
  });

  final String? meterNumber;
  final String? tariff;
  final String? kwh;
  final String readingDate;
  final Map<String, dynamic> raw;

  Map<String, dynamic> toYamlMap(String photoFileName) {
    return {
      'photo': photoFileName,
      'meter_number': meterNumber ?? '',
      'tariff': tariff ?? '',
      'kwh': kwh ?? '',
      'reading_date': readingDate,
      'recognized_at': DateFormat("yyyy-MM-dd'T'HH:mm:ss").format(DateTime.now()),
    };
  }
}

/// Общая часть всех распознавателей: один и тот же промпт, разбор ответа,
/// подстановка даты из EXIF и запись .yml рядом с фото.
/// Наследники отвечают только за HTTP-вызов своего сервиса.
abstract class OcrProvider {
  static const timeout = Duration(seconds: 90);

  static const prompt = '''
Ты извлекаешь показания счётчика электроэнергии с фотографии.
Верни СТРОГО JSON с полями:
{
  "meter_number": "<серийный/идентификационный номер счётчика, как на корпусе или табло, либо пустая строка>",
  "tariff": "<обозначение тарифа, например T1/T2/день/ночь, либо пустая строка>",
  "kwh": "<основное показание в киловатт-часах, только число с точкой (например 12345.6), либо пустая строка>",
  "reading_date": "<дата на фото в формате YYYY-MM-DD, если её на фото нет — пустая строка>"
}
Только JSON, без пояснений.
''';

  /// Человекочитаемое имя сервиса — попадает в статусы и ошибки.
  String get label;

  /// Задан ли ключ для этого сервиса.
  bool get isReady;

  /// Распознать фото.
  Future<OcrResult> recognize(File photo);

  /// Проверка связи с этого устройства: что именно ответил сервис.
  Future<String> selfTest();

  Future<bool> processIfNeeded(File photo) async {
    final ymlPath = PhotoStorage.yamlPathFor(photo.path);
    final processedPath = PhotoStorage.processedYamlPathFor(photo.path);
    if (await File(ymlPath).exists() || await File(processedPath).exists()) {
      return false;
    }
    final result = await recognize(photo);
    final yaml = YamlWriter().write(
      result.toYamlMap(photo.uri.pathSegments.last),
    );
    await File(ymlPath).writeAsString(yaml);
    return true;
  }

  /// Разобрать текстовый ответ модели в результат.
  static Future<OcrResult> parse(String text, File photo) async {
    if (text.trim().isEmpty) {
      throw Exception('пустой ответ модели');
    }
    final data = jsonDecode(stripFence(text)) as Map<String, dynamic>;

    String? str(String k) {
      final v = data[k];
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    var date = str('reading_date') ?? '';
    if (date.isEmpty) {
      date = await photoDate(photo);
    }

    return OcrResult(
      meterNumber: str('meter_number'),
      tariff: str('tariff'),
      kwh: str('kwh'),
      readingDate: date,
      raw: data,
    );
  }

  static String stripFence(String s) {
    var t = s.trim();
    if (t.startsWith('```')) {
      final firstNl = t.indexOf('\n');
      if (firstNl > 0) t = t.substring(firstNl + 1);
      if (t.endsWith('```')) t = t.substring(0, t.length - 3);
    }
    t = t.trim();
    // Некоторые модели добавляют пояснение до/после JSON — берём сам объект.
    if (!t.startsWith('{')) {
      final start = t.indexOf('{');
      final end = t.lastIndexOf('}');
      if (start >= 0 && end > start) t = t.substring(start, end + 1);
    }
    return t.trim();
  }

  static Future<String> photoDate(File photo) async {
    try {
      final tags = await readExifFromBytes(await photo.readAsBytes());
      final raw = tags['EXIF DateTimeOriginal']?.printable ??
          tags['Image DateTime']?.printable;
      if (raw != null && raw.isNotEmpty) {
        final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})').firstMatch(raw);
        if (m != null) return '${m[1]}-${m[2]}-${m[3]}';
      }
    } catch (_) {}
    final stat = await photo.stat();
    return DateFormat('yyyy-MM-dd').format(stat.modified);
  }

  static String trimBody(String s) =>
      s.length > 800 ? '${s.substring(0, 800)}…' : s;

  static String maskedKey(String apiKey) {
    if (apiKey.isEmpty) return 'не задан';
    final tail = apiKey.length <= 4 ? apiKey : apiKey.substring(apiKey.length - 4);
    return '${apiKey.length} символов, оканчивается на …$tail';
  }
}
