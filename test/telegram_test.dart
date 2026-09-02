import 'package:counters_mobile/services/photo_storage.dart';
import 'package:counters_mobile/services/telegram_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TelegramSync.parseChatIds', () {
    test('один канал', () {
      expect(TelegramSync.parseChatIds(' -1001234567890 '),
          ['-1001234567890']);
    });

    test('несколько адресатов через запятую и пробелы', () {
      expect(
        TelegramSync.parseChatIds('-100111, @kanal;  -100222'),
        ['-100111', '@kanal', '-100222'],
      );
    });

    test('пустая строка — адресатов нет', () {
      expect(TelegramSync.parseChatIds('  '), isEmpty);
    });
  });

  group('TelegramSync.buildCaption', () {
    test('собирает показания и не ломается на пустых полях', () {
      final c = TelegramSync.buildCaption({
        'photo': '20260902_101112_123.jpg',
        'meter_number': '12345',
        'tariff': '',
        'kwh': '4567.8',
        'reading_date': '2026-09-02',
        'recognized_at': '2026-09-02T10:12:00',
      }, false);
      expect(c, contains('12345'));
      expect(c, contains('4567.8'));
      expect(c, contains('2026-09-02'));
      expect(c, isNot(contains('Тариф')));
      expect(c, isNot(contains('не найден')));
    });

    test('экранирует HTML, иначе Telegram отклонит сообщение', () {
      final c = TelegramSync.buildCaption({'meter_number': 'A<b>&1'}, false);
      expect(c, contains('A&lt;b&gt;&amp;1'));
    });

    test('отмечает потерянный файл фото', () {
      final c = TelegramSync.buildCaption({'kwh': '1'}, true);
      expect(c, contains('не найден'));
    });
  });

  group('PhotoStorage.baseOf', () {
    test('снимает любое из наших расширений', () {
      expect(PhotoStorage.baseOf('/p/20260902_1.jpg'), '/p/20260902_1');
      expect(PhotoStorage.baseOf('/p/20260902_1.yml'), '/p/20260902_1');
      expect(PhotoStorage.baseOf('/p/20260902_1.processed.yml'),
          '/p/20260902_1');
      expect(PhotoStorage.baseOf('/p/20260902_1.tg.done'), '/p/20260902_1');
    });

    test('маркер Telegram один и тот же для фото и для обоих yml', () {
      const marker = '/p/20260902_1.tg.done';
      expect(PhotoStorage.telegramMarkerPathFor('/p/20260902_1.jpg'), marker);
      expect(PhotoStorage.telegramMarkerPathFor('/p/20260902_1.yml'), marker);
      expect(
        PhotoStorage.telegramMarkerPathFor('/p/20260902_1.processed.yml'),
        marker,
      );
    });
  });
}
