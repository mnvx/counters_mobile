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

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _ticker;

  bool get running => _running;
  String get status => _status;
  String? get lastError => _lastError;
  DateTime? get lastRun => _lastRun;
  int get ocrSuccess => _ocrSuccess;
  int get uploaded => _uploaded;
  int get ocrFailed => _ocrFailed;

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
    if (!settings.canOcr && !settings.canUpload) {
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
      if (settings.canUpload) {
        await _uploadPass();
      }
      _lastRun = DateTime.now();
      _setStatus(_finalStatus(failed));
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

  void _setStatus(String s) {
    _status = s;
    notifyListeners();
  }
}
