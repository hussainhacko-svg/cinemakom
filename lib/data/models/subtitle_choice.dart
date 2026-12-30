import 'dart:ui' show TextDirection;

/// What was picked in the player's subtitle menu for a movie or a series
/// (PLAYER.md §7.2, *Remembered*): it wins over Settings whenever that title
/// is played again. Sync is kept apart, by video and track.
class SubtitleChoice {
  const SubtitleChoice({this.track, this.directions = const {}});

  /// The kind of track (`SubtitleOption.key`): `off`, `ar`, `ar/styled`…
  /// `null` when only a direction was picked.
  final String? track;

  /// Language code → the direction picked for it. Auto isn't in it.
  final Map<String, TextDirection> directions;
}
