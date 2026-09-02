import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'photo_storage.dart';
import 'settings.dart';
import 'sheets_sync.dart';

class SyncEngine extends ChangeNotifier {
  SyncEngine(this.settings);

  final Settings settings;

  bool _running = false;
  String _status = 'Ожидание';
  String? _lastError;
  DateTime? _lastRun;
  int _ocrSuccess = 0;
  int _uploaded = 0;
  int _ocrFailed = 0;

  // Telegram живёт своей жизнью: свой статус, своя ошибка, свои счётчики —
  // чтобы в интерфейсе было видно отдельно от выгрузки в таблицу.
  String _tgStatus = 'Ожидание';
  String? _tgError;
  int _tgSent = 0;
  int _tgPending = 0;
  DateTime? _tgLastRun;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _ticker;

  bool get running => _running;
  String get status => _status;
  String? get lastError => _lastError;
  DateTime? get lastRun => _lastRun;
  int get ocrSuccess => _ocrSuccess;
  int get uploaded => _uploaded;
  int get ocrFailed => _ocrFailed;
  String get tgStatus => _tgStatus;
  String? get tgError => _tgError;
  int get tgSent => _tgSent;
  int get tgPending => _tgPending;
  DateTime? get tgLastRun => _tgLastRun;

  void start() {
    _connSub ??= Connectivity().onConnectivityChanged.listen((_) {
      runOnce();
    });
    _ticker ??= Timer.periodic(const Duration(minutes: 2), (_) => runOnce());
    runOnce();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  /// Оффлайн только если система прямо сказала «none».
  /// Пустой или незнакомый ответ не считаем отсутствием сети: на части
  /// прошивок connectivity_plus отдаёт его при работающем интернете, и раньше
  /// из-за этого синхронизация не стартовала вообще.
  Future<bool> _likelyOffline() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r.isNotEmpty && r.every((e) => e == ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  Future<void> runOnce() async {
    if (_running) return;
    if (!settings.canOcr && !settings.canUpload && !settings.canTelegram) {
      _setStatus('Не настроено: задайте ключ Gemini, Sheet ID и сервисный аккаунт');
      return;
    }
    if (await _likelyOffline()) {
      _setStatus('Нет сети');
      return;
    }
    _running = true;
    _lastError = null;
    notifyListeners();
    try {
      var failed = 0;
      if (settings.canOcr) {
        failed = await _ocrPass();
      }
      String? sheetsError;
      if (settings.canUpload) {
        try {
          await _uploadPass();
        } catch (e) {
          sheetsError = e.toString();
        }
      }
      // Telegram отправляем всегда, даже если таблица не настроена или
      // отвалилась: это независимый канал доставки.
      await _telegramPass();
      _lastRun = DateTime.now();
      if (sheetsError != null) {
        _lastError = sheetsError;
        _setStatus('Ошибка отправки в таблицу: $sheetsError');
      } else {
        _setStatus(_finalStatus(failed));
      }
    } catch (e) {
      _lastError = e.toString();
      _setStatus('Ошибка: $e');
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  String _finalStatus(int failed) {
    if (!settings.canOcr) {
      return 'Не задан ключ ${settings.buildOcr().label} — фото не распознаются';
    }
    if (failed > 0) {
      return 'Готово, но не распознано фото: $failed — см. ошибку ниже';
    }
    if (!settings.canUpload) {
      return 'Распознано, но в таблицу не отправлено: '
          'не заданы Sheet ID и сервисный аккаунт';
    }
    return 'Готово';
  }

  Future<int> _ocrPass() async {
    _setStatus('Распознавание...');
    final ocr = settings.buildOcr();
    final photos = await PhotoStorage.listPhotos();
    var failed = 0;
    for (final p in photos) {
      final ymlExists = await File(PhotoStorage.yamlPathFor(p.path)).exists();
      final processedExists =
          await File(PhotoStorage.processedYamlPathFor(p.path)).exists();
      if (ymlExists || processedExists) continue;
      try {
        final ok = await ocr.processIfNeeded(p);
        if (ok) _ocrSuccess++;
        notifyListeners();
      } catch (e) {
        failed++;
        _ocrFailed++;
        _lastError = 'OCR ${p.path.split('/').last}: $e';
        notifyListeners();
      }
    }
    return failed;
  }

  Future<void> _uploadPass() async {
    _setStatus('Отправка в Google Sheets...');
    final s = SheetsSync(
      serviceAccountJson: settings.serviceAccountJson,
      spreadsheetId: settings.sheetId,
      sheetName: settings.sheetName,
    );
    final n = await s.uploadAllUnprocessed();
    _uploaded += n;
    notifyListeners();
  }

  /// Отправка в канал: своя ошибка и свой статус — падение здесь не должно
  /// влиять ни на распознавание, ни на Google Sheets.
  Future<void> _telegramPass() async {
    if (!settings.telegramEnabled) {
      _setTgStatus('Отключено');
      return;
    }
    if (!settings.canTelegram) {
      _setTgStatus('Не настроено: задайте токен бота и ID канала');
      return;
    }
    _tgError = null;
    _setTgStatus('Отправка в Telegram...');
    try {
      final r = await settings.buildTelegram().sendAllUnsent();
      _tgSent += r.sent;
      _tgPending = r.pending;
      _tgLastRun = DateTime.now();
      if (r.pending > 0) {
        _setTgStatus('Отправлено: ${r.sent}, осталось ${r.pending} — '
            'дошлём порциями');
      } else if (r.sent > 0) {
        _setTgStatus('Отправлено в канал: ${r.sent}');
      } else {
        _setTgStatus('Всё отправлено');
      }
    } catch (e) {
      _tgError = e.toString();
      _setTgStatus('Ошибка Telegram: $e');
    }
  }

  void _setTgStatus(String s) {
    _tgStatus = s;
    notifyListeners();
  }

  void _setStatus(String s) {
    _status = s;
    notifyListeners();
  }
}
