import 'package:flutter/material.dart';

import 'reader_settings.dart';

/// Formats a fractional speed without a trailing ".0" (e.g. 5, 5.5).
String formatSpeed(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

/// Floating, semi-transparent control panel that overlays the WebView.
///
/// Exposes play/pause, stop, previous/next chapter, a continuous-reading
/// toggle, an on-device translate action, a fractional speed slider (1-25 in
/// 0.5 steps), and a compact toggle. All state is owned by the parent
/// ([ReaderPage]); this widget is purely presentational.
class ReaderControls extends StatelessWidget {
  const ReaderControls({
    super.key,
    required this.isPlaying,
    required this.speed,
    required this.smoothCeiling,
    required this.compact,
    required this.continuous,
    required this.hasNext,
    required this.hasPrev,
    required this.canTranslate,
    required this.translating,
    required this.onPlayPause,
    required this.onStop,
    required this.onSpeedChanged,
    required this.onToggleCompact,
    required this.onToggleContinuous,
    required this.onNext,
    required this.onPrev,
    required this.onTranslate,
  });

  final bool isPlaying;
  final double speed;

  /// Highest speed that scrolls smoothly on this device's display. The slider
  /// fills its track up to here; speeds beyond it still work but scroll in
  /// bigger, choppier steps. Equals [ReaderSettings.maxSpeed] (no marker) until
  /// the device is calibrated.
  final double smoothCeiling;

  final bool compact;
  final bool continuous;
  final bool hasNext;
  final bool hasPrev;
  final bool canTranslate;
  final bool translating;
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final ValueChanged<double> onSpeedChanged;
  final VoidCallback onToggleCompact;
  final VoidCallback onToggleContinuous;
  final VoidCallback onTranslate;

  /// Null when no next/prev chapter was detected (button disabled).
  final VoidCallback? onNext;
  final VoidCallback? onPrev;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = colors.surface.withValues(alpha: 0.92);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            elevation: 6,
            color: background,
            borderRadius: BorderRadius.circular(28),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: compact ? 4 : 8,
              ),
              child: compact
                  ? _buildCompact(context, colors)
                  : _buildExpanded(context, colors),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context, ColorScheme colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: isPlaying ? 'Pause auto-read' : 'Start auto-read',
          icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
          onPressed: onPlayPause,
        ),
        IconButton(
          tooltip: 'Stop auto-read',
          icon: const Icon(Icons.stop),
          onPressed: onStop,
        ),
        IconButton(
          tooltip: 'Next chapter',
          icon: const Icon(Icons.skip_next),
          onPressed: onNext,
        ),
        if (canTranslate)
          IconButton(
            tooltip: 'Translate this view',
            icon: const Icon(Icons.translate),
            onPressed: translating ? null : onTranslate,
          ),
        Text(formatSpeed(speed),
            style: Theme.of(context).textTheme.labelLarge),
        IconButton(
          tooltip: 'Expand controls',
          icon: const Icon(Icons.unfold_more),
          onPressed: onToggleCompact,
        ),
      ],
    );
  }

  Widget _buildExpanded(BuildContext context, ColorScheme colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: isPlaying ? 'Pause auto-read' : 'Start auto-read',
              icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: onPlayPause,
            ),
            IconButton(
              tooltip: 'Stop auto-read',
              icon: const Icon(Icons.stop),
              onPressed: onStop,
            ),
            IconButton(
              tooltip: 'Previous chapter',
              icon: const Icon(Icons.skip_previous),
              onPressed: onPrev,
            ),
            IconButton(
              tooltip: 'Next chapter',
              icon: const Icon(Icons.skip_next),
              onPressed: onNext,
            ),
            const Spacer(),
            IconButton(
              tooltip: continuous
                  ? 'Continuous reading: On'
                  : 'Continuous reading: Off',
              isSelected: continuous,
              icon: Icon(
                Icons.all_inclusive,
                color: continuous ? colors.primary : colors.onSurfaceVariant,
              ),
              onPressed: onToggleContinuous,
            ),
            IconButton(
              tooltip: 'Collapse controls',
              icon: const Icon(Icons.unfold_less),
              onPressed: onToggleCompact,
            ),
          ],
        ),
        if (canTranslate)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: translating ? null : onTranslate,
                icon: translating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.translate),
                label: Text(translating ? 'Translating…' : 'Translate'),
              ),
            ),
          ),
        Row(
          children: [
            Icon(Icons.speed, size: 20, color: colors.onSurfaceVariant),
            const SizedBox(width: 4),
            SizedBox(
              width: 38,
              child: Text(
                formatSpeed(speed),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            Expanded(
              child: Slider(
                min: ReaderSettings.minSpeed,
                max: ReaderSettings.maxSpeed,
                divisions:
                    ((ReaderSettings.maxSpeed - ReaderSettings.minSpeed) /
                            ReaderSettings.speedStep)
                        .round(),
                value: speed.clamp(
                    ReaderSettings.minSpeed, ReaderSettings.maxSpeed),
                // Highlights the smooth zone (thumb → ceiling) once calibrated;
                // null when uncalibrated so the full track looks normal.
                secondaryTrackValue: smoothCeiling < ReaderSettings.maxSpeed
                    ? smoothCeiling
                    : null,
                label: formatSpeed(speed),
                onChanged: (value) {
                  final snapped =
                      (value / ReaderSettings.speedStep).round() *
                          ReaderSettings.speedStep;
                  onSpeedChanged(snapped);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
