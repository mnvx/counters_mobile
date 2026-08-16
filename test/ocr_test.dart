import 'package:counters_mobile/services/ocr_provider.dart';
import 'package:counters_mobile/services/qwen_ocr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QwenOcr.pickBestModel', () {
    test('берёт самую свежую версию, а не самую мощную из старых', () {
      final picked = QwenOcr.pickBestModel([
        'qwen-vl-max',
        'qwen-vl-max-latest',
        'qwen3-vl-plus',
        'qwen3-vl-flash',
      ]);
      expect(picked, 'qwen3-vl-plus');
    });

    test('при равной версии предпочитает max, затем самообновляемый алиас', () {
      expect(
        QwenOcr.pickBestModel(['qwen3-vl-plus', 'qwen3-vl-max']),
        'qwen3-vl-max',
      );
      expect(
        QwenOcr.pickBestModel(['qwen3-vl-max-2025-09-23', 'qwen3-vl-max-latest']),
        'qwen3-vl-max-latest',
      );
    });

    test('новая линейка выигрывает у старой', () {
      expect(
        QwenOcr.pickBestModel(['qwen3-vl-max-latest', 'qwen3.8-vl-max-latest']),
        'qwen3.8-vl-max-latest',
      );
    });

    test('пропускает текстовые, thinking- и узкие OCR-модели', () {
      expect(
        QwenOcr.pickBestModel(['qwen-max', 'qwen-plus', 'text-embedding-v3']),
        isNull,
      );
      expect(
        QwenOcr.pickBestModel(['qwen3-vl-235b-a22b-thinking', 'qwen-vl-ocr']),
        isNull,
      );
    });

    test('пустой список не роняет резолв', () {
      expect(QwenOcr.pickBestModel([]), isNull);
    });
  });

  group('OcrProvider.stripFence', () {
    test('снимает markdown-обёртку', () {
      expect(
        OcrProvider.stripFence('```json\n{"kwh":"123.4"}\n```'),
        '{"kwh":"123.4"}',
      );
    });

    test('вырезает JSON из ответа с пояснениями', () {
      expect(
        OcrProvider.stripFence('Вот показания: {"kwh":"123.4"} — готово.'),
        '{"kwh":"123.4"}',
      );
    });

    test('чистый JSON не трогает', () {
      expect(OcrProvider.stripFence('{"kwh":"1"}'), '{"kwh":"1"}');
    });
  });
}
