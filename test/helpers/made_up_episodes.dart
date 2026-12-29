import '../fixture.dart';

/// [perSeason] episodes in each of [seasons] seasons, numbered from 1, made
/// from the first captured Friends episode. Episode 21 of season 2 has the
/// ID 2021.
List<Object?> madeUpEpisodes(int seasons, int perSeason) {
  final model = (fixture('series_episodes')! as List).first as Map;
  return [
    for (var s = 1; s <= seasons; s++)
      for (var n = 1; n <= perSeason; n++)
        {
          ...model,
          'nb': '${s * 1000 + n}',
          'season': '$s',
          'episodeNummer': '$n',
        },
  ];
}
