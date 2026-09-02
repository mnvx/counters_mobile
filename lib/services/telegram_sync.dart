import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:yaml/yaml.dart';

import 'photo_storage.dart';

/// Сколько записей ушло в канал за проход и сколько ещё осталось.
class TelegramPassResult {
  const TelegramPassResult({required this.sent, required this.pending});

  final int sent;
  final int pending;
}

/// Telegram попросил притормозить (HTTP 429).
class TelegramRetryAfter implements Exception {
  const TelegramRetryAfter(this.seconds);

  final int seconds;

  @override
  String toString() => 'Telegram просит подождать $seconds с (лимит частоты)';
}

/// Отправка распознанных показаний вместе с фото в Telegram-канал.
///
/// Полностью независима от выгрузки в Google Sheets: свой признак «уже
/// отправлено» (файл-маркер `<фото>.tg.done` рядом со снимком), свои ошибки и
/// свой статус. Поэтому недоступный Telegram не мешает таблице, а упавшая
/// таблица не мешает каналу. Читатели канала добавляются в самом Telegram —
/// приложение знает только chat_id, менять его при новом подписчике не нужно.
class TelegramSync {
  TelegramSync({required this.botToken, required this.chatIds});

  /// Адресаты одной строкой из настроек: обычно один канал, но список через
  /// запятую тоже поддерживаем.
  factory TelegramSync.parse({
    required String botToken,
    required String chatIdsRaw,
  }) {
    return TelegramSync(
      botToken: botToken.trim(),
      chatIds: parseChatIds(chatIdsRaw),
    );
  }

  final String botToken;
  final List<String> chatIds;

  static const _api = 'https://api.telegram.org';
  static const _timeout = Duration(seconds: 90);

  /// Загрузка через sendPhoto ограничена 10 МБ; крупнее уходит документом.
  static const _photoLimitBytes = 10 * 1024 * 1024;

  /// Подпись у фото в Telegram не длиннее 1024 символов.
  static const _captionLimit = 1024;

  /// У канала лимит примерно 20 сообщений в минуту. Поэтому за один проход
  /// отправляем небольшую пачку с паузами, а накопившийся архив фото
  /// догоняется следующими тиками синхронизации.
  static const perPassLimit = 15;
  static const _gap = Duration(milliseconds: 1500);

  static List<String> parseChatIds(String raw) => raw
      .split(RegExp(r'[\s,;]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  bool get isReady => botToken.isNotEmpty && chatIds.isNotEmpty;

  /// Отправляет всё, что ещё не отправлено, включая фото, сделанные до
  /// подключения канала: признак отправки — отдельный маркер, поэтому старые
  /// снимки с уже выгруженными в таблицу показаниями тоже попадут в канал.
  Future<TelegramPassResult> sendAllUnsent() async {
    if (!isReady) return const TelegramPassResult(sent: 0, pending: 0);

    final dir = await PhotoStorage.dir();
    final ymls = <File>[];
    await for (final e in dir.list()) {
      if (e is File && e.path.endsWith('.yml')) ymls.add(e);
    }
    // По возрастанию имени — имена файлов начинаются с даты и времени, значит
    // в канал показания уйдут в хронологическом порядке.
    ymls.sort((a, b) => a.path.compareTo(b.path));

    var sent = 0;
    var pending = 0;
    for (final f in ymls) {
      final markerPath = PhotoStorage.telegramMarkerPathFor(f.path);
      final already = await _sentChats(markerPath);
      final todo = chatIds.where((c) => !already.contains(c)).toList();
      if (todo.isEmpty) continue;
      if (sent >= perPassLimit) {
        pending++;
        continue;
      }

      final Map<String, dynamic> data;
      try {
        final y = loadYaml(await f.readAsString());
        if (y is! Map) continue; // битый yml — пропускаем, повторим позже
        data = Map<String, dynamic>.from(y);
      } catch (_) {
        continue;
      }

      final base = PhotoStorage.baseOf(f.path);
      final photo = await PhotoStorage.photoForBase(base);
      final caption = buildCaption(data, photo == null);

      var delivered = false;
      for (final chatId in todo) {
        await _withRetryAfter(() => _deliver(
              chatId: chatId,
              caption: caption,
              photo: photo,
            ));
        // Отмечаем каждого адресата сразу: если следующий упадёт, повторной
        // отправки уже доставленным не будет.
        await _markSent(markerPath, chatId);
        delivered = true;
        await Future<void>.delayed(_gap);
      }
      if (delivered) sent++;
    }
    return TelegramPassResult(sent: sent, pending: pending);
  }

  /// Подпись к фото: те же поля, что уходят в таблицу.
  static String buildCaption(Map<String, dynamic> m, bool photoMissing) {
    String v(String key) => (m[key] ?? '').toString().trim();
    final lines = <String>[
      '<b>Показания счётчика</b>',
      if (v('meter_number').isNotEmpty) 'Счётчик: ${_esc(v('meter_number'))}',
      if (v('tariff').isNotEmpty) 'Тариф: ${_esc(v('tariff'))}',
      if (v('kwh').isNotEmpty) 'Показание: <b>${_esc(v('kwh'))}</b> кВт·ч',
      if (v('reading_date').isNotEmpty) 'Дата показания: ${_esc(v('reading_date'))}',
      if (v('recognized_at').isNotEmpty) 'Распознано: ${_esc(v('recognized_at'))}',
      if (v('photo').isNotEmpty) 'Файл: <code>${_esc(v('photo'))}</code>',
      if (photoMissing) '<i>Файл фото не найден на телефоне</i>',
    ];
    final text = lines.join('\n');
    return text.length <= _captionLimit
        ? text
        : '${text.substring(0, _captionLimit - 1)}…';
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  /// Проверка настроек: кто бот, виден ли ему канал и может ли он там писать.
  /// Последнее проверяется единственным надёжным способом — пробным
  /// сообщением, поэтому в канале появится строчка «Проверка связи».
  Future<String> selfTest() async {
    final out = <String>[];
    if (botToken.isEmpty) return 'Не задан токен бота.';
    if (chatIds.isEmpty) return 'Не задан ID канала.';
    try {
      final me = await _call('getMe', const {});
      final r = me['result'] as Map<String, dynamic>?;
      out.add('Бот: @${r?['username'] ?? '?'} (id ${r?['id'] ?? '?'})');
    } catch (e) {
      return 'Токен не принят: $e\n\nПроверьте, что скопировали токен '
          'из @BotFather целиком, вместе с цифрами до двоеточия.';
    }
    for (final chatId in chatIds) {
      try {
        final chat = await _call('getChat', {'chat_id': chatId});
        final r = chat['result'] as Map<String, dynamic>?;
        out.add('Канал $chatId: «${r?['title'] ?? r?['username'] ?? '?'}» '
            '(${r?['type'] ?? '?'})');
      } catch (e) {
        out.add('Канал $chatId: НЕ найден — $e');
        out.add('  Проверьте: id начинается с -100, и бот добавлен '
            'в администраторы канала.');
        continue;
      }
      try {
        await _call('sendMessage', {
          'chat_id': chatId,
          'text': 'Проверка связи: приложение «Счётчики» подключено к каналу.',
        });
        out.add('  Пробное сообщение отправлено — всё работает.');
      } catch (e) {
        out.add('  Писать в канал не получается — $e');
        out.add('  Дайте боту право «Публикация сообщений» '
            'в администраторах канала.');
      }
    }
    return out.join('\n');
  }

  Future<void> _deliver({
    required String chatId,
    required String caption,
    File? photo,
  }) async {
    if (photo == null) {
      await _call('sendMessage', {
        'chat_id': chatId,
        'text': caption,
        'parse_mode': 'HTML',
      });
      return;
    }
    final size = await photo.length();
    final asDocument = size > _photoLimitBytes;
    await _multipart(
      asDocument ? 'sendDocument' : 'sendPhoto',
      asDocument ? 'document' : 'photo',
      photo,
      {'chat_id': chatId, 'caption': caption, 'parse_mode': 'HTML'},
    );
  }

  /// Один повтор после 429: дальше проход прекращаем, чтобы не долбить API —
  /// остаток уйдёт на следующем тике.
  Future<void> _withRetryAfter(Future<void> Function() action) async {
    try {
      await action();
    } on TelegramRetryAfter catch (e) {
      final wait = e.seconds.clamp(1, 60);
      await Future<void>.delayed(Duration(seconds: wait));
      await action();
    }
  }

  Uri _uri(String method) => Uri.parse('$_api/bot$botToken/$method');

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, String> fields,
  ) async {
    final res = await http.post(_uri(method), body: fields).timeout(_timeout);
    return _decode(method, res.statusCode, res.body);
  }

  Future<Map<String, dynamic>> _multipart(
    String method,
    String fileField,
    File file,
    Map<String, String> fields,
  ) async {
    final req = http.MultipartRequest('POST', _uri(method))
      ..fields.addAll(fields)
      ..files.add(await http.MultipartFile.fromPath(fileField, file.path));
    final streamed = await req.send().timeout(_timeout);
    final res = await http.Response.fromStream(streamed);
    return _decode(method, res.statusCode, res.body);
  }

  Map<String, dynamic> _decode(String method, int status, String body) {
    Map<String, dynamic>? json;
    try {
      final d = jsonDecode(body);
      if (d is Map<String, dynamic>) json = d;
    } catch (_) {}
    if (json != null && json['ok'] == true) return json;

    final desc = json?['description']?.toString() ?? 'HTTP $status';
    final retryAfter =
        (json?['parameters'] as Map?)?['retry_after'] as int? ?? 0;
    if (status == 429 || retryAfter > 0) {
      throw TelegramRetryAfter(retryAfter > 0 ? retryAfter : 30);
    }
    throw Exception('$method: $desc');
  }

  /// В маркере — по одному chat_id на строку: так список адресатов можно
  /// расширить, не пересылая старое тем, кто уже получил.
  Future<Set<String>> _sentChats(String markerPath) async {
    final f = File(markerPath);
    if (!await f.exists()) return <String>{};
    try {
      return (await f.readAsLines())
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _markSent(String markerPath, String chatId) async {
    try {
      await File(markerPath)
          .writeAsString('$chatId\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // Не смогли записать маркер — сообщение уйдёт повторно на следующем
      // проходе. Дубль в канале лучше, чем потерянные показания.
    }
  }
}
