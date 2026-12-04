import 'package:shared_preferences/shared_preferences.dart';

/// Snapshot of reading stats for display.
class ReadingStats {
  const ReadingStats({
    required this.chapters,
    required this.seconds,
    required this.streak,
  });

  final int chapters;
  final int seconds;
  final int streak;
}

/// Tracks lightweight, private reading stats locally: chapters read, total
/// time spent reading, and a daily streak. Everything stays on-device.
class StatsService {
  StatsService(this._prefs);

  static const String _kChapters = 'stats_chapters';
  static const String _kSeconds = 'stats_seconds';
  static const String _kStreak = 'stats_streak';
  static const String _kLastDate = 'stats_last_date';

  final SharedPreferences _prefs;

  static Future<StatsService> load() async {
    final prefs = await SharedPreferences.getInstance();
    return StatsService(prefs);
  }

  ReadingStats snapshot() => ReadingStats(
        chapters: _prefs.getInt(_kChapters) ?? 0,
        seconds: _prefs.getInt(_kSeconds) ?? 0,
        streak: _prefs.getInt(_kStreak) ?? 0,
      );

  Future<void> recordChapter() =>
      _prefs.setInt(_kChapters, (_prefs.getInt(_kChapters) ?? 0) + 1);

  Future<void> addSeconds(int seconds) {
    if (seconds <= 0) return Future.value();
    return _prefs.setInt(_kSeconds, (_prefs.getInt(_kSeconds) ?? 0) + seconds);
  }

  /// Updates the daily streak for activity on [now]'s date.
  Future<void> touchStreak(DateTime now) async {
    final today = _dateKey(now);
    final last = _prefs.getString(_kLastDate);
    if (last == today) return;
    final yesterday = _dateKey(now.subtract(const Duration(days: 1)));
    final current = _prefs.getInt(_kStreak) ?? 0;
    final next = last == yesterday ? current + 1 : 1;
    await _prefs.setInt(_kStreak, next);
    await _prefs.setString(_kLastDate, today);
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
