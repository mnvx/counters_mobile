import 'dart:convert';
import 'dart:io';

import 'package:exif/exif.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:yaml_writer/yaml_writer.dart';

import 'photo_storage.dart';

class GeminiOcrResult {
  GeminiOcrResult({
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

class GeminiOcr {
  GeminiOcr(this.apiKey, {this.model = 'gemini-3-flash-preview'});

  final String apiKey;
  final String model;

  static const _prompt = '''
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

  Future<GeminiOcrResult> recognize(File photo) async {
    final bytes = await photo.readAsBytes();
    final b64 = base64Encode(bytes);
    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );
    final body = {
      'contents': [
        {
          'parts': [
            {'text': _prompt},
            {
              'inline_data': {
                'mime_type': 'image/jpeg',
                'data': b64,
              }
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.1,
      }
    };
    final resp = await http.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Gemini ${resp.statusCode}: ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw Exception('Gemini: пустой ответ');
    }
    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    final text = parts?.map((p) => p['text']).whereType<String>().join().trim() ?? '';
    if (text.isEmpty) {
      throw Exception('Gemini: пустой текст');
    }
    final cleaned = _stripFence(text);
    final data = jsonDecode(cleaned) as Map<String, dynamic>;

    String? str(String k) {
      final v = data[k];
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    var date = str('reading_date') ?? '';
    if (date.isEmpty) {
      date = await _photoDate(photo);
    }

    return GeminiOcrResult(
      meterNumber: str('meter_number'),
      tariff: str('tariff'),
      kwh: str('kwh'),
      readingDate: date,
      raw: data,
    );
  }

  static String _stripFence(String s) {
    var t = s.trim();
    if (t.startsWith('```')) {
      final firstNl = t.indexOf('\n');
      if (firstNl > 0) t = t.substring(firstNl + 1);
      if (t.endsWith('```')) t = t.substring(0, t.length - 3);
    }
    return t.trim();
  }

  static Future<String> _photoDate(File photo) async {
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
}
