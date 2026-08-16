import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'ocr_provider.dart';

class GeminiOcr extends OcrProvider {
  GeminiOcr(this.apiKey, {this.model = 'gemini-flash-latest'});

  final String apiKey;
  final String model;

  @override
  String get label => 'Gemini';

  @override
  bool get isReady => apiKey.isNotEmpty;

  Uri _url() => Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model'
        ':generateContent?key=$apiKey',
      );

  @override
  Future<OcrResult> recognize(File photo) async {
    final b64 = base64Encode(await photo.readAsBytes());
    final body = {
      'contents': [
        {
          'parts': [
            {'text': OcrProvider.prompt},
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
    final resp = await http
        .post(
          _url(),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(OcrProvider.timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(
        'Gemini ${resp.statusCode}: ${OcrProvider.trimBody(resp.body)}',
      );
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw Exception('Gemini: пустой ответ');
    }
    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    final text = parts?.map((p) => p['text']).whereType<String>().join().trim() ?? '';
    return OcrProvider.parse(text, photo);
  }

  @override
  Future<String> selfTest() async {
    final out = StringBuffer();
    out.writeln('Сервис: Google Gemini');
    out.writeln('Модель: $model');
    out.writeln('Ключ: ${OcrProvider.maskedKey(apiKey)}');
    out.writeln('Время устройства: ${DateTime.now()}');
    if (apiKey.isEmpty) {
      out.writeln('\nКлюч Gemini не задан в настройках этого телефона.');
      return out.toString();
    }
    final body = {
      'contents': [
        {
          'parts': [
            {'text': 'Ответь одним словом: ok'}
          ]
        }
      ]
    };
    try {
      final resp = await http
          .post(
            _url(),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(OcrProvider.timeout);
      out.writeln('\nHTTP ${resp.statusCode}');
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        out.writeln('Связь с Gemini работает.');
      } else {
        out.writeln(OcrProvider.trimBody(utf8.decode(resp.bodyBytes)));
        out.writeln('\n${_hint(resp.statusCode, resp.body)}');
      }
    } catch (e) {
      out.writeln('\nЗапрос не дошёл: $e');
      out.writeln(
        '\nПохоже на проблему сети этого телефона: нет интернета, '
        'VPN/фильтрация, либо сбиты дата и время (тогда ломается защищённое '
        'соединение). Проверьте дату/время и попробуйте другую сеть.',
      );
    }
    return out.toString();
  }

  String _hint(int code, String body) {
    final b = body.toLowerCase();
    if (b.contains('user location') || b.contains('location is not supported')) {
      return 'Google не обслуживает запросы из этой страны. VPN помогает только '
          'если он гонит через себя трафик всех приложений, а не выбранных. '
          'Проще переключиться на Qwen в настройках выше — он работает из России.';
    }
    if (code == 400 && b.contains('api key')) {
      return 'Ключ Gemini неверный или скопирован не полностью. '
          'Вставьте его заново в настройках этого телефона.';
    }
    if (code == 403) {
      return 'Ключ есть, но доступ запрещён: проверьте, что ключ создан '
          'в том же аккаунте и не имеет ограничений.';
    }
    if (code == 404) {
      return 'Модель "$model" недоступна для этого ключа.';
    }
    if (code == 429) {
      return 'Превышен лимит запросов ключа. Подождите и повторите.';
    }
    if (code >= 500) {
      return 'Временная ошибка на стороне Google. Повторите позже.';
    }
    return 'Покажите этот текст целиком — по нему видно точную причину.';
  }
}
