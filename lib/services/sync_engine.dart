import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'gemini_ocr.dart';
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

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _ticker;

  bool get running => _running;
  String get status => _status;
  String? get lastError => _lastError;
  DateTime? get lastRun => _lastRun;
  int get ocrSuccess => _ocrSuccess;
  int get uploaded => _uploaded;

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

  Future<bool> _online() async {
    final r = await Connectivity().checkConnectivity();
    return r.any((e) => e != ConnectivityResult.none);
  }

  Future<void> runOnce() async {
    if (_running) return;
    if (!settings.isConfigured) {
      _setStatus('Не настроено: задайте ключ Gemini, Sheet ID и сервисный аккаунт');
      return;
    }
    if (!await _online()) {
      _setStatus('Нет сети');
      return;
    }
    _running = true;
    _lastError = null;
    notifyListeners();
    try {
      await _ocrPass();
      await _uploadPass();
      _lastRun = DateTime.now();
      _setStatus('Готово');
    } catch (e) {
      _lastError = e.toString();
      _setStatus('Ошибка: $e');
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  Future<void> _ocrPass() async {
    _setStatus('Распознавание...');
    final ocr = GeminiOcr(settings.geminiKey);
    final photos = await PhotoStorage.listPhotos();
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
        _lastError = 'OCR ${p.path.split('/').last}: $e';
        notifyListeners();
      }
    }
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
