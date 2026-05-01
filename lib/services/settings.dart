import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Settings extends ChangeNotifier {
  static const _kGeminiKey = 'gemini_api_key';
  static const _kSheetId = 'sheet_id';
  static const _kSheetName = 'sheet_name';
  static const _kServiceAccount = 'service_account_json';

  String _geminiKey = '';
  String _sheetId = '';
  String _sheetName = 'Sheet1';
  String _serviceAccountJson = '';

  String get geminiKey => _geminiKey;
  String get sheetId => _sheetId;
  String get sheetName => _sheetName;
  String get serviceAccountJson => _serviceAccountJson;

  bool get isConfigured =>
      _geminiKey.isNotEmpty && _sheetId.isNotEmpty && _serviceAccountJson.isNotEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _geminiKey = p.getString(_kGeminiKey) ?? '';
    _sheetId = p.getString(_kSheetId) ?? '';
    _sheetName = p.getString(_kSheetName) ?? 'Sheet1';
    _serviceAccountJson = p.getString(_kServiceAccount) ?? '';
    notifyListeners();
  }

  Future<void> save({
    String? geminiKey,
    String? sheetId,
    String? sheetName,
    String? serviceAccountJson,
  }) async {
    final p = await SharedPreferences.getInstance();
    if (geminiKey != null) {
      _geminiKey = geminiKey.trim();
      await p.setString(_kGeminiKey, _geminiKey);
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
