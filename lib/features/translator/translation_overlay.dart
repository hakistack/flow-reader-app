import 'package:flutter/material.dart';

import 'translator_service.dart';

/// Draws translated text over each detected bubble, aligned to the captured
/// view. The live page shows underneath — the original image is never
/// modified; we only paint a legible backing + translation over each text box.
class TranslationOverlay extends StatelessWidget {
  const TranslationOverlay({
    super.key,
    required this.result,
    required this.onClose,
    required this.sourceLabel,
    required this.targetLabel,
  });

  final TranslatorResult result;
  final VoidCallback onClose;
  final String sourceLabel;
  final String targetLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Screenshot pixels -> logical layout pixels (handles devicePixelRatio
        // because both width and height scale by the same factor).
        final scale = result.imageWidth == 0
            ? 1.0
            : constraints.maxWidth / result.imageWidth;

        return Stack(
          children: [
            // Translated bubbles — non-interactive so scroll/taps reach the
            // page; the reader clears this overlay when the user scrolls.
            IgnorePointer(
              child: Stack(
                children: [
                  for (final block in result.blocks)
                    Positioned(
                      left: block.box.left * scale,
                      top: block.box.top * scale,
                      width: block.box.width * scale,
                      height: block.box.height * scale,
                      child: _Bubble(
                        text: block.translated,
                        colors: colors,
                      ),
                    ),
                ],
              ),
            ),
            // Floating status chip + close button.
            Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Material(
                    color: colors.surface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.translate,
                              size: 16, color: colors.primary),
                          const SizedBox(width: 6),
                          Text('$sourceLabel → $targetLabel',
                              style: Theme.of(context).textTheme.labelMedium),
                          IconButton(
                            tooltip: 'Close translation',
                            icon: const Icon(Icons.close),
                            onPressed: onClose,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (result.blocks.isEmpty)
              Positioned(
                bottom: 120,
                left: 0,
                right: 0,
                child: Center(
                  child: Material(
                    color: colors.surface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(16),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Text('No text detected in this view'),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.colors});

  final String text;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.93),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.primary.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
