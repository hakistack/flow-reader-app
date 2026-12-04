import 'package:flutter/services.dart';

/// One detected text region with its translation, in image-pixel coordinates.
class TranslatedBlock {
  TranslatedBlock(this.box, this.original, this.translated);

  final Rect box;
  final String original;
  final String translated;
}

/// Result of translating a captured page image.
class TranslatorResult {
  TranslatorResult(
    this.blocks,
    this.imageWidth,
    this.imageHeight, {
    this.translationAvailable = true,
  });

  final List<TranslatedBlock> blocks;
  final double imageWidth;
  final double imageHeight;

  /// False when OCR succeeded but on-device translation wasn't available
  /// (e.g. Apple Intelligence off) — blocks then show the recognized text.
  final bool translationAvailable;
}

/// On-device OCR + translation. On iOS this is backed by Apple's native
/// frameworks via a platform channel: the **Vision** framework for OCR and
/// **Apple Intelligence (Foundation Models)** for translation. Everything runs
/// locally; the image is a screenshot of what the user is already viewing.
class TranslatorService {
  static const MethodChannel _channel = MethodChannel('mangaflow/translator');

  /// Runs OCR on [pngBytes] and translates each detected block natively,
  /// returning the blocks with image-pixel boxes and translations.
  Future<TranslatorResult> translateImage({
    required Uint8List pngBytes,
    required String sourceCode,
    required String targetCode,
  }) async {
    final res =
        await _channel.invokeMethod<Map<dynamic, dynamic>>('translateImage', {
      'image': pngBytes,
      'source': sourceCode,
      'target': targetCode,
    });
    if (res == null) {
      return TranslatorResult(const [], 0, 0);
    }

    final width = (res['width'] as num?)?.toDouble() ?? 0;
    final height = (res['height'] as num?)?.toDouble() ?? 0;
    final rawBlocks = (res['blocks'] as List?) ?? const [];
    final blocks = <TranslatedBlock>[];
    for (final raw in rawBlocks) {
      final m = raw as Map;
      blocks.add(TranslatedBlock(
        Rect.fromLTWH(
          (m['l'] as num).toDouble(),
          (m['t'] as num).toDouble(),
          (m['w'] as num).toDouble(),
          (m['h'] as num).toDouble(),
        ),
        m['original'] as String? ?? '',
        m['text'] as String? ?? '',
      ));
    }

    return TranslatorResult(
      blocks,
      width,
      height,
      translationAvailable: res['translationAvailable'] != false,
    );
  }
}
