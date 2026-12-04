import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the global preferences shared across all sites: the auto-scroll
/// speed, the compact-controls toggle, and the theme mode. Per-site URLs are
/// owned by the sites list, not here.
class ReaderSettings {
  ReaderSettings(this._prefs);

  static const double minSpeed = 1;
  static const double maxSpeed = 25;
  static const double defaultSpeed = 10;

  /// Auto-scroll speed snaps to this increment (e.g. 5.5).
  static const double speedStep = 0.5;

  // Key suffixed so it never collides with the old int-typed value.
  static const String _kSpeed = 'reader_speed_d';
  static const String _kCompact = 'compact_controls';
  static const String _kThemeMode = 'theme_mode';
  static const String _kContinuous = 'continuous_reading';
  static const String _kDim = 'eye_dim';
  static const String _kWarmth = 'eye_warmth';
  static const String _kTransSource = 'translate_source';
  static const String _kTransTarget = 'translate_target';
  static const String _kEdgeTaps = 'edge_tap_navigation';
  static const String _kRefreshHz = 'display_refresh_hz';
  static const String _kCalibrated = 'speed_calibrated';

  // --- Speed calibration ----------------------------------------------------
  //
  // The scroll engine is already frame-rate independent: it advances by real
  // elapsed time (`effSpeed/30 * dt`), so a given speed produces the same
  // pixels-per-second on every device. What *does* vary with the refresh rate
  // is smoothness — a fixed velocity is split into `hz` steps per second, so a
  // 60Hz screen takes bigger (choppier) jumps than a 120Hz one at the same
  // speed. Calibration measures the real refresh rate once and derives a
  // comfortable "smooth ceiling" and recommended starting speed from it; the
  // user can still slide the full range manually.

  /// Roughly how many pixels a single frame may advance before motion starts
  /// to read as choppy. The smooth ceiling is the speed that keeps each frame
  /// at or below this jump on the measured display.
  static const double _smoothPxPerFrame = 8;

  /// Pixels-per-second produced by one unit of user speed. Mirrors the JS
  /// engine: `carry += (effSpeed / 30) * dt` → 1 unit == 1000/30 px per second.
  static const double _pxPerSecondPerUnit = 1000 / 30;

  /// Eye-comfort overlay ranges.
  static const double maxDim = 0.85;
  static const double maxWarmth = 0.6;

  final SharedPreferences _prefs;

  /// Flow Reader is dark-first: the default theme mode is dark.
  ThemeMode get themeMode {
    switch (_prefs.getString(_kThemeMode)) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_kThemeMode, mode.name);

  /// Loads the shared preferences instance and wraps it.
  static Future<ReaderSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return ReaderSettings(prefs);
  }

  double get speed {
    final value = _prefs.getDouble(_kSpeed) ?? defaultSpeed;
    return value.clamp(minSpeed, maxSpeed);
  }

  Future<void> setSpeed(double value) =>
      _prefs.setDouble(_kSpeed, value.clamp(minSpeed, maxSpeed));

  /// Snaps [value] to [speedStep] and clamps it to the valid range.
  static double snapSpeed(double value) =>
      ((value / speedStep).round() * speedStep)
          .clamp(minSpeed, maxSpeed)
          .toDouble();

  /// The display refresh rate measured during calibration, or `null` if the
  /// device hasn't been calibrated yet.
  double? get refreshHz {
    final value = _prefs.getDouble(_kRefreshHz);
    return (value != null && value > 0) ? value : null;
  }

  Future<void> setRefreshHz(double hz) => _prefs.setDouble(_kRefreshHz, hz);

  /// Whether the one-time speed calibration prompt has already run. Stays true
  /// once the user has answered (or skipped) it, so we never nag again.
  bool get calibrated => _prefs.getBool(_kCalibrated) ?? false;

  Future<void> setCalibrated(bool value) =>
      _prefs.setBool(_kCalibrated, value);

  /// Highest speed that still scrolls smoothly on a [hz] display — i.e. the
  /// speed at which a single frame's jump reaches [_smoothPxPerFrame].
  static double smoothCeilingFor(double hz) {
    if (hz <= 0) return maxSpeed;
    final ceiling = _smoothPxPerFrame * hz / _pxPerSecondPerUnit;
    return snapSpeed(ceiling);
  }

  /// A comfortable starting speed for a [hz] display: a fraction of the smooth
  /// ceiling, so higher-refresh screens default a little faster.
  static double recommendedSpeedFor(double hz) =>
      snapSpeed(smoothCeilingFor(hz) * 0.6);

  /// The smooth ceiling for the calibrated display, or [maxSpeed] when the
  /// device hasn't been calibrated (so nothing is visually constrained).
  double get smoothCeiling {
    final hz = refreshHz;
    return hz == null ? maxSpeed : smoothCeilingFor(hz);
  }

  bool get compactControls => _prefs.getBool(_kCompact) ?? false;

  Future<void> setCompactControls(bool value) =>
      _prefs.setBool(_kCompact, value);

  /// When true, auto-read follows the detected next-chapter link at the
  /// bottom and keeps scrolling. Defaults to on (continuous reading).
  bool get continuousReading => _prefs.getBool(_kContinuous) ?? true;

  Future<void> setContinuousReading(bool value) =>
      _prefs.setBool(_kContinuous, value);

  /// Eye-comfort dimming (0 = off .. [maxDim]).
  double get dimLevel =>
      (_prefs.getDouble(_kDim) ?? 0).clamp(0, maxDim).toDouble();

  Future<void> setDimLevel(double value) =>
      _prefs.setDouble(_kDim, value.clamp(0, maxDim));

  /// Eye-comfort warm/sepia tint (0 = off .. [maxWarmth]).
  double get warmth =>
      (_prefs.getDouble(_kWarmth) ?? 0).clamp(0, maxWarmth).toDouble();

  Future<void> setWarmth(double value) =>
      _prefs.setDouble(_kWarmth, value.clamp(0, maxWarmth));

  /// Source language code to translate FROM (default Korean).
  String get translateSource => _prefs.getString(_kTransSource) ?? 'ko';

  Future<void> setTranslateSource(String code) =>
      _prefs.setString(_kTransSource, code);

  /// Target language code to translate TO (default English).
  String get translateTarget => _prefs.getString(_kTransTarget) ?? 'en';

  Future<void> setTranslateTarget(String code) =>
      _prefs.setString(_kTransTarget, code);

  /// When true, tapping the left/right screen edges goes to the previous/next
  /// chapter. Defaults to on.
  bool get edgeTapNavigation => _prefs.getBool(_kEdgeTaps) ?? true;

  Future<void> setEdgeTapNavigation(bool value) =>
      _prefs.setBool(_kEdgeTaps, value);
}
