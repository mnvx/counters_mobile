import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'ocr_provider.dart';

/// Распознавание через Qwen (Alibaba Cloud Model Studio / DashScope),
/// OpenAI-совместимый endpoint. Работает из России — в отличие от Gemini,
/// который отбивает запросы по стране («User location is not supported»).
class QwenOcr extends OcrProvider {
  QwenOcr(this.apiKey, {String model = ''}) : _model = model.trim();

  final String apiKey;

  /// Пусто — выбрать свежую vision-модель автоматически.
  final String _model;

  /// Аккаунты Alibaba международный и китайский — разные, ключ работает
  /// только на «своём» эндпоинте. Подбираем сами, чтобы не заставлять
  /// пользователя знать, где он зарегистрировался.
  static const _bases = [
    'https://dashscope-intl.aliyuncs.com/compatible-mode/v1', // Сингапур
    'https://dashscope.aliyuncs.com/compatible-mode/v1', // Китай
  ];

  /// Обновляемый самой Alibaba алиас: всегда указывает на последний снапшот.
  /// Используется, если список моделей недоступен.
  static const _fallbackModel = 'qwen-vl-max-latest';

  /// Резолв стоит одного запроса — держим на время работы приложения.
  static String? _resolvedBase;
  static String? _resolvedModel;

  @override
  String get label => 'Qwen';

  @override
  bool get isReady => apiKey.isNotEmpty;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      };

  /// Один запрос списка моделей решает сразу две задачи: какой эндпоинт
  /// принимает этот ключ и какая свежая модель на нём доступна. Так приложение
  /// не устаревает вместе с зашитым именем модели.
  Future<void> _resolve() async {
    final needModel = _model.isEmpty && _resolvedModel == null;
    if (_resolvedBase != null && !needModel) return;
    for (final base in _bases) {
      final ids = await _fetchModels(base);
      if (ids == null) continue; // ключ не от этого региона либо сеть не дошла
      _resolvedBase = base;
      _resolvedModel ??= pickBestModel(ids) ?? _fallbackModel;
      return;
    }
    _resolvedBase ??= _bases.first;
    _resolvedModel ??= _fallbackModel;
  }

  Future<List<String>?> _fetchModels(String base) async {
    try {
      final resp = await http
          .get(Uri.parse('$base/models'), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      return (data['data'] as List<dynamic>? ?? [])
          .map((e) => (e as Map<String, dynamic>)['id']?.toString() ?? '')
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<String> resolveModel() async {
    if (_model.isNotEmpty) return _model;
    await _resolve();
    return _resolvedModel ?? _fallbackModel;
  }

  Future<String> resolveBase() async {
    await _resolve();
    return _resolvedBase ?? _bases.first;
  }

  /// Самая свежая модель с поддержкой картинок из списка. null — подходящих нет.
  static String? pickBestModel(List<String> ids) {
    final vision = ids.where(_looksLikeVisionModel).toList();
    if (vision.isEmpty) return null;
    vision.sort((a, b) => _score(b).compareTo(_score(a)));
    return vision.first;
  }

  /// Модели, понимающие изображения: линейка *-vl-* и qwen-vl-*.
  /// Мыслящие (-thinking) и OCR-узкоспециальные пропускаем: первые медленные,
  /// вторые возвращают голый текст вместо рассуждения о том, какое из чисел —
  /// показание.
  static bool _looksLikeVisionModel(String id) {
    final s = id.toLowerCase();
    if (!s.contains('vl')) return false;
    if (s.contains('thinking') || s.contains('ocr')) return false;
    return s.startsWith('qwen');
  }

  /// Чем свежее и мощнее — тем выше. Версия важнее уровня, уровень важнее
  /// того, снапшот это или алиас; при равенстве предпочитаем алиас -latest,
  /// который обновляется сам.
  static int _score(String id) {
    final s = id.toLowerCase();
    final v = RegExp(r'qwen(\d+(?:\.\d+)?)').firstMatch(s);
    final version = v == null ? 0.0 : (double.tryParse(v.group(1)!) ?? 0.0);
    final tier = s.contains('max')
        ? 3
        : s.contains('plus')
            ? 2
            : s.contains('flash')
                ? 1
                : 0;
    final latest = s.endsWith('-latest') ? 1 : 0;
    return (version * 1000).round() * 100 + tier * 10 + latest;
  }

  @override
  Future<OcrResult> recognize(File photo) async {
    final model = await resolveModel();
    final base = await resolveBase();
    final b64 = base64Encode(await photo.readAsBytes());
    final resp = await http
        .post(
          Uri.parse('$base/chat/completions'),
          headers: _headers,
          body: jsonEncode({
            'model': model,
            'messages': [
              {
                'role': 'user',
                'content': [
                  {
                    'type': 'image_url',
                    'image_url': {'url': 'data:image/jpeg;base64,$b64'},
                  },
                  {'type': 'text', 'text': OcrProvider.prompt},
                ],
              }
            ],
            'temperature': 0.1,
            'response_format': {'type': 'json_object'},
          }),
        )
        .timeout(OcrProvider.timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(
        'Qwen ($model) ${resp.statusCode}: ${OcrProvider.trimBody(resp.body)}',
      );
    }
    // Ответ приходит в UTF-8; resp.body декодирует как latin1, если сервер
    // не прислал charset — берём байты сами, иначе кириллица в тарифе ломается.
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final choices = decoded['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      throw Exception('Qwen: пустой ответ');
    }
    final message = choices.first['message'] as Map<String, dynamic>?;
    final text = _contentText(message?['content']);
    return OcrProvider.parse(text, photo);
  }

  /// content бывает строкой или массивом частей — поддерживаем оба варианта.
  static String _contentText(dynamic content) {
    if (content is String) return content;
    if (content is List) {
      return content
          .map((p) => p is Map ? p['text'] : null)
          .whereType<String>()
          .join();
    }
    return '';
  }

  @override
  Future<String> selfTest() async {
    final out = StringBuffer();
    out.writeln('Сервис: Qwen (Alibaba)');
    out.writeln('Ключ: ${OcrProvider.maskedKey(apiKey)}');
    out.writeln('Время устройства: ${DateTime.now()}');
    if (apiKey.isEmpty) {
      out.writeln('\nКлюч Qwen не задан в настройках этого телефона.');
      return out.toString();
    }
    final model = await resolveModel();
    final base = await resolveBase();
    out.writeln('Модель: $model${_model.isEmpty ? ' (выбрана автоматически)' : ''}');
    out.writeln('Сервер: ${Uri.parse(base).host}');
    try {
      final resp = await http
          .post(
            Uri.parse('$base/chat/completions'),
            headers: _headers,
            body: jsonEncode({
              'model': model,
              'messages': [
                {'role': 'user', 'content': 'Ответь одним словом: ok'}
              ],
            }),
          )
          .timeout(OcrProvider.timeout);
      out.writeln('\nHTTP ${resp.statusCode}');
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        out.writeln('Связь с Qwen работает.');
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
    if (code == 401 || b.contains('invalid api-key') || b.contains('invalidapikey')) {
      return 'Ключ Qwen неверный или скопирован не полностью. '
          'Создайте ключ в Alibaba Cloud Model Studio и вставьте заново.';
    }
    if (code == 403) {
      return 'Доступ запрещён: для аккаунта не активирована модель '
          'или не подключён Model Studio.';
    }
    if (code == 404) {
      return 'Модель недоступна для этого ключа. Очистите поле «Модель Qwen», '
          'чтобы приложение выбрало доступную автоматически.';
    }
    if (code == 429) {
      return 'Превышен лимит запросов. Подождите и повторите.';
    }
    if (code >= 500) {
      return 'Временная ошибка на стороне Alibaba. Повторите позже.';
    }
    return 'Покажите этот текст целиком — по нему видно точную причину.';
  }
}
