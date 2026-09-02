import 'dart:io';

import 'package:flutter/material.dart';
import 'package:yaml/yaml.dart';

import '../services/photo_storage.dart';
import '../services/sync_engine.dart';

class PhotosTab extends StatefulWidget {
  const PhotosTab({super.key, required this.engine});

  final SyncEngine engine;

  @override
  State<PhotosTab> createState() => PhotosTabState();
}

class PhotosTabState extends State<PhotosTab> {
  List<File> _photos = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    refresh();
    widget.engine.addListener(_onEngine);
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngine);
    super.dispose();
  }

  void _onEngine() {
    if (!mounted) return;
    if (widget.engine.running) {
      setState(() {}); // обновить баннер статуса
    } else {
      refresh();
    }
  }

  Future<void> refresh() async {
    setState(() => _loading = true);
    final list = await PhotoStorage.listPhotos();
    if (!mounted) return;
    setState(() {
      _photos = list;
      _loading = false;
    });
  }

  Future<_PhotoMeta> _meta(File p) async {
    final yml = File(PhotoStorage.yamlPathFor(p.path));
    final processed = File(PhotoStorage.processedYamlPathFor(p.path));
    final inTelegram =
        await File(PhotoStorage.telegramMarkerPathFor(p.path)).exists();
    File? src;
    bool isProcessed = false;
    if (await processed.exists()) {
      src = processed;
      isProcessed = true;
    } else if (await yml.exists()) {
      src = yml;
    }
    if (src == null) {
      return _PhotoMeta(state: _PState.pending, inTelegram: inTelegram);
    }
    try {
      final raw = await src.readAsString();
      final y = loadYaml(raw);
      if (y is Map) {
        return _PhotoMeta(
          state: isProcessed ? _PState.uploaded : _PState.recognized,
          inTelegram: inTelegram,
          meterNumber: y['meter_number']?.toString() ?? '',
          tariff: y['tariff']?.toString() ?? '',
          kwh: y['kwh']?.toString() ?? '',
          readingDate: y['reading_date']?.toString() ?? '',
        );
      }
    } catch (_) {}
    return _PhotoMeta(
      state: isProcessed ? _PState.uploaded : _PState.recognized,
      inTelegram: inTelegram,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _photos.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_photos.isEmpty) {
      return const Center(child: Text('Нет фото. Сделайте снимок во вкладке «Камера».'));
    }
    return RefreshIndicator(
      onRefresh: () async {
        await refresh();
        await widget.engine.runOnce();
      },
      child: ListView.builder(
        itemCount: _photos.length + 1,
        itemBuilder: (_, index) {
          if (index == 0) return _StatusBanner(engine: widget.engine);
          final i = index - 1;
          final p = _photos[i];
          return FutureBuilder<_PhotoMeta>(
            future: _meta(p),
            builder: (context, snap) {
              final m = snap.data;
              return ListTile(
                leading: SizedBox(
                  width: 56,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(p, fit: BoxFit.cover),
                  ),
                ),
                title: Text(p.path.split('/').last),
                subtitle: Text(_subtitle(m)),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _badge(m?.state ?? _PState.pending),
                    if (m?.inTelegram ?? false) ...[
                      const SizedBox(height: 4),
                      _chip('✓ TG', Colors.lightBlue),
                    ],
                  ],
                ),
                onTap: () => _showDetails(p, m),
              );
            },
          );
        },
      ),
    );
  }

  String _subtitle(_PhotoMeta? m) {
    if (m == null) return '...';
    switch (m.state) {
      case _PState.pending:
        return 'ожидает распознавания';
      case _PState.recognized:
        return '${m.meterNumber}  •  ${m.kwh} кВт·ч  •  ${m.readingDate}';
      case _PState.uploaded:
        return 'отправлено • ${m.kwh} кВт·ч • ${m.readingDate}';
    }
  }

  Widget _badge(_PState s) {
    Color c;
    String t;
    switch (s) {
      case _PState.pending:
        c = Colors.orange;
        t = 'ожидает';
      case _PState.recognized:
        c = Colors.blue;
        t = 'OCR';
      case _PState.uploaded:
        c = Colors.green;
        t = '✓ Sheet';
    }
    return _chip(t, c);
  }

  Widget _chip(String t, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c),
      ),
      child: Text(t, style: TextStyle(color: c, fontSize: 12)),
    );
  }

  void _showDetails(File p, _PhotoMeta? m) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                onTap: () => _openFullscreen(p),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Hero(
                    tag: p.path,
                    child: Image.file(p, fit: BoxFit.contain),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(p.path, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              if (m != null) ...[
                Text('Счётчик: ${m.meterNumber}'),
                Text('Тариф: ${m.tariff}'),
                Text('кВт·ч: ${m.kwh}'),
                Text('Дата показания: ${m.readingDate}'),
                Text(m.inTelegram
                    ? 'В Telegram: отправлено'
                    : 'В Telegram: ещё не отправлено'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openFullscreen(File p) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, __, ___) => _FullscreenImage(file: p),
      ),
    );
  }
}

/// Почему фото до сих пор «ожидает»: статус движка и последняя ошибка
/// прямо над списком, а не спрятанные в «Настройках».
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.engine});

  final SyncEngine engine;

  @override
  Widget build(BuildContext context) {
    final err = engine.lastError;
    final bad = err != null;
    final color = bad ? Colors.red : Colors.blueGrey;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                bad ? Icons.error_outline : Icons.info_outline,
                size: 18,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  engine.status,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (engine.running)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.refresh, size: 20),
                  tooltip: 'Распознать сейчас',
                  onPressed: engine.runOnce,
                ),
            ],
          ),
          if (bad)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText(
                err,
                style: const TextStyle(fontSize: 12, color: Colors.red),
              ),
            ),
          if (engine.settings.telegramEnabled)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.send,
                    size: 14,
                    color: engine.tgError != null ? Colors.red : color,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Telegram: ${engine.tgStatus}',
                      style: TextStyle(
                        fontSize: 12,
                        color: engine.tgError != null ? Colors.red : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FullscreenImage extends StatelessWidget {
  const _FullscreenImage({required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 6.0,
                child: Center(
                  child: Hero(
                    tag: file.path,
                    child: Image.file(file, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 8,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _PState { pending, recognized, uploaded }

class _PhotoMeta {
  _PhotoMeta({
    required this.state,
    this.inTelegram = false,
    this.meterNumber = '',
    this.tariff = '',
    this.kwh = '',
    this.readingDate = '',
  });

  final _PState state;
  final bool inTelegram;
  final String meterNumber;
  final String tariff;
  final String kwh;
  final String readingDate;
}
