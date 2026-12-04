import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _daysKey = 'review.daysUsed';
const _lastDayKey = 'review.lastDay';
const _askedKey = 'review.asked';

/// Days with a working setup before the store's rating prompt may appear.
const _daysBeforeAsking = 4;

/// Counts the days ArrDeck opened with real services and, once the user has
/// come back on a few different days, asks the store to show its rating
/// prompt one time. The store decides whether it actually appears.
Future<void> recordUseAndMaybeAskForReview({DateTime? now}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) ?? false) return;
    final today = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
    if (prefs.getString(_lastDayKey) == today) return;
    final days = (prefs.getInt(_daysKey) ?? 0) + 1;
    await prefs.setString(_lastDayKey, today);
    await prefs.setInt(_daysKey, days);
    if (days < _daysBeforeAsking) return;
    final review = InAppReview.instance;
    if (!await review.isAvailable()) return;
    await prefs.setBool(_askedKey, true);
    await review.requestReview();
  } catch (_) {
    // A rating prompt is never worth an error.
  }
}
