import 'dart:convert';
import 'dart:io';

import 'package:googleapis/sheets/v4.dart' as sheets;
import 'package:googleapis_auth/auth_io.dart';
import 'package:intl/intl.dart';
import 'package:yaml/yaml.dart';

import 'photo_storage.dart';

class SheetsSync {
  SheetsSync({
    required this.serviceAccountJson,
    required this.spreadsheetId,
    required this.sheetName,
  });

  final String serviceAccountJson;
  final String spreadsheetId;
  final String sheetName;

  static const _scopes = [sheets.SheetsApi.spreadsheetsScope];

  Future<AutoRefreshingAuthClient> _client() async {
    final creds = ServiceAccountCredentials.fromJson(jsonDecode(serviceAccountJson));
    return clientViaServiceAccount(creds, _scopes);
  }

  Future<int> uploadAllUnprocessed() async {
    final dir = await PhotoStorage.dir();
    final ymls = <File>[];
    await for (final e in dir.list()) {
      if (e is File &&
          e.path.endsWith('.yml') &&
          !e.path.endsWith('.processed.yml')) {
        ymls.add(e);
      }
    }
    if (ymls.isEmpty) return 0;
    ymls.sort((a, b) => a.path.compareTo(b.path));

    final client = await _client();
    try {
      final api = sheets.SheetsApi(client);
      final rows = <List<Object>>[];
      final renamePlan = <File>[];
      final addedAt = DateFormat("yyyy-MM-dd'T'HH:mm:ss").format(DateTime.now());

      for (final f in ymls) {
        try {
          final raw = await f.readAsString();
          final y = loadYaml(raw);
          if (y is! Map) continue;
          final m = Map<String, dynamic>.from(y);
          rows.add([
            (m['meter_number'] ?? '').toString(),
            (m['tariff'] ?? '').toString(),
            (m['kwh'] ?? '').toString(),
            (m['reading_date'] ?? '').toString(),
            (m['photo'] ?? '').toString(),
            (m['recognized_at'] ?? '').toString(),
            addedAt,
          ]);
          renamePlan.add(f);
        } catch (_) {
          // skip malformed yml; will retry next pass
        }
      }
      if (rows.isEmpty) return 0;

      await api.spreadsheets.values.append(
        sheets.ValueRange(values: rows),
        spreadsheetId,
        '$sheetName!A:G',
        valueInputOption: 'USER_ENTERED',
        insertDataOption: 'INSERT_ROWS',
      );

      for (final f in renamePlan) {
        final newPath = f.path.replaceAll(RegExp(r'\.yml$'), '.processed.yml');
        try {
          await f.rename(newPath);
        } catch (_) {
          try {
            await File(newPath).writeAsString(await f.readAsString());
            await f.delete();
          } catch (_) {}
        }
      }
      return rows.length;
    } finally {
      client.close();
    }
  }

  Future<List<List<String>>> fetchLastRows({int limit = 1000}) async {
    final client = await _client();
    try {
      final api = sheets.SheetsApi(client);
      final res = await api.spreadsheets.values.get(
        spreadsheetId,
        '$sheetName!A:G',
      );
      final values = res.values ?? const [];
      final rows = values
          .map((r) => r.map((c) => c?.toString() ?? '').toList())
          .toList();
      if (rows.length <= limit) return rows.reversed.toList();
      return rows.sublist(rows.length - limit).reversed.toList();
    } finally {
      client.close();
    }
  }
}
