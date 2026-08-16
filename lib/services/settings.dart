import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gemini_ocr.dart';
import 'ocr_provider.dart';
import 'qwen_ocr.dart';

class Settings extends ChangeNotifier {
  static const _kGeminiKey = 'gemini_api_key';
  static const _kQwenKey = 'qwen_api_key';
  static const _kQwenModel = 'qwen_model';
  static const _kEngine = 'ocr_engine';
  static const _kSheetId = 'sheet_id';
  static const _kSheetName = 'sheet_name';
  static const _kServiceAccount = 'service_account_json';

  String _geminiKey = '';
  String _qwenKey = '';
  String _qwenModel = '';
  OcrEngine _engine = OcrEngine.qwen;
  String _sheetId = '';
  String _sheetName = 'Sheet1';
  String _serviceAccountJson = '';

  String get geminiKey => _geminiKey;
  String get qwenKey => _qwenKey;

  /// Пусто — модель выбирается автоматически (самая свежая с картинками).
  String get qwenModel => _qwenModel;
  OcrEngine get engine => _engine;
  String get sheetId => _sheetId;
  String get sheetName => _sheetName;
  String get serviceAccountJson => _serviceAccountJson;

  /// Распознаватель по текущему выбору движка.
  OcrProvider buildOcr() => switch (_engine) {
        OcrEngine.gemini => GeminiOcr(_geminiKey),
        OcrEngine.qwen => QwenOcr(_qwenKey, model: _qwenModel),
      };

  /// Распознавание зависит только от ключа выбранного сервиса.
  bool get canOcr => buildOcr().isReady;

  /// Отправка в таблицу — только от настроек Google Sheets.
  bool get canUpload => _sheetId.isNotEmpty && _serviceAccountJson.isNotEmpty;

  bool get isConfigured => canOcr && canUpload;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _geminiKey = p.getString(_kGeminiKey) ?? '';
    _qwenKey = p.getString(_kQwenKey) ?? '';
    _qwenModel = p.getString(_kQwenModel) ?? '';
    // Выбор не сохранён — значит установка со старой версии: там, где уже
    // работал Gemini, ничего не меняем; на чистой установке ставим Qwen.
    final storedEngine = p.getString(_kEngine);
    _engine = storedEngine != null
        ? OcrEngineLabel.parse(storedEngine)
        : (_geminiKey.isNotEmpty ? OcrEngine.gemini : OcrEngine.qwen);
    _sheetId = p.getString(_kSheetId) ?? '';
    _sheetName = p.getString(_kSheetName) ?? 'Sheet1';
    _serviceAccountJson = p.getString(_kServiceAccount) ?? '';
    notifyListeners();
  }

  Future<void> save({
    String? geminiKey,
    String? qwenKey,
    String? qwenModel,
    OcrEngine? engine,
    String? sheetId,
    String? sheetName,
    String? serviceAccountJson,
  }) async {
    final p = await SharedPreferences.getInstance();
    if (geminiKey != null) {
      _geminiKey = geminiKey.trim();
      await p.setString(_kGeminiKey, _geminiKey);
    }
    if (qwenKey != null) {
      _qwenKey = qwenKey.trim();
      await p.setString(_kQwenKey, _qwenKey);
    }
    if (qwenModel != null) {
      _qwenModel = qwenModel.trim();
      await p.setString(_kQwenModel, _qwenModel);
    }
    if (engine != null) {
      _engine = engine;
      await p.setString(_kEngine, engine.id);
    }
    if (sheetId != null) {
      _sheetId = sheetId.trim();
      await p.setString(_kSheetId, _sheetId);
    }
    if (sheetName != null) {
      _sheetName = sheetName.trim().isEmpty ? 'Sheet1' : sheetName.trim();
      await p.setString(_kSheetName, _sheetName);
    }
    if (serviceAccountJson != null) {
      _serviceAccountJson = serviceAccountJson.trim();
      await p.setString(_kServiceAccount, _serviceAccountJson);
    }
    notifyListeners();
  }
}
