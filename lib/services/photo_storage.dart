import 'dart:io';
import 'package:path_provider/path_provider.dart';

class PhotoStorage {
  static Directory? _dir;

  static Future<Directory> dir() async {
    if (_dir != null) return _dir!;
    Directory? base = await getExternalStorageDirectory();
    base ??= await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/photos');
    if (!await d.exists()) {
      await d.create(recursive: true);
    }
    _dir = d;
    return d;
  }

  static String stampedName() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}_'
        '${now.millisecond.toString().padLeft(3, '0')}';
  }

  static Future<List<File>> listPhotos() async {
    final d = await dir();
    final files = <File>[];
    await for (final e in d.list()) {
      if (e is File) {
        final lower = e.path.toLowerCase();
        if (lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png')) {
          files.add(e);
        }
      }
    }
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static String yamlPathFor(String photoPath) {
    final base = _baseNoExt(photoPath);
    return '$base.yml';
  }

  static String processedYamlPathFor(String photoPath) {
    final base = _baseNoExt(photoPath);
    return '$base.processed.yml';
  }

  /// Отметка «показания из этого yml уже ушли в Telegram».
  /// Отдельный файл, а не переименование yml, — чтобы отправка в канал не
  /// зависела от выгрузки в Google Sheets и наоборот.
  static String telegramMarkerPathFor(String anyPath) =>
      '${baseOf(anyPath)}.tg.done';

  /// Общая база (путь без расширений) для любого нашего файла: фото, `.yml`
  /// или `.processed.yml`. По ней находятся все остальные файлы снимка.
  static String baseOf(String path) {
    for (final suffix in ['.processed.yml', '.yml', '.tg.done']) {
      if (path.endsWith(suffix)) {
        return path.substring(0, path.length - suffix.length);
      }
    }
    return _baseNoExt(path);
  }

  /// Файл снимка по базе — расширение заранее не известно.
  static Future<File?> photoForBase(String base) async {
    for (final ext in ['.jpg', '.jpeg', '.png', '.JPG', '.JPEG', '.PNG']) {
      final f = File('$base$ext');
      if (await f.exists()) return f;
    }
    return null;
  }

  static String _baseNoExt(String photoPath) {
    final i = photoPath.lastIndexOf('.');
    return i < 0 ? photoPath : photoPath.substring(0, i);
  }
}
