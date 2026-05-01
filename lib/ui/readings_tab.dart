import 'package:flutter/material.dart';

import '../services/settings.dart';
import '../services/sheets_sync.dart';

class ReadingsTab extends StatefulWidget {
  const ReadingsTab({super.key, required this.settings});

  final Settings settings;

  @override
  State<ReadingsTab> createState() => _ReadingsTabState();
}

class _ReadingsTabState extends State<ReadingsTab> {
  bool _loading = false;
  String? _error;
  List<List<String>> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!widget.settings.isConfigured) {
      setState(() {
        _error = 'Настройте сервисный аккаунт и Sheet ID на вкладке «Настройки».';
        _rows = const [];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = SheetsSync(
        serviceAccountJson: widget.settings.serviceAccountJson,
        spreadsheetId: widget.settings.sheetId,
        sheetName: widget.settings.sheetName,
      );
      final rows = await s.fetchLastRows(limit: 1000);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Показания'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          )
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(child: Text(_error!, textAlign: TextAlign.center)),
      );
    }
    if (_rows.isEmpty) {
      return const Center(child: Text('Пусто'));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        itemCount: _rows.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final r = _rows[i];
          String at(int idx) => r.length > idx ? r[idx] : '';
          final meter = at(0);
          final tariff = at(1);
          final kwh = at(2);
          final readingDate = at(3);
          final addedAt = at(6);
          return ListTile(
            dense: true,
            title: Text('$meter  •  $kwh кВт·ч'),
            subtitle: Text('тариф: $tariff   дата: $readingDate'),
            trailing: Text(addedAt, style: const TextStyle(fontSize: 11)),
          );
        },
      ),
    );
  }
}
