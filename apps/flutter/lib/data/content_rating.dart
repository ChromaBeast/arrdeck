import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The household limits on offer, loosest last. Empty means no limit.
const ratingLimits = {
  '': 'Show everything',
  'G': 'Up to G / TV-G',
  'PG': 'Up to PG / TV-PG',
  'PG-13': 'Up to PG-13 / TV-14',
  'R': 'Up to R / TV-MA',
};

const _levels = {
  'G': 0,
  'TV-Y': 0,
  'TV-Y7': 0,
  'TV-G': 0,
  'PG': 1,
  'TV-PG': 1,
  'PG-13': 2,
  'TV-14': 2,
  'R': 3,
  'TV-MA': 3,
  'NC-17': 4,
};

/// Whether a title rated [certification] may be shown under [limit]. Titles with
/// no rating, or one from another country's scheme, are shown.
bool withinRating(String? certification, String limit) {
  final max = _levels[limit];
  final level = _levels[certification?.toUpperCase()];
  return max == null || level == null || level <= max;
}

class MaxRating extends Notifier<String> {
  static const _key = 'content.maxRating';
  static String _saved = '';

  /// Reads the saved limit before the app draws, so nothing above it flashes up.
  static Future<void> preload() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (ratingLimits.containsKey(saved)) _saved = saved!;
    } catch (_) {
      // No limit while preferences are unavailable.
    }
  }

  @override
  String build() => _saved;

  Future<void> set(String limit) async {
    _saved = limit;
    state = limit;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, limit);
    } catch (_) {
      // The choice still holds until the app closes.
    }
  }
}

final maxRatingProvider = NotifierProvider<MaxRating, String>(MaxRating.new);
