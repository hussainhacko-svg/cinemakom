// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $WatchHistoryTable extends WatchHistory
    with TableInfo<$WatchHistoryTable, WatchHistoryData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WatchHistoryTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _videoIdMeta = const VerificationMeta(
    'videoId',
  );
  @override
  late final GeneratedColumn<String> videoId = GeneratedColumn<String>(
    'video_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seriesIdMeta = const VerificationMeta(
    'seriesId',
  );
  @override
  late final GeneratedColumn<String> seriesId = GeneratedColumn<String>(
    'series_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _seasonMeta = const VerificationMeta('season');
  @override
  late final GeneratedColumn<int> season = GeneratedColumn<int>(
    'season',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _episodeMeta = const VerificationMeta(
    'episode',
  );
  @override
  late final GeneratedColumn<int> episode = GeneratedColumn<int>(
    'episode',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _finishedMeta = const VerificationMeta(
    'finished',
  );
  @override
  late final GeneratedColumn<bool> finished = GeneratedColumn<bool>(
    'finished',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("finished" IN (0, 1))',
    ),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleEnMeta = const VerificationMeta(
    'titleEn',
  );
  @override
  late final GeneratedColumn<String> titleEn = GeneratedColumn<String>(
    'title_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleArMeta = const VerificationMeta(
    'titleAr',
  );
  @override
  late final GeneratedColumn<String> titleAr = GeneratedColumn<String>(
    'title_ar',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _posterUrlMeta = const VerificationMeta(
    'posterUrl',
  );
  @override
  late final GeneratedColumn<String> posterUrl = GeneratedColumn<String>(
    'poster_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    videoId,
    seriesId,
    season,
    episode,
    positionMs,
    durationMs,
    finished,
    updatedAt,
    titleEn,
    titleAr,
    posterUrl,
    kind,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'watch_history';
  @override
  VerificationContext validateIntegrity(
    Insertable<WatchHistoryData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('video_id')) {
      context.handle(
        _videoIdMeta,
        videoId.isAcceptableOrUnknown(data['video_id']!, _videoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_videoIdMeta);
    }
    if (data.containsKey('series_id')) {
      context.handle(
        _seriesIdMeta,
        seriesId.isAcceptableOrUnknown(data['series_id']!, _seriesIdMeta),
      );
    }
    if (data.containsKey('season')) {
      context.handle(
        _seasonMeta,
        season.isAcceptableOrUnknown(data['season']!, _seasonMeta),
      );
    }
    if (data.containsKey('episode')) {
      context.handle(
        _episodeMeta,
        episode.isAcceptableOrUnknown(data['episode']!, _episodeMeta),
      );
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMsMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    } else if (isInserting) {
      context.missing(_durationMsMeta);
    }
    if (data.containsKey('finished')) {
      context.handle(
        _finishedMeta,
        finished.isAcceptableOrUnknown(data['finished']!, _finishedMeta),
      );
    } else if (isInserting) {
      context.missing(_finishedMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('title_en')) {
      context.handle(
        _titleEnMeta,
        titleEn.isAcceptableOrUnknown(data['title_en']!, _titleEnMeta),
      );
    }
    if (data.containsKey('title_ar')) {
      context.handle(
        _titleArMeta,
        titleAr.isAcceptableOrUnknown(data['title_ar']!, _titleArMeta),
      );
    }
    if (data.containsKey('poster_url')) {
      context.handle(
        _posterUrlMeta,
        posterUrl.isAcceptableOrUnknown(data['poster_url']!, _posterUrlMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {videoId};
  @override
  WatchHistoryData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WatchHistoryData(
      videoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}video_id'],
      )!,
      seriesId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}series_id'],
      ),
      season: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}season'],
      ),
      episode: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}episode'],
      ),
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      finished: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}finished'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      titleEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_en'],
      ),
      titleAr: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_ar'],
      ),
      posterUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}poster_url'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      ),
    );
  }

  @override
  $WatchHistoryTable createAlias(String alias) {
    return $WatchHistoryTable(attachedDatabase, alias);
  }
}

class WatchHistoryData extends DataClass
    implements Insertable<WatchHistoryData> {
  /// The movie or episode.
  final String videoId;

  /// The series (its first episode's ID); null for movies.
  final String? seriesId;
  final int? season;
  final int? episode;
  final int positionMs;
  final int durationMs;
  final bool finished;
  final DateTime updatedAt;
  final String? titleEn;
  final String? titleAr;
  final String? posterUrl;

  /// `VideoKind.name`.
  final String? kind;
  const WatchHistoryData({
    required this.videoId,
    this.seriesId,
    this.season,
    this.episode,
    required this.positionMs,
    required this.durationMs,
    required this.finished,
    required this.updatedAt,
    this.titleEn,
    this.titleAr,
    this.posterUrl,
    this.kind,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['video_id'] = Variable<String>(videoId);
    if (!nullToAbsent || seriesId != null) {
      map['series_id'] = Variable<String>(seriesId);
    }
    if (!nullToAbsent || season != null) {
      map['season'] = Variable<int>(season);
    }
    if (!nullToAbsent || episode != null) {
      map['episode'] = Variable<int>(episode);
    }
    map['position_ms'] = Variable<int>(positionMs);
    map['duration_ms'] = Variable<int>(durationMs);
    map['finished'] = Variable<bool>(finished);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || titleEn != null) {
      map['title_en'] = Variable<String>(titleEn);
    }
    if (!nullToAbsent || titleAr != null) {
      map['title_ar'] = Variable<String>(titleAr);
    }
    if (!nullToAbsent || posterUrl != null) {
      map['poster_url'] = Variable<String>(posterUrl);
    }
    if (!nullToAbsent || kind != null) {
      map['kind'] = Variable<String>(kind);
    }
    return map;
  }

  WatchHistoryCompanion toCompanion(bool nullToAbsent) {
    return WatchHistoryCompanion(
      videoId: Value(videoId),
      seriesId: seriesId == null && nullToAbsent
          ? const Value.absent()
          : Value(seriesId),
      season: season == null && nullToAbsent
          ? const Value.absent()
          : Value(season),
      episode: episode == null && nullToAbsent
          ? const Value.absent()
          : Value(episode),
      positionMs: Value(positionMs),
      durationMs: Value(durationMs),
      finished: Value(finished),
      updatedAt: Value(updatedAt),
      titleEn: titleEn == null && nullToAbsent
          ? const Value.absent()
          : Value(titleEn),
      titleAr: titleAr == null && nullToAbsent
          ? const Value.absent()
          : Value(titleAr),
      posterUrl: posterUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(posterUrl),
      kind: kind == null && nullToAbsent ? const Value.absent() : Value(kind),
    );
  }

  factory WatchHistoryData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WatchHistoryData(
      videoId: serializer.fromJson<String>(json['videoId']),
      seriesId: serializer.fromJson<String?>(json['seriesId']),
      season: serializer.fromJson<int?>(json['season']),
      episode: serializer.fromJson<int?>(json['episode']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      finished: serializer.fromJson<bool>(json['finished']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      titleEn: serializer.fromJson<String?>(json['titleEn']),
      titleAr: serializer.fromJson<String?>(json['titleAr']),
      posterUrl: serializer.fromJson<String?>(json['posterUrl']),
      kind: serializer.fromJson<String?>(json['kind']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'videoId': serializer.toJson<String>(videoId),
      'seriesId': serializer.toJson<String?>(seriesId),
      'season': serializer.toJson<int?>(season),
      'episode': serializer.toJson<int?>(episode),
      'positionMs': serializer.toJson<int>(positionMs),
      'durationMs': serializer.toJson<int>(durationMs),
      'finished': serializer.toJson<bool>(finished),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'titleEn': serializer.toJson<String?>(titleEn),
      'titleAr': serializer.toJson<String?>(titleAr),
      'posterUrl': serializer.toJson<String?>(posterUrl),
      'kind': serializer.toJson<String?>(kind),
    };
  }

  WatchHistoryData copyWith({
    String? videoId,
    Value<String?> seriesId = const Value.absent(),
    Value<int?> season = const Value.absent(),
    Value<int?> episode = const Value.absent(),
    int? positionMs,
    int? durationMs,
    bool? finished,
    DateTime? updatedAt,
    Value<String?> titleEn = const Value.absent(),
    Value<String?> titleAr = const Value.absent(),
    Value<String?> posterUrl = const Value.absent(),
    Value<String?> kind = const Value.absent(),
  }) => WatchHistoryData(
    videoId: videoId ?? this.videoId,
    seriesId: seriesId.present ? seriesId.value : this.seriesId,
    season: season.present ? season.value : this.season,
    episode: episode.present ? episode.value : this.episode,
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
    finished: finished ?? this.finished,
    updatedAt: updatedAt ?? this.updatedAt,
    titleEn: titleEn.present ? titleEn.value : this.titleEn,
    titleAr: titleAr.present ? titleAr.value : this.titleAr,
    posterUrl: posterUrl.present ? posterUrl.value : this.posterUrl,
    kind: kind.present ? kind.value : this.kind,
  );
  WatchHistoryData copyWithCompanion(WatchHistoryCompanion data) {
    return WatchHistoryData(
      videoId: data.videoId.present ? data.videoId.value : this.videoId,
      seriesId: data.seriesId.present ? data.seriesId.value : this.seriesId,
      season: data.season.present ? data.season.value : this.season,
      episode: data.episode.present ? data.episode.value : this.episode,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      finished: data.finished.present ? data.finished.value : this.finished,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      titleEn: data.titleEn.present ? data.titleEn.value : this.titleEn,
      titleAr: data.titleAr.present ? data.titleAr.value : this.titleAr,
      posterUrl: data.posterUrl.present ? data.posterUrl.value : this.posterUrl,
      kind: data.kind.present ? data.kind.value : this.kind,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WatchHistoryData(')
          ..write('videoId: $videoId, ')
          ..write('seriesId: $seriesId, ')
          ..write('season: $season, ')
          ..write('episode: $episode, ')
          ..write('positionMs: $positionMs, ')
          ..write('durationMs: $durationMs, ')
          ..write('finished: $finished, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('titleEn: $titleEn, ')
          ..write('titleAr: $titleAr, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('kind: $kind')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    videoId,
    seriesId,
    season,
    episode,
    positionMs,
    durationMs,
    finished,
    updatedAt,
    titleEn,
    titleAr,
    posterUrl,
    kind,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WatchHistoryData &&
          other.videoId == this.videoId &&
          other.seriesId == this.seriesId &&
          other.season == this.season &&
          other.episode == this.episode &&
          other.positionMs == this.positionMs &&
          other.durationMs == this.durationMs &&
          other.finished == this.finished &&
          other.updatedAt == this.updatedAt &&
          other.titleEn == this.titleEn &&
          other.titleAr == this.titleAr &&
          other.posterUrl == this.posterUrl &&
          other.kind == this.kind);
}

class WatchHistoryCompanion extends UpdateCompanion<WatchHistoryData> {
  final Value<String> videoId;
  final Value<String?> seriesId;
  final Value<int?> season;
  final Value<int?> episode;
  final Value<int> positionMs;
  final Value<int> durationMs;
  final Value<bool> finished;
  final Value<DateTime> updatedAt;
  final Value<String?> titleEn;
  final Value<String?> titleAr;
  final Value<String?> posterUrl;
  final Value<String?> kind;
  final Value<int> rowid;
  const WatchHistoryCompanion({
    this.videoId = const Value.absent(),
    this.seriesId = const Value.absent(),
    this.season = const Value.absent(),
    this.episode = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.finished = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.titleEn = const Value.absent(),
    this.titleAr = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WatchHistoryCompanion.insert({
    required String videoId,
    this.seriesId = const Value.absent(),
    this.season = const Value.absent(),
    this.episode = const Value.absent(),
    required int positionMs,
    required int durationMs,
    required bool finished,
    required DateTime updatedAt,
    this.titleEn = const Value.absent(),
    this.titleAr = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : videoId = Value(videoId),
       positionMs = Value(positionMs),
       durationMs = Value(durationMs),
       finished = Value(finished),
       updatedAt = Value(updatedAt);
  static Insertable<WatchHistoryData> custom({
    Expression<String>? videoId,
    Expression<String>? seriesId,
    Expression<int>? season,
    Expression<int>? episode,
    Expression<int>? positionMs,
    Expression<int>? durationMs,
    Expression<bool>? finished,
    Expression<DateTime>? updatedAt,
    Expression<String>? titleEn,
    Expression<String>? titleAr,
    Expression<String>? posterUrl,
    Expression<String>? kind,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (videoId != null) 'video_id': videoId,
      if (seriesId != null) 'series_id': seriesId,
      if (season != null) 'season': season,
      if (episode != null) 'episode': episode,
      if (positionMs != null) 'position_ms': positionMs,
      if (durationMs != null) 'duration_ms': durationMs,
      if (finished != null) 'finished': finished,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (titleEn != null) 'title_en': titleEn,
      if (titleAr != null) 'title_ar': titleAr,
      if (posterUrl != null) 'poster_url': posterUrl,
      if (kind != null) 'kind': kind,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WatchHistoryCompanion copyWith({
    Value<String>? videoId,
    Value<String?>? seriesId,
    Value<int?>? season,
    Value<int?>? episode,
    Value<int>? positionMs,
    Value<int>? durationMs,
    Value<bool>? finished,
    Value<DateTime>? updatedAt,
    Value<String?>? titleEn,
    Value<String?>? titleAr,
    Value<String?>? posterUrl,
    Value<String?>? kind,
    Value<int>? rowid,
  }) {
    return WatchHistoryCompanion(
      videoId: videoId ?? this.videoId,
      seriesId: seriesId ?? this.seriesId,
      season: season ?? this.season,
      episode: episode ?? this.episode,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      finished: finished ?? this.finished,
      updatedAt: updatedAt ?? this.updatedAt,
      titleEn: titleEn ?? this.titleEn,
      titleAr: titleAr ?? this.titleAr,
      posterUrl: posterUrl ?? this.posterUrl,
      kind: kind ?? this.kind,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (videoId.present) {
      map['video_id'] = Variable<String>(videoId.value);
    }
    if (seriesId.present) {
      map['series_id'] = Variable<String>(seriesId.value);
    }
    if (season.present) {
      map['season'] = Variable<int>(season.value);
    }
    if (episode.present) {
      map['episode'] = Variable<int>(episode.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (finished.present) {
      map['finished'] = Variable<bool>(finished.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (titleEn.present) {
      map['title_en'] = Variable<String>(titleEn.value);
    }
    if (titleAr.present) {
      map['title_ar'] = Variable<String>(titleAr.value);
    }
    if (posterUrl.present) {
      map['poster_url'] = Variable<String>(posterUrl.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WatchHistoryCompanion(')
          ..write('videoId: $videoId, ')
          ..write('seriesId: $seriesId, ')
          ..write('season: $season, ')
          ..write('episode: $episode, ')
          ..write('positionMs: $positionMs, ')
          ..write('durationMs: $durationMs, ')
          ..write('finished: $finished, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('titleEn: $titleEn, ')
          ..write('titleAr: $titleAr, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('kind: $kind, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoritesTable extends Favorites
    with TableInfo<$FavoritesTable, FavoriteRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoritesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _titleIdMeta = const VerificationMeta(
    'titleId',
  );
  @override
  late final GeneratedColumn<String> titleId = GeneratedColumn<String>(
    'title_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleEnMeta = const VerificationMeta(
    'titleEn',
  );
  @override
  late final GeneratedColumn<String> titleEn = GeneratedColumn<String>(
    'title_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleArMeta = const VerificationMeta(
    'titleAr',
  );
  @override
  late final GeneratedColumn<String> titleAr = GeneratedColumn<String>(
    'title_ar',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _posterUrlMeta = const VerificationMeta(
    'posterUrl',
  );
  @override
  late final GeneratedColumn<String> posterUrl = GeneratedColumn<String>(
    'poster_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _yearMeta = const VerificationMeta('year');
  @override
  late final GeneratedColumn<int> year = GeneratedColumn<int>(
    'year',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _genreEnMeta = const VerificationMeta(
    'genreEn',
  );
  @override
  late final GeneratedColumn<String> genreEn = GeneratedColumn<String>(
    'genre_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _genreArMeta = const VerificationMeta(
    'genreAr',
  );
  @override
  late final GeneratedColumn<String> genreAr = GeneratedColumn<String>(
    'genre_ar',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    titleId,
    titleEn,
    titleAr,
    posterUrl,
    kind,
    year,
    genreEn,
    genreAr,
    addedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorites';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('title_id')) {
      context.handle(
        _titleIdMeta,
        titleId.isAcceptableOrUnknown(data['title_id']!, _titleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_titleIdMeta);
    }
    if (data.containsKey('title_en')) {
      context.handle(
        _titleEnMeta,
        titleEn.isAcceptableOrUnknown(data['title_en']!, _titleEnMeta),
      );
    }
    if (data.containsKey('title_ar')) {
      context.handle(
        _titleArMeta,
        titleAr.isAcceptableOrUnknown(data['title_ar']!, _titleArMeta),
      );
    }
    if (data.containsKey('poster_url')) {
      context.handle(
        _posterUrlMeta,
        posterUrl.isAcceptableOrUnknown(data['poster_url']!, _posterUrlMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('year')) {
      context.handle(
        _yearMeta,
        year.isAcceptableOrUnknown(data['year']!, _yearMeta),
      );
    }
    if (data.containsKey('genre_en')) {
      context.handle(
        _genreEnMeta,
        genreEn.isAcceptableOrUnknown(data['genre_en']!, _genreEnMeta),
      );
    }
    if (data.containsKey('genre_ar')) {
      context.handle(
        _genreArMeta,
        genreAr.isAcceptableOrUnknown(data['genre_ar']!, _genreArMeta),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {titleId};
  @override
  FavoriteRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteRow(
      titleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_id'],
      )!,
      titleEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_en'],
      ),
      titleAr: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_ar'],
      ),
      posterUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}poster_url'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      ),
      year: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}year'],
      ),
      genreEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}genre_en'],
      ),
      genreAr: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}genre_ar'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $FavoritesTable createAlias(String alias) {
    return $FavoritesTable(attachedDatabase, alias);
  }
}

class FavoriteRow extends DataClass implements Insertable<FavoriteRow> {
  /// The movie, or the series (its first episode's ID).
  final String titleId;
  final String? titleEn;
  final String? titleAr;
  final String? posterUrl;

  /// `VideoKind.name`.
  final String? kind;
  final int? year;

  /// The first genre, for the card's caption.
  final String? genreEn;
  final String? genreAr;
  final DateTime addedAt;
  const FavoriteRow({
    required this.titleId,
    this.titleEn,
    this.titleAr,
    this.posterUrl,
    this.kind,
    this.year,
    this.genreEn,
    this.genreAr,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['title_id'] = Variable<String>(titleId);
    if (!nullToAbsent || titleEn != null) {
      map['title_en'] = Variable<String>(titleEn);
    }
    if (!nullToAbsent || titleAr != null) {
      map['title_ar'] = Variable<String>(titleAr);
    }
    if (!nullToAbsent || posterUrl != null) {
      map['poster_url'] = Variable<String>(posterUrl);
    }
    if (!nullToAbsent || kind != null) {
      map['kind'] = Variable<String>(kind);
    }
    if (!nullToAbsent || year != null) {
      map['year'] = Variable<int>(year);
    }
    if (!nullToAbsent || genreEn != null) {
      map['genre_en'] = Variable<String>(genreEn);
    }
    if (!nullToAbsent || genreAr != null) {
      map['genre_ar'] = Variable<String>(genreAr);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    return map;
  }

  FavoritesCompanion toCompanion(bool nullToAbsent) {
    return FavoritesCompanion(
      titleId: Value(titleId),
      titleEn: titleEn == null && nullToAbsent
          ? const Value.absent()
          : Value(titleEn),
      titleAr: titleAr == null && nullToAbsent
          ? const Value.absent()
          : Value(titleAr),
      posterUrl: posterUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(posterUrl),
      kind: kind == null && nullToAbsent ? const Value.absent() : Value(kind),
      year: year == null && nullToAbsent ? const Value.absent() : Value(year),
      genreEn: genreEn == null && nullToAbsent
          ? const Value.absent()
          : Value(genreEn),
      genreAr: genreAr == null && nullToAbsent
          ? const Value.absent()
          : Value(genreAr),
      addedAt: Value(addedAt),
    );
  }

  factory FavoriteRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteRow(
      titleId: serializer.fromJson<String>(json['titleId']),
      titleEn: serializer.fromJson<String?>(json['titleEn']),
      titleAr: serializer.fromJson<String?>(json['titleAr']),
      posterUrl: serializer.fromJson<String?>(json['posterUrl']),
      kind: serializer.fromJson<String?>(json['kind']),
      year: serializer.fromJson<int?>(json['year']),
      genreEn: serializer.fromJson<String?>(json['genreEn']),
      genreAr: serializer.fromJson<String?>(json['genreAr']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'titleId': serializer.toJson<String>(titleId),
      'titleEn': serializer.toJson<String?>(titleEn),
      'titleAr': serializer.toJson<String?>(titleAr),
      'posterUrl': serializer.toJson<String?>(posterUrl),
      'kind': serializer.toJson<String?>(kind),
      'year': serializer.toJson<int?>(year),
      'genreEn': serializer.toJson<String?>(genreEn),
      'genreAr': serializer.toJson<String?>(genreAr),
      'addedAt': serializer.toJson<DateTime>(addedAt),
    };
  }

  FavoriteRow copyWith({
    String? titleId,
    Value<String?> titleEn = const Value.absent(),
    Value<String?> titleAr = const Value.absent(),
    Value<String?> posterUrl = const Value.absent(),
    Value<String?> kind = const Value.absent(),
    Value<int?> year = const Value.absent(),
    Value<String?> genreEn = const Value.absent(),
    Value<String?> genreAr = const Value.absent(),
    DateTime? addedAt,
  }) => FavoriteRow(
    titleId: titleId ?? this.titleId,
    titleEn: titleEn.present ? titleEn.value : this.titleEn,
    titleAr: titleAr.present ? titleAr.value : this.titleAr,
    posterUrl: posterUrl.present ? posterUrl.value : this.posterUrl,
    kind: kind.present ? kind.value : this.kind,
    year: year.present ? year.value : this.year,
    genreEn: genreEn.present ? genreEn.value : this.genreEn,
    genreAr: genreAr.present ? genreAr.value : this.genreAr,
    addedAt: addedAt ?? this.addedAt,
  );
  FavoriteRow copyWithCompanion(FavoritesCompanion data) {
    return FavoriteRow(
      titleId: data.titleId.present ? data.titleId.value : this.titleId,
      titleEn: data.titleEn.present ? data.titleEn.value : this.titleEn,
      titleAr: data.titleAr.present ? data.titleAr.value : this.titleAr,
      posterUrl: data.posterUrl.present ? data.posterUrl.value : this.posterUrl,
      kind: data.kind.present ? data.kind.value : this.kind,
      year: data.year.present ? data.year.value : this.year,
      genreEn: data.genreEn.present ? data.genreEn.value : this.genreEn,
      genreAr: data.genreAr.present ? data.genreAr.value : this.genreAr,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteRow(')
          ..write('titleId: $titleId, ')
          ..write('titleEn: $titleEn, ')
          ..write('titleAr: $titleAr, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('kind: $kind, ')
          ..write('year: $year, ')
          ..write('genreEn: $genreEn, ')
          ..write('genreAr: $genreAr, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    titleId,
    titleEn,
    titleAr,
    posterUrl,
    kind,
    year,
    genreEn,
    genreAr,
    addedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteRow &&
          other.titleId == this.titleId &&
          other.titleEn == this.titleEn &&
          other.titleAr == this.titleAr &&
          other.posterUrl == this.posterUrl &&
          other.kind == this.kind &&
          other.year == this.year &&
          other.genreEn == this.genreEn &&
          other.genreAr == this.genreAr &&
          other.addedAt == this.addedAt);
}

class FavoritesCompanion extends UpdateCompanion<FavoriteRow> {
  final Value<String> titleId;
  final Value<String?> titleEn;
  final Value<String?> titleAr;
  final Value<String?> posterUrl;
  final Value<String?> kind;
  final Value<int?> year;
  final Value<String?> genreEn;
  final Value<String?> genreAr;
  final Value<DateTime> addedAt;
  final Value<int> rowid;
  const FavoritesCompanion({
    this.titleId = const Value.absent(),
    this.titleEn = const Value.absent(),
    this.titleAr = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.year = const Value.absent(),
    this.genreEn = const Value.absent(),
    this.genreAr = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoritesCompanion.insert({
    required String titleId,
    this.titleEn = const Value.absent(),
    this.titleAr = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.year = const Value.absent(),
    this.genreEn = const Value.absent(),
    this.genreAr = const Value.absent(),
    required DateTime addedAt,
    this.rowid = const Value.absent(),
  }) : titleId = Value(titleId),
       addedAt = Value(addedAt);
  static Insertable<FavoriteRow> custom({
    Expression<String>? titleId,
    Expression<String>? titleEn,
    Expression<String>? titleAr,
    Expression<String>? posterUrl,
    Expression<String>? kind,
    Expression<int>? year,
    Expression<String>? genreEn,
    Expression<String>? genreAr,
    Expression<DateTime>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (titleId != null) 'title_id': titleId,
      if (titleEn != null) 'title_en': titleEn,
      if (titleAr != null) 'title_ar': titleAr,
      if (posterUrl != null) 'poster_url': posterUrl,
      if (kind != null) 'kind': kind,
      if (year != null) 'year': year,
      if (genreEn != null) 'genre_en': genreEn,
      if (genreAr != null) 'genre_ar': genreAr,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoritesCompanion copyWith({
    Value<String>? titleId,
    Value<String?>? titleEn,
    Value<String?>? titleAr,
    Value<String?>? posterUrl,
    Value<String?>? kind,
    Value<int?>? year,
    Value<String?>? genreEn,
    Value<String?>? genreAr,
    Value<DateTime>? addedAt,
    Value<int>? rowid,
  }) {
    return FavoritesCompanion(
      titleId: titleId ?? this.titleId,
      titleEn: titleEn ?? this.titleEn,
      titleAr: titleAr ?? this.titleAr,
      posterUrl: posterUrl ?? this.posterUrl,
      kind: kind ?? this.kind,
      year: year ?? this.year,
      genreEn: genreEn ?? this.genreEn,
      genreAr: genreAr ?? this.genreAr,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (titleId.present) {
      map['title_id'] = Variable<String>(titleId.value);
    }
    if (titleEn.present) {
      map['title_en'] = Variable<String>(titleEn.value);
    }
    if (titleAr.present) {
      map['title_ar'] = Variable<String>(titleAr.value);
    }
    if (posterUrl.present) {
      map['poster_url'] = Variable<String>(posterUrl.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (year.present) {
      map['year'] = Variable<int>(year.value);
    }
    if (genreEn.present) {
      map['genre_en'] = Variable<String>(genreEn.value);
    }
    if (genreAr.present) {
      map['genre_ar'] = Variable<String>(genreAr.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoritesCompanion(')
          ..write('titleId: $titleId, ')
          ..write('titleEn: $titleEn, ')
          ..write('titleAr: $titleAr, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('kind: $kind, ')
          ..write('year: $year, ')
          ..write('genreEn: $genreEn, ')
          ..write('genreAr: $genreAr, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ContinueHiddenTable extends ContinueHidden
    with TableInfo<$ContinueHiddenTable, HiddenContinueRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ContinueHiddenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _titleIdMeta = const VerificationMeta(
    'titleId',
  );
  @override
  late final GeneratedColumn<String> titleId = GeneratedColumn<String>(
    'title_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hiddenAtMeta = const VerificationMeta(
    'hiddenAt',
  );
  @override
  late final GeneratedColumn<DateTime> hiddenAt = GeneratedColumn<DateTime>(
    'hidden_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [titleId, hiddenAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'continue_hidden';
  @override
  VerificationContext validateIntegrity(
    Insertable<HiddenContinueRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('title_id')) {
      context.handle(
        _titleIdMeta,
        titleId.isAcceptableOrUnknown(data['title_id']!, _titleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_titleIdMeta);
    }
    if (data.containsKey('hidden_at')) {
      context.handle(
        _hiddenAtMeta,
        hiddenAt.isAcceptableOrUnknown(data['hidden_at']!, _hiddenAtMeta),
      );
    } else if (isInserting) {
      context.missing(_hiddenAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {titleId};
  @override
  HiddenContinueRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HiddenContinueRow(
      titleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_id'],
      )!,
      hiddenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}hidden_at'],
      )!,
    );
  }

  @override
  $ContinueHiddenTable createAlias(String alias) {
    return $ContinueHiddenTable(attachedDatabase, alias);
  }
}

class HiddenContinueRow extends DataClass
    implements Insertable<HiddenContinueRow> {
  /// The movie, or the series.
  final String titleId;
  final DateTime hiddenAt;
  const HiddenContinueRow({required this.titleId, required this.hiddenAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['title_id'] = Variable<String>(titleId);
    map['hidden_at'] = Variable<DateTime>(hiddenAt);
    return map;
  }

  ContinueHiddenCompanion toCompanion(bool nullToAbsent) {
    return ContinueHiddenCompanion(
      titleId: Value(titleId),
      hiddenAt: Value(hiddenAt),
    );
  }

  factory HiddenContinueRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HiddenContinueRow(
      titleId: serializer.fromJson<String>(json['titleId']),
      hiddenAt: serializer.fromJson<DateTime>(json['hiddenAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'titleId': serializer.toJson<String>(titleId),
      'hiddenAt': serializer.toJson<DateTime>(hiddenAt),
    };
  }

  HiddenContinueRow copyWith({String? titleId, DateTime? hiddenAt}) =>
      HiddenContinueRow(
        titleId: titleId ?? this.titleId,
        hiddenAt: hiddenAt ?? this.hiddenAt,
      );
  HiddenContinueRow copyWithCompanion(ContinueHiddenCompanion data) {
    return HiddenContinueRow(
      titleId: data.titleId.present ? data.titleId.value : this.titleId,
      hiddenAt: data.hiddenAt.present ? data.hiddenAt.value : this.hiddenAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HiddenContinueRow(')
          ..write('titleId: $titleId, ')
          ..write('hiddenAt: $hiddenAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(titleId, hiddenAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HiddenContinueRow &&
          other.titleId == this.titleId &&
          other.hiddenAt == this.hiddenAt);
}

class ContinueHiddenCompanion extends UpdateCompanion<HiddenContinueRow> {
  final Value<String> titleId;
  final Value<DateTime> hiddenAt;
  final Value<int> rowid;
  const ContinueHiddenCompanion({
    this.titleId = const Value.absent(),
    this.hiddenAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ContinueHiddenCompanion.insert({
    required String titleId,
    required DateTime hiddenAt,
    this.rowid = const Value.absent(),
  }) : titleId = Value(titleId),
       hiddenAt = Value(hiddenAt);
  static Insertable<HiddenContinueRow> custom({
    Expression<String>? titleId,
    Expression<DateTime>? hiddenAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (titleId != null) 'title_id': titleId,
      if (hiddenAt != null) 'hidden_at': hiddenAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ContinueHiddenCompanion copyWith({
    Value<String>? titleId,
    Value<DateTime>? hiddenAt,
    Value<int>? rowid,
  }) {
    return ContinueHiddenCompanion(
      titleId: titleId ?? this.titleId,
      hiddenAt: hiddenAt ?? this.hiddenAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (titleId.present) {
      map['title_id'] = Variable<String>(titleId.value);
    }
    if (hiddenAt.present) {
      map['hidden_at'] = Variable<DateTime>(hiddenAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ContinueHiddenCompanion(')
          ..write('titleId: $titleId, ')
          ..write('hiddenAt: $hiddenAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DownloadsTable extends Downloads
    with TableInfo<$DownloadsTable, DownloadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DownloadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _videoIdMeta = const VerificationMeta(
    'videoId',
  );
  @override
  late final GeneratedColumn<String> videoId = GeneratedColumn<String>(
    'video_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleIdMeta = const VerificationMeta(
    'titleId',
  );
  @override
  late final GeneratedColumn<String> titleId = GeneratedColumn<String>(
    'title_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seasonMeta = const VerificationMeta('season');
  @override
  late final GeneratedColumn<int> season = GeneratedColumn<int>(
    'season',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _episodeMeta = const VerificationMeta(
    'episode',
  );
  @override
  late final GeneratedColumn<int> episode = GeneratedColumn<int>(
    'episode',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _episodeLastMeta = const VerificationMeta(
    'episodeLast',
  );
  @override
  late final GeneratedColumn<int> episodeLast = GeneratedColumn<int>(
    'episode_last',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _finaleMeta = const VerificationMeta('finale');
  @override
  late final GeneratedColumn<bool> finale = GeneratedColumn<bool>(
    'finale',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("finale" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _titleEnMeta = const VerificationMeta(
    'titleEn',
  );
  @override
  late final GeneratedColumn<String> titleEn = GeneratedColumn<String>(
    'title_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleArMeta = const VerificationMeta(
    'titleAr',
  );
  @override
  late final GeneratedColumn<String> titleAr = GeneratedColumn<String>(
    'title_ar',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _posterUrlMeta = const VerificationMeta(
    'posterUrl',
  );
  @override
  late final GeneratedColumn<String> posterUrl = GeneratedColumn<String>(
    'poster_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _yearMeta = const VerificationMeta('year');
  @override
  late final GeneratedColumn<int> year = GeneratedColumn<int>(
    'year',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _qualityMeta = const VerificationMeta(
    'quality',
  );
  @override
  late final GeneratedColumn<String> quality = GeneratedColumn<String>(
    'quality',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baseDirectoryMeta = const VerificationMeta(
    'baseDirectory',
  );
  @override
  late final GeneratedColumn<String> baseDirectory = GeneratedColumn<String>(
    'base_directory',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directoryMeta = const VerificationMeta(
    'directory',
  );
  @override
  late final GeneratedColumn<String> directory = GeneratedColumn<String>(
    'directory',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subtitlesMeta = const VerificationMeta(
    'subtitles',
  );
  @override
  late final GeneratedColumn<String> subtitles = GeneratedColumn<String>(
    'subtitles',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _totalBytesMeta = const VerificationMeta(
    'totalBytes',
  );
  @override
  late final GeneratedColumn<int> totalBytes = GeneratedColumn<int>(
    'total_bytes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _downloadedBytesMeta = const VerificationMeta(
    'downloadedBytes',
  );
  @override
  late final GeneratedColumn<int> downloadedBytes = GeneratedColumn<int>(
    'downloaded_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pausedByUserMeta = const VerificationMeta(
    'pausedByUser',
  );
  @override
  late final GeneratedColumn<bool> pausedByUser = GeneratedColumn<bool>(
    'paused_by_user',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("paused_by_user" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _startedOverMeta = const VerificationMeta(
    'startedOver',
  );
  @override
  late final GeneratedColumn<bool> startedOver = GeneratedColumn<bool>(
    'started_over',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("started_over" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _problemMeta = const VerificationMeta(
    'problem',
  );
  @override
  late final GeneratedColumn<String> problem = GeneratedColumn<String>(
    'problem',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _problemDetailMeta = const VerificationMeta(
    'problemDetail',
  );
  @override
  late final GeneratedColumn<String> problemDetail = GeneratedColumn<String>(
    'problem_detail',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<DateTime> completedAt = GeneratedColumn<DateTime>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contentUriMeta = const VerificationMeta(
    'contentUri',
  );
  @override
  late final GeneratedColumn<String> contentUri = GeneratedColumn<String>(
    'content_uri',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etagMeta = const VerificationMeta('etag');
  @override
  late final GeneratedColumn<String> etag = GeneratedColumn<String>(
    'etag',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _md5ChecksumMeta = const VerificationMeta(
    'md5Checksum',
  );
  @override
  late final GeneratedColumn<String> md5Checksum = GeneratedColumn<String>(
    'md5_checksum',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _checkedMeta = const VerificationMeta(
    'checked',
  );
  @override
  late final GeneratedColumn<String> checked = GeneratedColumn<String>(
    'checked',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    videoId,
    titleId,
    season,
    episode,
    episodeLast,
    finale,
    titleEn,
    titleAr,
    posterUrl,
    kind,
    year,
    durationMs,
    quality,
    baseDirectory,
    directory,
    fileName,
    subtitles,
    totalBytes,
    downloadedBytes,
    status,
    pausedByUser,
    startedOver,
    problem,
    problemDetail,
    addedAt,
    updatedAt,
    completedAt,
    contentUri,
    etag,
    md5Checksum,
    checked,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'downloads';
  @override
  VerificationContext validateIntegrity(
    Insertable<DownloadRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('video_id')) {
      context.handle(
        _videoIdMeta,
        videoId.isAcceptableOrUnknown(data['video_id']!, _videoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_videoIdMeta);
    }
    if (data.containsKey('title_id')) {
      context.handle(
        _titleIdMeta,
        titleId.isAcceptableOrUnknown(data['title_id']!, _titleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_titleIdMeta);
    }
    if (data.containsKey('season')) {
      context.handle(
        _seasonMeta,
        season.isAcceptableOrUnknown(data['season']!, _seasonMeta),
      );
    }
    if (data.containsKey('episode')) {
      context.handle(
        _episodeMeta,
        episode.isAcceptableOrUnknown(data['episode']!, _episodeMeta),
      );
    }
    if (data.containsKey('episode_last')) {
      context.handle(
        _episodeLastMeta,
        episodeLast.isAcceptableOrUnknown(
          data['episode_last']!,
          _episodeLastMeta,
        ),
      );
    }
    if (data.containsKey('finale')) {
      context.handle(
        _finaleMeta,
        finale.isAcceptableOrUnknown(data['finale']!, _finaleMeta),
      );
    }
    if (data.containsKey('title_en')) {
      context.handle(
        _titleEnMeta,
        titleEn.isAcceptableOrUnknown(data['title_en']!, _titleEnMeta),
      );
    }
    if (data.containsKey('title_ar')) {
      context.handle(
        _titleArMeta,
        titleAr.isAcceptableOrUnknown(data['title_ar']!, _titleArMeta),
      );
    }
    if (data.containsKey('poster_url')) {
      context.handle(
        _posterUrlMeta,
        posterUrl.isAcceptableOrUnknown(data['poster_url']!, _posterUrlMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('year')) {
      context.handle(
        _yearMeta,
        year.isAcceptableOrUnknown(data['year']!, _yearMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('quality')) {
      context.handle(
        _qualityMeta,
        quality.isAcceptableOrUnknown(data['quality']!, _qualityMeta),
      );
    } else if (isInserting) {
      context.missing(_qualityMeta);
    }
    if (data.containsKey('base_directory')) {
      context.handle(
        _baseDirectoryMeta,
        baseDirectory.isAcceptableOrUnknown(
          data['base_directory']!,
          _baseDirectoryMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_baseDirectoryMeta);
    }
    if (data.containsKey('directory')) {
      context.handle(
        _directoryMeta,
        directory.isAcceptableOrUnknown(data['directory']!, _directoryMeta),
      );
    } else if (isInserting) {
      context.missing(_directoryMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('subtitles')) {
      context.handle(
        _subtitlesMeta,
        subtitles.isAcceptableOrUnknown(data['subtitles']!, _subtitlesMeta),
      );
    }
    if (data.containsKey('total_bytes')) {
      context.handle(
        _totalBytesMeta,
        totalBytes.isAcceptableOrUnknown(data['total_bytes']!, _totalBytesMeta),
      );
    }
    if (data.containsKey('downloaded_bytes')) {
      context.handle(
        _downloadedBytesMeta,
        downloadedBytes.isAcceptableOrUnknown(
          data['downloaded_bytes']!,
          _downloadedBytesMeta,
        ),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('paused_by_user')) {
      context.handle(
        _pausedByUserMeta,
        pausedByUser.isAcceptableOrUnknown(
          data['paused_by_user']!,
          _pausedByUserMeta,
        ),
      );
    }
    if (data.containsKey('started_over')) {
      context.handle(
        _startedOverMeta,
        startedOver.isAcceptableOrUnknown(
          data['started_over']!,
          _startedOverMeta,
        ),
      );
    }
    if (data.containsKey('problem')) {
      context.handle(
        _problemMeta,
        problem.isAcceptableOrUnknown(data['problem']!, _problemMeta),
      );
    }
    if (data.containsKey('problem_detail')) {
      context.handle(
        _problemDetailMeta,
        problemDetail.isAcceptableOrUnknown(
          data['problem_detail']!,
          _problemDetailMeta,
        ),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    if (data.containsKey('content_uri')) {
      context.handle(
        _contentUriMeta,
        contentUri.isAcceptableOrUnknown(data['content_uri']!, _contentUriMeta),
      );
    }
    if (data.containsKey('etag')) {
      context.handle(
        _etagMeta,
        etag.isAcceptableOrUnknown(data['etag']!, _etagMeta),
      );
    }
    if (data.containsKey('md5_checksum')) {
      context.handle(
        _md5ChecksumMeta,
        md5Checksum.isAcceptableOrUnknown(
          data['md5_checksum']!,
          _md5ChecksumMeta,
        ),
      );
    }
    if (data.containsKey('checked')) {
      context.handle(
        _checkedMeta,
        checked.isAcceptableOrUnknown(data['checked']!, _checkedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {videoId};
  @override
  DownloadRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DownloadRow(
      videoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}video_id'],
      )!,
      titleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_id'],
      )!,
      season: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}season'],
      ),
      episode: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}episode'],
      ),
      episodeLast: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}episode_last'],
      ),
      finale: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}finale'],
      )!,
      titleEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_en'],
      ),
      titleAr: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_ar'],
      ),
      posterUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}poster_url'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      ),
      year: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}year'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      ),
      quality: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}quality'],
      )!,
      baseDirectory: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}base_directory'],
      )!,
      directory: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}directory'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      subtitles: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subtitles'],
      )!,
      totalBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_bytes'],
      ),
      downloadedBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}downloaded_bytes'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      pausedByUser: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}paused_by_user'],
      )!,
      startedOver: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}started_over'],
      )!,
      problem: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}problem'],
      ),
      problemDetail: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}problem_detail'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      ),
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}completed_at'],
      ),
      contentUri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_uri'],
      ),
      etag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}etag'],
      ),
      md5Checksum: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}md5_checksum'],
      ),
      checked: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}checked'],
      ),
    );
  }

  @override
  $DownloadsTable createAlias(String alias) {
    return $DownloadsTable(attachedDatabase, alias);
  }
}

class DownloadRow extends DataClass implements Insertable<DownloadRow> {
  /// The movie or episode; also the downloader's task ID.
  final String videoId;

  /// The movie, or the series (its first episode's ID).
  final String titleId;
  final int? season;

  /// The server's `episodeNummer`, and the last number of a double episode.
  final int? episode;
  final int? episodeLast;
  final bool finale;
  final String? titleEn;
  final String? titleAr;
  final String? posterUrl;

  /// `VideoKind.name`.
  final String? kind;
  final int? year;
  final int? durationMs;

  /// The stream's resolution, e.g. "1080p".
  final String quality;

  /// background_downloader's `BaseDirectory.name`, the folder and the file.
  final String baseDirectory;
  final String directory;
  final String fileName;

  /// The subtitle files beside the video, as JSON:
  /// `[{"lang": "ar", "file": "….ar.srt", "format": "srt"}]`.
  final String subtitles;
  final int? totalBytes;

  /// Bytes downloaded so far, persisted at most every 2 s while running and
  /// on every pause, failure or completion.
  final int downloadedBytes;

  /// `DownloadStatus.name`.
  final String status;

  /// Whether the user pressed Pause (vs. paused by connectivity loss).
  final bool pausedByUser;

  /// True after a retry had to restart from 0; cleared on the next progress.
  final bool startedOver;

  /// Why it failed (`DownloadProblem.name`), when it did.
  final String? problem;

  /// The engine's own error description, for logs and Details. Never parsed.
  final String? problemDetail;
  final DateTime addedAt;
  final DateTime? updatedAt;
  final DateTime? completedAt;

  /// MediaStore content URI on Android, if finishing used MediaStore.
  final String? contentUri;

  /// The file's ETag (quotes included) when its download started: every
  /// request sends it as `If-Match`, so a file that changed on the server is
  /// never glued to the old one (docs/DOWNLOADS.md §13.2 rule 13).
  final String? etag;

  /// `x-amz-meta-md5chksum` (the whole file's MD5, base64), when the CDN
  /// sent it: one of the checksums a finished file is checked against
  /// (docs/DOWNLOADS.md §13.2 rule 12).
  final String? md5Checksum;

  /// What checking the finished file found: `verified` or `unverifiable`
  /// (`DownloadCheck`); `null` for files finished before checks existed.
  final String? checked;
  const DownloadRow({
    required this.videoId,
    required this.titleId,
    this.season,
    this.episode,
    this.episodeLast,
    required this.finale,
    this.titleEn,
    this.titleAr,
    this.posterUrl,
    this.kind,
    this.year,
    this.durationMs,
    required this.quality,
    required this.baseDirectory,
    required this.directory,
    required this.fileName,
    required this.subtitles,
    this.totalBytes,
    required this.downloadedBytes,
    required this.status,
    required this.pausedByUser,
    required this.startedOver,
    this.problem,
    this.problemDetail,
    required this.addedAt,
    this.updatedAt,
    this.completedAt,
    this.contentUri,
    this.etag,
    this.md5Checksum,
    this.checked,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['video_id'] = Variable<String>(videoId);
    map['title_id'] = Variable<String>(titleId);
    if (!nullToAbsent || season != null) {
      map['season'] = Variable<int>(season);
    }
    if (!nullToAbsent || episode != null) {
      map['episode'] = Variable<int>(episode);
    }
    if (!nullToAbsent || episodeLast != null) {
      map['episode_last'] = Variable<int>(episodeLast);
    }
    map['finale'] = Variable<bool>(finale);
    if (!nullToAbsent || titleEn != null) {
      map['title_en'] = Variable<String>(titleEn);
    }
    if (!nullToAbsent || titleAr != null) {
      map['title_ar'] = Variable<String>(titleAr);
    }
    if (!nullToAbsent || posterUrl != null) {
      map['poster_url'] = Variable<String>(posterUrl);
    }
    if (!nullToAbsent || kind != null) {
      map['kind'] = Variable<String>(kind);
    }
    if (!nullToAbsent || year != null) {
      map['year'] = Variable<int>(year);
    }
    if (!nullToAbsent || durationMs != null) {
      map['duration_ms'] = Variable<int>(durationMs);
    }
    map['quality'] = Variable<String>(quality);
    map['base_directory'] = Variable<String>(baseDirectory);
    map['directory'] = Variable<String>(directory);
    map['file_name'] = Variable<String>(fileName);
    map['subtitles'] = Variable<String>(subtitles);
    if (!nullToAbsent || totalBytes != null) {
      map['total_bytes'] = Variable<int>(totalBytes);
    }
    map['downloaded_bytes'] = Variable<int>(downloadedBytes);
    map['status'] = Variable<String>(status);
    map['paused_by_user'] = Variable<bool>(pausedByUser);
    map['started_over'] = Variable<bool>(startedOver);
    if (!nullToAbsent || problem != null) {
      map['problem'] = Variable<String>(problem);
    }
    if (!nullToAbsent || problemDetail != null) {
      map['problem_detail'] = Variable<String>(problemDetail);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    if (!nullToAbsent || updatedAt != null) {
      map['updated_at'] = Variable<DateTime>(updatedAt);
    }
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<DateTime>(completedAt);
    }
    if (!nullToAbsent || contentUri != null) {
      map['content_uri'] = Variable<String>(contentUri);
    }
    if (!nullToAbsent || etag != null) {
      map['etag'] = Variable<String>(etag);
    }
    if (!nullToAbsent || md5Checksum != null) {
      map['md5_checksum'] = Variable<String>(md5Checksum);
    }
    if (!nullToAbsent || checked != null) {
      map['checked'] = Variable<String>(checked);
    }
    return map;
  }

  DownloadsCompanion toCompanion(bool nullToAbsent) {
    return DownloadsCompanion(
      videoId: Value(videoId),
      titleId: Value(titleId),
      season: season == null && nullToAbsent
          ? const Value.absent()
          : Value(season),
      episode: episode == null && nullToAbsent
          ? const Value.absent()
          : Value(episode),
      episodeLast: episodeLast == null && nullToAbsent
          ? const Value.absent()
          : Value(episodeLast),
      finale: Value(finale),
      titleEn: titleEn == null && nullToAbsent
          ? const Value.absent()
          : Value(titleEn),
      titleAr: titleAr == null && nullToAbsent
          ? const Value.absent()
          : Value(titleAr),
      posterUrl: posterUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(posterUrl),
      kind: kind == null && nullToAbsent ? const Value.absent() : Value(kind),
      year: year == null && nullToAbsent ? const Value.absent() : Value(year),
      durationMs: durationMs == null && nullToAbsent
          ? const Value.absent()
          : Value(durationMs),
      quality: Value(quality),
      baseDirectory: Value(baseDirectory),
      directory: Value(directory),
      fileName: Value(fileName),
      subtitles: Value(subtitles),
      totalBytes: totalBytes == null && nullToAbsent
          ? const Value.absent()
          : Value(totalBytes),
      downloadedBytes: Value(downloadedBytes),
      status: Value(status),
      pausedByUser: Value(pausedByUser),
      startedOver: Value(startedOver),
      problem: problem == null && nullToAbsent
          ? const Value.absent()
          : Value(problem),
      problemDetail: problemDetail == null && nullToAbsent
          ? const Value.absent()
          : Value(problemDetail),
      addedAt: Value(addedAt),
      updatedAt: updatedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(updatedAt),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
      contentUri: contentUri == null && nullToAbsent
          ? const Value.absent()
          : Value(contentUri),
      etag: etag == null && nullToAbsent ? const Value.absent() : Value(etag),
      md5Checksum: md5Checksum == null && nullToAbsent
          ? const Value.absent()
          : Value(md5Checksum),
      checked: checked == null && nullToAbsent
          ? const Value.absent()
          : Value(checked),
    );
  }

  factory DownloadRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DownloadRow(
      videoId: serializer.fromJson<String>(json['videoId']),
      titleId: serializer.fromJson<String>(json['titleId']),
      season: serializer.fromJson<int?>(json['season']),
      episode: serializer.fromJson<int?>(json['episode']),
      episodeLast: serializer.fromJson<int?>(json['episodeLast']),
      finale: serializer.fromJson<bool>(json['finale']),
      titleEn: serializer.fromJson<String?>(json['titleEn']),
      titleAr: serializer.fromJson<String?>(json['titleAr']),
      posterUrl: serializer.fromJson<String?>(json['posterUrl']),
      kind: serializer.fromJson<String?>(json['kind']),
      year: serializer.fromJson<int?>(json['year']),
      durationMs: serializer.fromJson<int?>(json['durationMs']),
      quality: serializer.fromJson<String>(json['quality']),
      baseDirectory: serializer.fromJson<String>(json['baseDirectory']),
      directory: serializer.fromJson<String>(json['directory']),
      fileName: serializer.fromJson<String>(json['fileName']),
      subtitles: serializer.fromJson<String>(json['subtitles']),
      totalBytes: serializer.fromJson<int?>(json['totalBytes']),
      downloadedBytes: serializer.fromJson<int>(json['downloadedBytes']),
      status: serializer.fromJson<String>(json['status']),
      pausedByUser: serializer.fromJson<bool>(json['pausedByUser']),
      startedOver: serializer.fromJson<bool>(json['startedOver']),
      problem: serializer.fromJson<String?>(json['problem']),
      problemDetail: serializer.fromJson<String?>(json['problemDetail']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
      updatedAt: serializer.fromJson<DateTime?>(json['updatedAt']),
      completedAt: serializer.fromJson<DateTime?>(json['completedAt']),
      contentUri: serializer.fromJson<String?>(json['contentUri']),
      etag: serializer.fromJson<String?>(json['etag']),
      md5Checksum: serializer.fromJson<String?>(json['md5Checksum']),
      checked: serializer.fromJson<String?>(json['checked']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'videoId': serializer.toJson<String>(videoId),
      'titleId': serializer.toJson<String>(titleId),
      'season': serializer.toJson<int?>(season),
      'episode': serializer.toJson<int?>(episode),
      'episodeLast': serializer.toJson<int?>(episodeLast),
      'finale': serializer.toJson<bool>(finale),
      'titleEn': serializer.toJson<String?>(titleEn),
      'titleAr': serializer.toJson<String?>(titleAr),
      'posterUrl': serializer.toJson<String?>(posterUrl),
      'kind': serializer.toJson<String?>(kind),
      'year': serializer.toJson<int?>(year),
      'durationMs': serializer.toJson<int?>(durationMs),
      'quality': serializer.toJson<String>(quality),
      'baseDirectory': serializer.toJson<String>(baseDirectory),
      'directory': serializer.toJson<String>(directory),
      'fileName': serializer.toJson<String>(fileName),
      'subtitles': serializer.toJson<String>(subtitles),
      'totalBytes': serializer.toJson<int?>(totalBytes),
      'downloadedBytes': serializer.toJson<int>(downloadedBytes),
      'status': serializer.toJson<String>(status),
      'pausedByUser': serializer.toJson<bool>(pausedByUser),
      'startedOver': serializer.toJson<bool>(startedOver),
      'problem': serializer.toJson<String?>(problem),
      'problemDetail': serializer.toJson<String?>(problemDetail),
      'addedAt': serializer.toJson<DateTime>(addedAt),
      'updatedAt': serializer.toJson<DateTime?>(updatedAt),
      'completedAt': serializer.toJson<DateTime?>(completedAt),
      'contentUri': serializer.toJson<String?>(contentUri),
      'etag': serializer.toJson<String?>(etag),
      'md5Checksum': serializer.toJson<String?>(md5Checksum),
      'checked': serializer.toJson<String?>(checked),
    };
  }

  DownloadRow copyWith({
    String? videoId,
    String? titleId,
    Value<int?> season = const Value.absent(),
    Value<int?> episode = const Value.absent(),
    Value<int?> episodeLast = const Value.absent(),
    bool? finale,
    Value<String?> titleEn = const Value.absent(),
    Value<String?> titleAr = const Value.absent(),
    Value<String?> posterUrl = const Value.absent(),
    Value<String?> kind = const Value.absent(),
    Value<int?> year = const Value.absent(),
    Value<int?> durationMs = const Value.absent(),
    String? quality,
    String? baseDirectory,
    String? directory,
    String? fileName,
    String? subtitles,
    Value<int?> totalBytes = const Value.absent(),
    int? downloadedBytes,
    String? status,
    bool? pausedByUser,
    bool? startedOver,
    Value<String?> problem = const Value.absent(),
    Value<String?> problemDetail = const Value.absent(),
    DateTime? addedAt,
    Value<DateTime?> updatedAt = const Value.absent(),
    Value<DateTime?> completedAt = const Value.absent(),
    Value<String?> contentUri = const Value.absent(),
    Value<String?> etag = const Value.absent(),
    Value<String?> md5Checksum = const Value.absent(),
    Value<String?> checked = const Value.absent(),
  }) => DownloadRow(
    videoId: videoId ?? this.videoId,
    titleId: titleId ?? this.titleId,
    season: season.present ? season.value : this.season,
    episode: episode.present ? episode.value : this.episode,
    episodeLast: episodeLast.present ? episodeLast.value : this.episodeLast,
    finale: finale ?? this.finale,
    titleEn: titleEn.present ? titleEn.value : this.titleEn,
    titleAr: titleAr.present ? titleAr.value : this.titleAr,
    posterUrl: posterUrl.present ? posterUrl.value : this.posterUrl,
    kind: kind.present ? kind.value : this.kind,
    year: year.present ? year.value : this.year,
    durationMs: durationMs.present ? durationMs.value : this.durationMs,
    quality: quality ?? this.quality,
    baseDirectory: baseDirectory ?? this.baseDirectory,
    directory: directory ?? this.directory,
    fileName: fileName ?? this.fileName,
    subtitles: subtitles ?? this.subtitles,
    totalBytes: totalBytes.present ? totalBytes.value : this.totalBytes,
    downloadedBytes: downloadedBytes ?? this.downloadedBytes,
    status: status ?? this.status,
    pausedByUser: pausedByUser ?? this.pausedByUser,
    startedOver: startedOver ?? this.startedOver,
    problem: problem.present ? problem.value : this.problem,
    problemDetail: problemDetail.present
        ? problemDetail.value
        : this.problemDetail,
    addedAt: addedAt ?? this.addedAt,
    updatedAt: updatedAt.present ? updatedAt.value : this.updatedAt,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
    contentUri: contentUri.present ? contentUri.value : this.contentUri,
    etag: etag.present ? etag.value : this.etag,
    md5Checksum: md5Checksum.present ? md5Checksum.value : this.md5Checksum,
    checked: checked.present ? checked.value : this.checked,
  );
  DownloadRow copyWithCompanion(DownloadsCompanion data) {
    return DownloadRow(
      videoId: data.videoId.present ? data.videoId.value : this.videoId,
      titleId: data.titleId.present ? data.titleId.value : this.titleId,
      season: data.season.present ? data.season.value : this.season,
      episode: data.episode.present ? data.episode.value : this.episode,
      episodeLast: data.episodeLast.present
          ? data.episodeLast.value
          : this.episodeLast,
      finale: data.finale.present ? data.finale.value : this.finale,
      titleEn: data.titleEn.present ? data.titleEn.value : this.titleEn,
      titleAr: data.titleAr.present ? data.titleAr.value : this.titleAr,
      posterUrl: data.posterUrl.present ? data.posterUrl.value : this.posterUrl,
      kind: data.kind.present ? data.kind.value : this.kind,
      year: data.year.present ? data.year.value : this.year,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      quality: data.quality.present ? data.quality.value : this.quality,
      baseDirectory: data.baseDirectory.present
          ? data.baseDirectory.value
          : this.baseDirectory,
      directory: data.directory.present ? data.directory.value : this.directory,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      subtitles: data.subtitles.present ? data.subtitles.value : this.subtitles,
      totalBytes: data.totalBytes.present
          ? data.totalBytes.value
          : this.totalBytes,
      downloadedBytes: data.downloadedBytes.present
          ? data.downloadedBytes.value
          : this.downloadedBytes,
      status: data.status.present ? data.status.value : this.status,
      pausedByUser: data.pausedByUser.present
          ? data.pausedByUser.value
          : this.pausedByUser,
      startedOver: data.startedOver.present
          ? data.startedOver.value
          : this.startedOver,
      problem: data.problem.present ? data.problem.value : this.problem,
      problemDetail: data.problemDetail.present
          ? data.problemDetail.value
          : this.problemDetail,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
      contentUri: data.contentUri.present
          ? data.contentUri.value
          : this.contentUri,
      etag: data.etag.present ? data.etag.value : this.etag,
      md5Checksum: data.md5Checksum.present
          ? data.md5Checksum.value
          : this.md5Checksum,
      checked: data.checked.present ? data.checked.value : this.checked,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DownloadRow(')
          ..write('videoId: $videoId, ')
          ..write('titleId: $titleId, ')
          ..write('season: $season, ')
          ..write('episode: $episode, ')
          ..write('episodeLast: $episodeLast, ')
          ..write('finale: $finale, ')
          ..write('titleEn: $titleEn, ')
          ..write('titleAr: $titleAr, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('kind: $kind, ')
          ..write('year: $year, ')
          ..write('durationMs: $durationMs, ')
          ..write('quality: $quality, ')
          ..write('baseDirectory: $baseDirectory, ')
          ..write('directory: $directory, ')
          ..write('fileName: $fileName, ')
          ..write('subtitles: $subtitles, ')
          ..write('totalBytes: $totalBytes, ')
          ..write('downloadedBytes: $downloadedBytes, ')
          ..write('status: $status, ')
          ..write('pausedByUser: $pausedByUser, ')
          ..write('startedOver: $startedOver, ')
          ..write('problem: $problem, ')
          ..write('problemDetail: $problemDetail, ')
          ..write('addedAt: $addedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('completedAt: $completedAt, ')
          ..write('contentUri: $contentUri, ')
          ..write('etag: $etag, ')
          ..write('md5Checksum: $md5Checksum, ')
          ..write('checked: $checked')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    videoId,
    titleId,
    season,
    episode,
    episodeLast,
    finale,
    titleEn,
    titleAr,
    posterUrl,
    kind,
    year,
    durationMs,
    quality,
    baseDirectory,
    directory,
    fileName,
    subtitles,
    totalBytes,
    downloadedBytes,
    status,
    pausedByUser,
    startedOver,
    problem,
    problemDetail,
    addedAt,
    updatedAt,
    completedAt,
    contentUri,
    etag,
    md5Checksum,
    checked,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DownloadRow &&
          other.videoId == this.videoId &&
          other.titleId == this.titleId &&
          other.season == this.season &&
          other.episode == this.episode &&
          other.episodeLast == this.episodeLast &&
          other.finale == this.finale &&
          other.titleEn == this.titleEn &&
          other.titleAr == this.titleAr &&
          other.posterUrl == this.posterUrl &&
          other.kind == this.kind &&
          other.year == this.year &&
          other.durationMs == this.durationMs &&
          other.quality == this.quality &&
          other.baseDirectory == this.baseDirectory &&
          other.directory == this.directory &&
          other.fileName == this.fileName &&
          other.subtitles == this.subtitles &&
          other.totalBytes == this.totalBytes &&
          other.downloadedBytes == this.downloadedBytes &&
          other.status == this.status &&
          other.pausedByUser == this.pausedByUser &&
          other.startedOver == this.startedOver &&
          other.problem == this.problem &&
          other.problemDetail == this.problemDetail &&
          other.addedAt == this.addedAt &&
          other.updatedAt == this.updatedAt &&
          other.completedAt == this.completedAt &&
          other.contentUri == this.contentUri &&
          other.etag == this.etag &&
          other.md5Checksum == this.md5Checksum &&
          other.checked == this.checked);
}

class DownloadsCompanion extends UpdateCompanion<DownloadRow> {
  final Value<String> videoId;
  final Value<String> titleId;
  final Value<int?> season;
  final Value<int?> episode;
  final Value<int?> episodeLast;
  final Value<bool> finale;
  final Value<String?> titleEn;
  final Value<String?> titleAr;
  final Value<String?> posterUrl;
  final Value<String?> kind;
  final Value<int?> year;
  final Value<int?> durationMs;
  final Value<String> quality;
  final Value<String> baseDirectory;
  final Value<String> directory;
  final Value<String> fileName;
  final Value<String> subtitles;
  final Value<int?> totalBytes;
  final Value<int> downloadedBytes;
  final Value<String> status;
  final Value<bool> pausedByUser;
  final Value<bool> startedOver;
  final Value<String?> problem;
  final Value<String?> problemDetail;
  final Value<DateTime> addedAt;
  final Value<DateTime?> updatedAt;
  final Value<DateTime?> completedAt;
  final Value<String?> contentUri;
  final Value<String?> etag;
  final Value<String?> md5Checksum;
  final Value<String?> checked;
  final Value<int> rowid;
  const DownloadsCompanion({
    this.videoId = const Value.absent(),
    this.titleId = const Value.absent(),
    this.season = const Value.absent(),
    this.episode = const Value.absent(),
    this.episodeLast = const Value.absent(),
    this.finale = const Value.absent(),
    this.titleEn = const Value.absent(),
    this.titleAr = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.year = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.quality = const Value.absent(),
    this.baseDirectory = const Value.absent(),
    this.directory = const Value.absent(),
    this.fileName = const Value.absent(),
    this.subtitles = const Value.absent(),
    this.totalBytes = const Value.absent(),
    this.downloadedBytes = const Value.absent(),
    this.status = const Value.absent(),
    this.pausedByUser = const Value.absent(),
    this.startedOver = const Value.absent(),
    this.problem = const Value.absent(),
    this.problemDetail = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.contentUri = const Value.absent(),
    this.etag = const Value.absent(),
    this.md5Checksum = const Value.absent(),
    this.checked = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DownloadsCompanion.insert({
    required String videoId,
    required String titleId,
    this.season = const Value.absent(),
    this.episode = const Value.absent(),
    this.episodeLast = const Value.absent(),
    this.finale = const Value.absent(),
    this.titleEn = const Value.absent(),
    this.titleAr = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.year = const Value.absent(),
    this.durationMs = const Value.absent(),
    required String quality,
    required String baseDirectory,
    required String directory,
    required String fileName,
    this.subtitles = const Value.absent(),
    this.totalBytes = const Value.absent(),
    this.downloadedBytes = const Value.absent(),
    required String status,
    this.pausedByUser = const Value.absent(),
    this.startedOver = const Value.absent(),
    this.problem = const Value.absent(),
    this.problemDetail = const Value.absent(),
    required DateTime addedAt,
    this.updatedAt = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.contentUri = const Value.absent(),
    this.etag = const Value.absent(),
    this.md5Checksum = const Value.absent(),
    this.checked = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : videoId = Value(videoId),
       titleId = Value(titleId),
       quality = Value(quality),
       baseDirectory = Value(baseDirectory),
       directory = Value(directory),
       fileName = Value(fileName),
       status = Value(status),
       addedAt = Value(addedAt);
  static Insertable<DownloadRow> custom({
    Expression<String>? videoId,
    Expression<String>? titleId,
    Expression<int>? season,
    Expression<int>? episode,
    Expression<int>? episodeLast,
    Expression<bool>? finale,
    Expression<String>? titleEn,
    Expression<String>? titleAr,
    Expression<String>? posterUrl,
    Expression<String>? kind,
    Expression<int>? year,
    Expression<int>? durationMs,
    Expression<String>? quality,
    Expression<String>? baseDirectory,
    Expression<String>? directory,
    Expression<String>? fileName,
    Expression<String>? subtitles,
    Expression<int>? totalBytes,
    Expression<int>? downloadedBytes,
    Expression<String>? status,
    Expression<bool>? pausedByUser,
    Expression<bool>? startedOver,
    Expression<String>? problem,
    Expression<String>? problemDetail,
    Expression<DateTime>? addedAt,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? completedAt,
    Expression<String>? contentUri,
    Expression<String>? etag,
    Expression<String>? md5Checksum,
    Expression<String>? checked,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (videoId != null) 'video_id': videoId,
      if (titleId != null) 'title_id': titleId,
      if (season != null) 'season': season,
      if (episode != null) 'episode': episode,
      if (episodeLast != null) 'episode_last': episodeLast,
      if (finale != null) 'finale': finale,
      if (titleEn != null) 'title_en': titleEn,
      if (titleAr != null) 'title_ar': titleAr,
      if (posterUrl != null) 'poster_url': posterUrl,
      if (kind != null) 'kind': kind,
      if (year != null) 'year': year,
      if (durationMs != null) 'duration_ms': durationMs,
      if (quality != null) 'quality': quality,
      if (baseDirectory != null) 'base_directory': baseDirectory,
      if (directory != null) 'directory': directory,
      if (fileName != null) 'file_name': fileName,
      if (subtitles != null) 'subtitles': subtitles,
      if (totalBytes != null) 'total_bytes': totalBytes,
      if (downloadedBytes != null) 'downloaded_bytes': downloadedBytes,
      if (status != null) 'status': status,
      if (pausedByUser != null) 'paused_by_user': pausedByUser,
      if (startedOver != null) 'started_over': startedOver,
      if (problem != null) 'problem': problem,
      if (problemDetail != null) 'problem_detail': problemDetail,
      if (addedAt != null) 'added_at': addedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (completedAt != null) 'completed_at': completedAt,
      if (contentUri != null) 'content_uri': contentUri,
      if (etag != null) 'etag': etag,
      if (md5Checksum != null) 'md5_checksum': md5Checksum,
      if (checked != null) 'checked': checked,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DownloadsCompanion copyWith({
    Value<String>? videoId,
    Value<String>? titleId,
    Value<int?>? season,
    Value<int?>? episode,
    Value<int?>? episodeLast,
    Value<bool>? finale,
    Value<String?>? titleEn,
    Value<String?>? titleAr,
    Value<String?>? posterUrl,
    Value<String?>? kind,
    Value<int?>? year,
    Value<int?>? durationMs,
    Value<String>? quality,
    Value<String>? baseDirectory,
    Value<String>? directory,
    Value<String>? fileName,
    Value<String>? subtitles,
    Value<int?>? totalBytes,
    Value<int>? downloadedBytes,
    Value<String>? status,
    Value<bool>? pausedByUser,
    Value<bool>? startedOver,
    Value<String?>? problem,
    Value<String?>? problemDetail,
    Value<DateTime>? addedAt,
    Value<DateTime?>? updatedAt,
    Value<DateTime?>? completedAt,
    Value<String?>? contentUri,
    Value<String?>? etag,
    Value<String?>? md5Checksum,
    Value<String?>? checked,
    Value<int>? rowid,
  }) {
    return DownloadsCompanion(
      videoId: videoId ?? this.videoId,
      titleId: titleId ?? this.titleId,
      season: season ?? this.season,
      episode: episode ?? this.episode,
      episodeLast: episodeLast ?? this.episodeLast,
      finale: finale ?? this.finale,
      titleEn: titleEn ?? this.titleEn,
      titleAr: titleAr ?? this.titleAr,
      posterUrl: posterUrl ?? this.posterUrl,
      kind: kind ?? this.kind,
      year: year ?? this.year,
      durationMs: durationMs ?? this.durationMs,
      quality: quality ?? this.quality,
      baseDirectory: baseDirectory ?? this.baseDirectory,
      directory: directory ?? this.directory,
      fileName: fileName ?? this.fileName,
      subtitles: subtitles ?? this.subtitles,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      status: status ?? this.status,
      pausedByUser: pausedByUser ?? this.pausedByUser,
      startedOver: startedOver ?? this.startedOver,
      problem: problem ?? this.problem,
      problemDetail: problemDetail ?? this.problemDetail,
      addedAt: addedAt ?? this.addedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: completedAt ?? this.completedAt,
      contentUri: contentUri ?? this.contentUri,
      etag: etag ?? this.etag,
      md5Checksum: md5Checksum ?? this.md5Checksum,
      checked: checked ?? this.checked,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (videoId.present) {
      map['video_id'] = Variable<String>(videoId.value);
    }
    if (titleId.present) {
      map['title_id'] = Variable<String>(titleId.value);
    }
    if (season.present) {
      map['season'] = Variable<int>(season.value);
    }
    if (episode.present) {
      map['episode'] = Variable<int>(episode.value);
    }
    if (episodeLast.present) {
      map['episode_last'] = Variable<int>(episodeLast.value);
    }
    if (finale.present) {
      map['finale'] = Variable<bool>(finale.value);
    }
    if (titleEn.present) {
      map['title_en'] = Variable<String>(titleEn.value);
    }
    if (titleAr.present) {
      map['title_ar'] = Variable<String>(titleAr.value);
    }
    if (posterUrl.present) {
      map['poster_url'] = Variable<String>(posterUrl.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (year.present) {
      map['year'] = Variable<int>(year.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (quality.present) {
      map['quality'] = Variable<String>(quality.value);
    }
    if (baseDirectory.present) {
      map['base_directory'] = Variable<String>(baseDirectory.value);
    }
    if (directory.present) {
      map['directory'] = Variable<String>(directory.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (subtitles.present) {
      map['subtitles'] = Variable<String>(subtitles.value);
    }
    if (totalBytes.present) {
      map['total_bytes'] = Variable<int>(totalBytes.value);
    }
    if (downloadedBytes.present) {
      map['downloaded_bytes'] = Variable<int>(downloadedBytes.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (pausedByUser.present) {
      map['paused_by_user'] = Variable<bool>(pausedByUser.value);
    }
    if (startedOver.present) {
      map['started_over'] = Variable<bool>(startedOver.value);
    }
    if (problem.present) {
      map['problem'] = Variable<String>(problem.value);
    }
    if (problemDetail.present) {
      map['problem_detail'] = Variable<String>(problemDetail.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<DateTime>(completedAt.value);
    }
    if (contentUri.present) {
      map['content_uri'] = Variable<String>(contentUri.value);
    }
    if (etag.present) {
      map['etag'] = Variable<String>(etag.value);
    }
    if (md5Checksum.present) {
      map['md5_checksum'] = Variable<String>(md5Checksum.value);
    }
    if (checked.present) {
      map['checked'] = Variable<String>(checked.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DownloadsCompanion(')
          ..write('videoId: $videoId, ')
          ..write('titleId: $titleId, ')
          ..write('season: $season, ')
          ..write('episode: $episode, ')
          ..write('episodeLast: $episodeLast, ')
          ..write('finale: $finale, ')
          ..write('titleEn: $titleEn, ')
          ..write('titleAr: $titleAr, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('kind: $kind, ')
          ..write('year: $year, ')
          ..write('durationMs: $durationMs, ')
          ..write('quality: $quality, ')
          ..write('baseDirectory: $baseDirectory, ')
          ..write('directory: $directory, ')
          ..write('fileName: $fileName, ')
          ..write('subtitles: $subtitles, ')
          ..write('totalBytes: $totalBytes, ')
          ..write('downloadedBytes: $downloadedBytes, ')
          ..write('status: $status, ')
          ..write('pausedByUser: $pausedByUser, ')
          ..write('startedOver: $startedOver, ')
          ..write('problem: $problem, ')
          ..write('problemDetail: $problemDetail, ')
          ..write('addedAt: $addedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('completedAt: $completedAt, ')
          ..write('contentUri: $contentUri, ')
          ..write('etag: $etag, ')
          ..write('md5Checksum: $md5Checksum, ')
          ..write('checked: $checked, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SeriesChecksTable extends SeriesChecks
    with TableInfo<$SeriesChecksTable, SeriesCheckRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SeriesChecksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _seriesIdMeta = const VerificationMeta(
    'seriesId',
  );
  @override
  late final GeneratedColumn<String> seriesId = GeneratedColumn<String>(
    'series_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _knownMeta = const VerificationMeta('known');
  @override
  late final GeneratedColumn<String> known = GeneratedColumn<String>(
    'known',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _freshMeta = const VerificationMeta('fresh');
  @override
  late final GeneratedColumn<String> fresh = GeneratedColumn<String>(
    'fresh',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _foundAtMeta = const VerificationMeta(
    'foundAt',
  );
  @override
  late final GeneratedColumn<DateTime> foundAt = GeneratedColumn<DateTime>(
    'found_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    seriesId,
    known,
    fresh,
    checkedAt,
    foundAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'series_checks';
  @override
  VerificationContext validateIntegrity(
    Insertable<SeriesCheckRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('series_id')) {
      context.handle(
        _seriesIdMeta,
        seriesId.isAcceptableOrUnknown(data['series_id']!, _seriesIdMeta),
      );
    } else if (isInserting) {
      context.missing(_seriesIdMeta);
    }
    if (data.containsKey('known')) {
      context.handle(
        _knownMeta,
        known.isAcceptableOrUnknown(data['known']!, _knownMeta),
      );
    } else if (isInserting) {
      context.missing(_knownMeta);
    }
    if (data.containsKey('fresh')) {
      context.handle(
        _freshMeta,
        fresh.isAcceptableOrUnknown(data['fresh']!, _freshMeta),
      );
    } else if (isInserting) {
      context.missing(_freshMeta);
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    if (data.containsKey('found_at')) {
      context.handle(
        _foundAtMeta,
        foundAt.isAcceptableOrUnknown(data['found_at']!, _foundAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {seriesId};
  @override
  SeriesCheckRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SeriesCheckRow(
      seriesId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}series_id'],
      )!,
      known: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}known'],
      )!,
      fresh: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fresh'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
      foundAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}found_at'],
      ),
    );
  }

  @override
  $SeriesChecksTable createAlias(String alias) {
    return $SeriesChecksTable(attachedDatabase, alias);
  }
}

class SeriesCheckRow extends DataClass implements Insertable<SeriesCheckRow> {
  final String seriesId;

  /// JSON `[[season, episode], …]`.
  final String known;

  /// The new ones among them, same format.
  final String fresh;
  final DateTime checkedAt;
  final DateTime? foundAt;
  const SeriesCheckRow({
    required this.seriesId,
    required this.known,
    required this.fresh,
    required this.checkedAt,
    this.foundAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['series_id'] = Variable<String>(seriesId);
    map['known'] = Variable<String>(known);
    map['fresh'] = Variable<String>(fresh);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    if (!nullToAbsent || foundAt != null) {
      map['found_at'] = Variable<DateTime>(foundAt);
    }
    return map;
  }

  SeriesChecksCompanion toCompanion(bool nullToAbsent) {
    return SeriesChecksCompanion(
      seriesId: Value(seriesId),
      known: Value(known),
      fresh: Value(fresh),
      checkedAt: Value(checkedAt),
      foundAt: foundAt == null && nullToAbsent
          ? const Value.absent()
          : Value(foundAt),
    );
  }

  factory SeriesCheckRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SeriesCheckRow(
      seriesId: serializer.fromJson<String>(json['seriesId']),
      known: serializer.fromJson<String>(json['known']),
      fresh: serializer.fromJson<String>(json['fresh']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
      foundAt: serializer.fromJson<DateTime?>(json['foundAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'seriesId': serializer.toJson<String>(seriesId),
      'known': serializer.toJson<String>(known),
      'fresh': serializer.toJson<String>(fresh),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
      'foundAt': serializer.toJson<DateTime?>(foundAt),
    };
  }

  SeriesCheckRow copyWith({
    String? seriesId,
    String? known,
    String? fresh,
    DateTime? checkedAt,
    Value<DateTime?> foundAt = const Value.absent(),
  }) => SeriesCheckRow(
    seriesId: seriesId ?? this.seriesId,
    known: known ?? this.known,
    fresh: fresh ?? this.fresh,
    checkedAt: checkedAt ?? this.checkedAt,
    foundAt: foundAt.present ? foundAt.value : this.foundAt,
  );
  SeriesCheckRow copyWithCompanion(SeriesChecksCompanion data) {
    return SeriesCheckRow(
      seriesId: data.seriesId.present ? data.seriesId.value : this.seriesId,
      known: data.known.present ? data.known.value : this.known,
      fresh: data.fresh.present ? data.fresh.value : this.fresh,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
      foundAt: data.foundAt.present ? data.foundAt.value : this.foundAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SeriesCheckRow(')
          ..write('seriesId: $seriesId, ')
          ..write('known: $known, ')
          ..write('fresh: $fresh, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('foundAt: $foundAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(seriesId, known, fresh, checkedAt, foundAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SeriesCheckRow &&
          other.seriesId == this.seriesId &&
          other.known == this.known &&
          other.fresh == this.fresh &&
          other.checkedAt == this.checkedAt &&
          other.foundAt == this.foundAt);
}

class SeriesChecksCompanion extends UpdateCompanion<SeriesCheckRow> {
  final Value<String> seriesId;
  final Value<String> known;
  final Value<String> fresh;
  final Value<DateTime> checkedAt;
  final Value<DateTime?> foundAt;
  final Value<int> rowid;
  const SeriesChecksCompanion({
    this.seriesId = const Value.absent(),
    this.known = const Value.absent(),
    this.fresh = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.foundAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SeriesChecksCompanion.insert({
    required String seriesId,
    required String known,
    required String fresh,
    required DateTime checkedAt,
    this.foundAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : seriesId = Value(seriesId),
       known = Value(known),
       fresh = Value(fresh),
       checkedAt = Value(checkedAt);
  static Insertable<SeriesCheckRow> custom({
    Expression<String>? seriesId,
    Expression<String>? known,
    Expression<String>? fresh,
    Expression<DateTime>? checkedAt,
    Expression<DateTime>? foundAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (seriesId != null) 'series_id': seriesId,
      if (known != null) 'known': known,
      if (fresh != null) 'fresh': fresh,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (foundAt != null) 'found_at': foundAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SeriesChecksCompanion copyWith({
    Value<String>? seriesId,
    Value<String>? known,
    Value<String>? fresh,
    Value<DateTime>? checkedAt,
    Value<DateTime?>? foundAt,
    Value<int>? rowid,
  }) {
    return SeriesChecksCompanion(
      seriesId: seriesId ?? this.seriesId,
      known: known ?? this.known,
      fresh: fresh ?? this.fresh,
      checkedAt: checkedAt ?? this.checkedAt,
      foundAt: foundAt ?? this.foundAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (seriesId.present) {
      map['series_id'] = Variable<String>(seriesId.value);
    }
    if (known.present) {
      map['known'] = Variable<String>(known.value);
    }
    if (fresh.present) {
      map['fresh'] = Variable<String>(fresh.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (foundAt.present) {
      map['found_at'] = Variable<DateTime>(foundAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SeriesChecksCompanion(')
          ..write('seriesId: $seriesId, ')
          ..write('known: $known, ')
          ..write('fresh: $fresh, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('foundAt: $foundAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SubtitleChoicesTable extends SubtitleChoices
    with TableInfo<$SubtitleChoicesTable, SubtitleChoiceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SubtitleChoicesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _titleIdMeta = const VerificationMeta(
    'titleId',
  );
  @override
  late final GeneratedColumn<String> titleId = GeneratedColumn<String>(
    'title_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _trackMeta = const VerificationMeta('track');
  @override
  late final GeneratedColumn<String> track = GeneratedColumn<String>(
    'track',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _directionsMeta = const VerificationMeta(
    'directions',
  );
  @override
  late final GeneratedColumn<String> directions = GeneratedColumn<String>(
    'directions',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  @override
  List<GeneratedColumn> get $columns => [titleId, track, directions];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'subtitle_choices';
  @override
  VerificationContext validateIntegrity(
    Insertable<SubtitleChoiceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('title_id')) {
      context.handle(
        _titleIdMeta,
        titleId.isAcceptableOrUnknown(data['title_id']!, _titleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_titleIdMeta);
    }
    if (data.containsKey('track')) {
      context.handle(
        _trackMeta,
        track.isAcceptableOrUnknown(data['track']!, _trackMeta),
      );
    }
    if (data.containsKey('directions')) {
      context.handle(
        _directionsMeta,
        directions.isAcceptableOrUnknown(data['directions']!, _directionsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {titleId};
  @override
  SubtitleChoiceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SubtitleChoiceRow(
      titleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_id'],
      )!,
      track: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track'],
      ),
      directions: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}directions'],
      )!,
    );
  }

  @override
  $SubtitleChoicesTable createAlias(String alias) {
    return $SubtitleChoicesTable(attachedDatabase, alias);
  }
}

class SubtitleChoiceRow extends DataClass
    implements Insertable<SubtitleChoiceRow> {
  /// The movie, or the series.
  final String titleId;

  /// The kind of track (`SubtitleOption.key`); null when only a direction
  /// was picked.
  final String? track;

  /// Language code → `rtl` or `ltr`, as JSON.
  final String directions;
  const SubtitleChoiceRow({
    required this.titleId,
    this.track,
    required this.directions,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['title_id'] = Variable<String>(titleId);
    if (!nullToAbsent || track != null) {
      map['track'] = Variable<String>(track);
    }
    map['directions'] = Variable<String>(directions);
    return map;
  }

  SubtitleChoicesCompanion toCompanion(bool nullToAbsent) {
    return SubtitleChoicesCompanion(
      titleId: Value(titleId),
      track: track == null && nullToAbsent
          ? const Value.absent()
          : Value(track),
      directions: Value(directions),
    );
  }

  factory SubtitleChoiceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SubtitleChoiceRow(
      titleId: serializer.fromJson<String>(json['titleId']),
      track: serializer.fromJson<String?>(json['track']),
      directions: serializer.fromJson<String>(json['directions']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'titleId': serializer.toJson<String>(titleId),
      'track': serializer.toJson<String?>(track),
      'directions': serializer.toJson<String>(directions),
    };
  }

  SubtitleChoiceRow copyWith({
    String? titleId,
    Value<String?> track = const Value.absent(),
    String? directions,
  }) => SubtitleChoiceRow(
    titleId: titleId ?? this.titleId,
    track: track.present ? track.value : this.track,
    directions: directions ?? this.directions,
  );
  SubtitleChoiceRow copyWithCompanion(SubtitleChoicesCompanion data) {
    return SubtitleChoiceRow(
      titleId: data.titleId.present ? data.titleId.value : this.titleId,
      track: data.track.present ? data.track.value : this.track,
      directions: data.directions.present
          ? data.directions.value
          : this.directions,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SubtitleChoiceRow(')
          ..write('titleId: $titleId, ')
          ..write('track: $track, ')
          ..write('directions: $directions')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(titleId, track, directions);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SubtitleChoiceRow &&
          other.titleId == this.titleId &&
          other.track == this.track &&
          other.directions == this.directions);
}

class SubtitleChoicesCompanion extends UpdateCompanion<SubtitleChoiceRow> {
  final Value<String> titleId;
  final Value<String?> track;
  final Value<String> directions;
  final Value<int> rowid;
  const SubtitleChoicesCompanion({
    this.titleId = const Value.absent(),
    this.track = const Value.absent(),
    this.directions = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SubtitleChoicesCompanion.insert({
    required String titleId,
    this.track = const Value.absent(),
    this.directions = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : titleId = Value(titleId);
  static Insertable<SubtitleChoiceRow> custom({
    Expression<String>? titleId,
    Expression<String>? track,
    Expression<String>? directions,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (titleId != null) 'title_id': titleId,
      if (track != null) 'track': track,
      if (directions != null) 'directions': directions,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SubtitleChoicesCompanion copyWith({
    Value<String>? titleId,
    Value<String?>? track,
    Value<String>? directions,
    Value<int>? rowid,
  }) {
    return SubtitleChoicesCompanion(
      titleId: titleId ?? this.titleId,
      track: track ?? this.track,
      directions: directions ?? this.directions,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (titleId.present) {
      map['title_id'] = Variable<String>(titleId.value);
    }
    if (track.present) {
      map['track'] = Variable<String>(track.value);
    }
    if (directions.present) {
      map['directions'] = Variable<String>(directions.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SubtitleChoicesCompanion(')
          ..write('titleId: $titleId, ')
          ..write('track: $track, ')
          ..write('directions: $directions, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SubtitleDelaysTable extends SubtitleDelays
    with TableInfo<$SubtitleDelaysTable, SubtitleDelayRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SubtitleDelaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _videoIdMeta = const VerificationMeta(
    'videoId',
  );
  @override
  late final GeneratedColumn<String> videoId = GeneratedColumn<String>(
    'video_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _trackMeta = const VerificationMeta('track');
  @override
  late final GeneratedColumn<String> track = GeneratedColumn<String>(
    'track',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _delayMsMeta = const VerificationMeta(
    'delayMs',
  );
  @override
  late final GeneratedColumn<int> delayMs = GeneratedColumn<int>(
    'delay_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [videoId, track, delayMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'subtitle_delays';
  @override
  VerificationContext validateIntegrity(
    Insertable<SubtitleDelayRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('video_id')) {
      context.handle(
        _videoIdMeta,
        videoId.isAcceptableOrUnknown(data['video_id']!, _videoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_videoIdMeta);
    }
    if (data.containsKey('track')) {
      context.handle(
        _trackMeta,
        track.isAcceptableOrUnknown(data['track']!, _trackMeta),
      );
    } else if (isInserting) {
      context.missing(_trackMeta);
    }
    if (data.containsKey('delay_ms')) {
      context.handle(
        _delayMsMeta,
        delayMs.isAcceptableOrUnknown(data['delay_ms']!, _delayMsMeta),
      );
    } else if (isInserting) {
      context.missing(_delayMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {videoId, track};
  @override
  SubtitleDelayRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SubtitleDelayRow(
      videoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}video_id'],
      )!,
      track: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track'],
      )!,
      delayMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}delay_ms'],
      )!,
    );
  }

  @override
  $SubtitleDelaysTable createAlias(String alias) {
    return $SubtitleDelaysTable(attachedDatabase, alias);
  }
}

class SubtitleDelayRow extends DataClass
    implements Insertable<SubtitleDelayRow> {
  /// The movie or episode.
  final String videoId;

  /// The kind of track (`SubtitleOption.key`).
  final String track;
  final int delayMs;
  const SubtitleDelayRow({
    required this.videoId,
    required this.track,
    required this.delayMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['video_id'] = Variable<String>(videoId);
    map['track'] = Variable<String>(track);
    map['delay_ms'] = Variable<int>(delayMs);
    return map;
  }

  SubtitleDelaysCompanion toCompanion(bool nullToAbsent) {
    return SubtitleDelaysCompanion(
      videoId: Value(videoId),
      track: Value(track),
      delayMs: Value(delayMs),
    );
  }

  factory SubtitleDelayRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SubtitleDelayRow(
      videoId: serializer.fromJson<String>(json['videoId']),
      track: serializer.fromJson<String>(json['track']),
      delayMs: serializer.fromJson<int>(json['delayMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'videoId': serializer.toJson<String>(videoId),
      'track': serializer.toJson<String>(track),
      'delayMs': serializer.toJson<int>(delayMs),
    };
  }

  SubtitleDelayRow copyWith({String? videoId, String? track, int? delayMs}) =>
      SubtitleDelayRow(
        videoId: videoId ?? this.videoId,
        track: track ?? this.track,
        delayMs: delayMs ?? this.delayMs,
      );
  SubtitleDelayRow copyWithCompanion(SubtitleDelaysCompanion data) {
    return SubtitleDelayRow(
      videoId: data.videoId.present ? data.videoId.value : this.videoId,
      track: data.track.present ? data.track.value : this.track,
      delayMs: data.delayMs.present ? data.delayMs.value : this.delayMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SubtitleDelayRow(')
          ..write('videoId: $videoId, ')
          ..write('track: $track, ')
          ..write('delayMs: $delayMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(videoId, track, delayMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SubtitleDelayRow &&
          other.videoId == this.videoId &&
          other.track == this.track &&
          other.delayMs == this.delayMs);
}

class SubtitleDelaysCompanion extends UpdateCompanion<SubtitleDelayRow> {
  final Value<String> videoId;
  final Value<String> track;
  final Value<int> delayMs;
  final Value<int> rowid;
  const SubtitleDelaysCompanion({
    this.videoId = const Value.absent(),
    this.track = const Value.absent(),
    this.delayMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SubtitleDelaysCompanion.insert({
    required String videoId,
    required String track,
    required int delayMs,
    this.rowid = const Value.absent(),
  }) : videoId = Value(videoId),
       track = Value(track),
       delayMs = Value(delayMs);
  static Insertable<SubtitleDelayRow> custom({
    Expression<String>? videoId,
    Expression<String>? track,
    Expression<int>? delayMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (videoId != null) 'video_id': videoId,
      if (track != null) 'track': track,
      if (delayMs != null) 'delay_ms': delayMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SubtitleDelaysCompanion copyWith({
    Value<String>? videoId,
    Value<String>? track,
    Value<int>? delayMs,
    Value<int>? rowid,
  }) {
    return SubtitleDelaysCompanion(
      videoId: videoId ?? this.videoId,
      track: track ?? this.track,
      delayMs: delayMs ?? this.delayMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (videoId.present) {
      map['video_id'] = Variable<String>(videoId.value);
    }
    if (track.present) {
      map['track'] = Variable<String>(track.value);
    }
    if (delayMs.present) {
      map['delay_ms'] = Variable<int>(delayMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SubtitleDelaysCompanion(')
          ..write('videoId: $videoId, ')
          ..write('track: $track, ')
          ..write('delayMs: $delayMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $WatchHistoryTable watchHistory = $WatchHistoryTable(this);
  late final $FavoritesTable favorites = $FavoritesTable(this);
  late final $ContinueHiddenTable continueHidden = $ContinueHiddenTable(this);
  late final $DownloadsTable downloads = $DownloadsTable(this);
  late final $SeriesChecksTable seriesChecks = $SeriesChecksTable(this);
  late final $SubtitleChoicesTable subtitleChoices = $SubtitleChoicesTable(
    this,
  );
  late final $SubtitleDelaysTable subtitleDelays = $SubtitleDelaysTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    watchHistory,
    favorites,
    continueHidden,
    downloads,
    seriesChecks,
    subtitleChoices,
    subtitleDelays,
  ];
}

typedef $$WatchHistoryTableCreateCompanionBuilder =
    WatchHistoryCompanion Function({
      required String videoId,
      Value<String?> seriesId,
      Value<int?> season,
      Value<int?> episode,
      required int positionMs,
      required int durationMs,
      required bool finished,
      required DateTime updatedAt,
      Value<String?> titleEn,
      Value<String?> titleAr,
      Value<String?> posterUrl,
      Value<String?> kind,
      Value<int> rowid,
    });
typedef $$WatchHistoryTableUpdateCompanionBuilder =
    WatchHistoryCompanion Function({
      Value<String> videoId,
      Value<String?> seriesId,
      Value<int?> season,
      Value<int?> episode,
      Value<int> positionMs,
      Value<int> durationMs,
      Value<bool> finished,
      Value<DateTime> updatedAt,
      Value<String?> titleEn,
      Value<String?> titleAr,
      Value<String?> posterUrl,
      Value<String?> kind,
      Value<int> rowid,
    });

class $$WatchHistoryTableFilterComposer
    extends Composer<_$AppDatabase, $WatchHistoryTable> {
  $$WatchHistoryTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get seriesId => $composableBuilder(
    column: $table.seriesId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get season => $composableBuilder(
    column: $table.season,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get episode => $composableBuilder(
    column: $table.episode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleEn => $composableBuilder(
    column: $table.titleEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleAr => $composableBuilder(
    column: $table.titleAr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WatchHistoryTableOrderingComposer
    extends Composer<_$AppDatabase, $WatchHistoryTable> {
  $$WatchHistoryTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get seriesId => $composableBuilder(
    column: $table.seriesId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get season => $composableBuilder(
    column: $table.season,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get episode => $composableBuilder(
    column: $table.episode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleEn => $composableBuilder(
    column: $table.titleEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleAr => $composableBuilder(
    column: $table.titleAr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WatchHistoryTableAnnotationComposer
    extends Composer<_$AppDatabase, $WatchHistoryTable> {
  $$WatchHistoryTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get videoId =>
      $composableBuilder(column: $table.videoId, builder: (column) => column);

  GeneratedColumn<String> get seriesId =>
      $composableBuilder(column: $table.seriesId, builder: (column) => column);

  GeneratedColumn<int> get season =>
      $composableBuilder(column: $table.season, builder: (column) => column);

  GeneratedColumn<int> get episode =>
      $composableBuilder(column: $table.episode, builder: (column) => column);

  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get finished =>
      $composableBuilder(column: $table.finished, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get titleEn =>
      $composableBuilder(column: $table.titleEn, builder: (column) => column);

  GeneratedColumn<String> get titleAr =>
      $composableBuilder(column: $table.titleAr, builder: (column) => column);

  GeneratedColumn<String> get posterUrl =>
      $composableBuilder(column: $table.posterUrl, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);
}

class $$WatchHistoryTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WatchHistoryTable,
          WatchHistoryData,
          $$WatchHistoryTableFilterComposer,
          $$WatchHistoryTableOrderingComposer,
          $$WatchHistoryTableAnnotationComposer,
          $$WatchHistoryTableCreateCompanionBuilder,
          $$WatchHistoryTableUpdateCompanionBuilder,
          (
            WatchHistoryData,
            BaseReferences<_$AppDatabase, $WatchHistoryTable, WatchHistoryData>,
          ),
          WatchHistoryData,
          PrefetchHooks Function()
        > {
  $$WatchHistoryTableTableManager(_$AppDatabase db, $WatchHistoryTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WatchHistoryTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WatchHistoryTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WatchHistoryTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> videoId = const Value.absent(),
                Value<String?> seriesId = const Value.absent(),
                Value<int?> season = const Value.absent(),
                Value<int?> episode = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<String?> titleEn = const Value.absent(),
                Value<String?> titleAr = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WatchHistoryCompanion(
                videoId: videoId,
                seriesId: seriesId,
                season: season,
                episode: episode,
                positionMs: positionMs,
                durationMs: durationMs,
                finished: finished,
                updatedAt: updatedAt,
                titleEn: titleEn,
                titleAr: titleAr,
                posterUrl: posterUrl,
                kind: kind,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String videoId,
                Value<String?> seriesId = const Value.absent(),
                Value<int?> season = const Value.absent(),
                Value<int?> episode = const Value.absent(),
                required int positionMs,
                required int durationMs,
                required bool finished,
                required DateTime updatedAt,
                Value<String?> titleEn = const Value.absent(),
                Value<String?> titleAr = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WatchHistoryCompanion.insert(
                videoId: videoId,
                seriesId: seriesId,
                season: season,
                episode: episode,
                positionMs: positionMs,
                durationMs: durationMs,
                finished: finished,
                updatedAt: updatedAt,
                titleEn: titleEn,
                titleAr: titleAr,
                posterUrl: posterUrl,
                kind: kind,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WatchHistoryTable, WatchHistoryData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WatchHistoryTable,
                    WatchHistoryData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WatchHistoryTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WatchHistoryTable,
      WatchHistoryData,
      $$WatchHistoryTableFilterComposer,
      $$WatchHistoryTableOrderingComposer,
      $$WatchHistoryTableAnnotationComposer,
      $$WatchHistoryTableCreateCompanionBuilder,
      $$WatchHistoryTableUpdateCompanionBuilder,
      (
        WatchHistoryData,
        BaseReferences<_$AppDatabase, $WatchHistoryTable, WatchHistoryData>,
      ),
      WatchHistoryData,
      PrefetchHooks Function()
    >;
typedef $$FavoritesTableCreateCompanionBuilder = FavoritesCompanion Function({
  required String titleId,
  Value<String?> titleEn,
  Value<String?> titleAr,
  Value<String?> posterUrl,
  Value<String?> kind,
  Value<int?> year,
  Value<String?> genreEn,
  Value<String?> genreAr,
  required DateTime addedAt,
  Value<int> rowid,
});
typedef $$FavoritesTableUpdateCompanionBuilder = FavoritesCompanion Function({
  Value<String> titleId,
  Value<String?> titleEn,
  Value<String?> titleAr,
  Value<String?> posterUrl,
  Value<String?> kind,
  Value<int?> year,
  Value<String?> genreEn,
  Value<String?> genreAr,
  Value<DateTime> addedAt,
  Value<int> rowid,
});

class $$FavoritesTableFilterComposer
    extends Composer<_$AppDatabase, $FavoritesTable> {
  $$FavoritesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleEn => $composableBuilder(
    column: $table.titleEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleAr => $composableBuilder(
    column: $table.titleAr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get genreEn => $composableBuilder(
    column: $table.genreEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get genreAr => $composableBuilder(
    column: $table.genreAr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FavoritesTableOrderingComposer
    extends Composer<_$AppDatabase, $FavoritesTable> {
  $$FavoritesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleEn => $composableBuilder(
    column: $table.titleEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleAr => $composableBuilder(
    column: $table.titleAr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get genreEn => $composableBuilder(
    column: $table.genreEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get genreAr => $composableBuilder(
    column: $table.genreAr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FavoritesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FavoritesTable> {
  $$FavoritesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get titleId =>
      $composableBuilder(column: $table.titleId, builder: (column) => column);

  GeneratedColumn<String> get titleEn =>
      $composableBuilder(column: $table.titleEn, builder: (column) => column);

  GeneratedColumn<String> get titleAr =>
      $composableBuilder(column: $table.titleAr, builder: (column) => column);

  GeneratedColumn<String> get posterUrl =>
      $composableBuilder(column: $table.posterUrl, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get year =>
      $composableBuilder(column: $table.year, builder: (column) => column);

  GeneratedColumn<String> get genreEn =>
      $composableBuilder(column: $table.genreEn, builder: (column) => column);

  GeneratedColumn<String> get genreAr =>
      $composableBuilder(column: $table.genreAr, builder: (column) => column);

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);
}

class $$FavoritesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FavoritesTable,
          FavoriteRow,
          $$FavoritesTableFilterComposer,
          $$FavoritesTableOrderingComposer,
          $$FavoritesTableAnnotationComposer,
          $$FavoritesTableCreateCompanionBuilder,
          $$FavoritesTableUpdateCompanionBuilder,
          (
            FavoriteRow,
            BaseReferences<_$AppDatabase, $FavoritesTable, FavoriteRow>,
          ),
          FavoriteRow,
          PrefetchHooks Function()
        > {
  $$FavoritesTableTableManager(_$AppDatabase db, $FavoritesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FavoritesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FavoritesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FavoritesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> titleId = const Value.absent(),
                Value<String?> titleEn = const Value.absent(),
                Value<String?> titleAr = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<String?> genreEn = const Value.absent(),
                Value<String?> genreAr = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavoritesCompanion(
                titleId: titleId,
                titleEn: titleEn,
                titleAr: titleAr,
                posterUrl: posterUrl,
                kind: kind,
                year: year,
                genreEn: genreEn,
                genreAr: genreAr,
                addedAt: addedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String titleId,
                Value<String?> titleEn = const Value.absent(),
                Value<String?> titleAr = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<String?> genreEn = const Value.absent(),
                Value<String?> genreAr = const Value.absent(),
                required DateTime addedAt,
                Value<int> rowid = const Value.absent(),
              }) => FavoritesCompanion.insert(
                titleId: titleId,
                titleEn: titleEn,
                titleAr: titleAr,
                posterUrl: posterUrl,
                kind: kind,
                year: year,
                genreEn: genreEn,
                genreAr: genreAr,
                addedAt: addedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FavoritesTable, FavoriteRow>(table),
                  BaseReferences<_$AppDatabase, $FavoritesTable, FavoriteRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FavoritesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FavoritesTable,
      FavoriteRow,
      $$FavoritesTableFilterComposer,
      $$FavoritesTableOrderingComposer,
      $$FavoritesTableAnnotationComposer,
      $$FavoritesTableCreateCompanionBuilder,
      $$FavoritesTableUpdateCompanionBuilder,
      (
        FavoriteRow,
        BaseReferences<_$AppDatabase, $FavoritesTable, FavoriteRow>,
      ),
      FavoriteRow,
      PrefetchHooks Function()
    >;
typedef $$ContinueHiddenTableCreateCompanionBuilder =
    ContinueHiddenCompanion Function({
      required String titleId,
      required DateTime hiddenAt,
      Value<int> rowid,
    });
typedef $$ContinueHiddenTableUpdateCompanionBuilder =
    ContinueHiddenCompanion Function({
      Value<String> titleId,
      Value<DateTime> hiddenAt,
      Value<int> rowid,
    });

class $$ContinueHiddenTableFilterComposer
    extends Composer<_$AppDatabase, $ContinueHiddenTable> {
  $$ContinueHiddenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get hiddenAt => $composableBuilder(
    column: $table.hiddenAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ContinueHiddenTableOrderingComposer
    extends Composer<_$AppDatabase, $ContinueHiddenTable> {
  $$ContinueHiddenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get hiddenAt => $composableBuilder(
    column: $table.hiddenAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ContinueHiddenTableAnnotationComposer
    extends Composer<_$AppDatabase, $ContinueHiddenTable> {
  $$ContinueHiddenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get titleId =>
      $composableBuilder(column: $table.titleId, builder: (column) => column);

  GeneratedColumn<DateTime> get hiddenAt =>
      $composableBuilder(column: $table.hiddenAt, builder: (column) => column);
}

class $$ContinueHiddenTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ContinueHiddenTable,
          HiddenContinueRow,
          $$ContinueHiddenTableFilterComposer,
          $$ContinueHiddenTableOrderingComposer,
          $$ContinueHiddenTableAnnotationComposer,
          $$ContinueHiddenTableCreateCompanionBuilder,
          $$ContinueHiddenTableUpdateCompanionBuilder,
          (
            HiddenContinueRow,
            BaseReferences<
              _$AppDatabase,
              $ContinueHiddenTable,
              HiddenContinueRow
            >,
          ),
          HiddenContinueRow,
          PrefetchHooks Function()
        > {
  $$ContinueHiddenTableTableManager(
    _$AppDatabase db,
    $ContinueHiddenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ContinueHiddenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ContinueHiddenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ContinueHiddenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> titleId = const Value.absent(),
                Value<DateTime> hiddenAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ContinueHiddenCompanion(
                titleId: titleId,
                hiddenAt: hiddenAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String titleId,
                required DateTime hiddenAt,
                Value<int> rowid = const Value.absent(),
              }) => ContinueHiddenCompanion.insert(
                titleId: titleId,
                hiddenAt: hiddenAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ContinueHiddenTable, HiddenContinueRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ContinueHiddenTable,
                    HiddenContinueRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ContinueHiddenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ContinueHiddenTable,
      HiddenContinueRow,
      $$ContinueHiddenTableFilterComposer,
      $$ContinueHiddenTableOrderingComposer,
      $$ContinueHiddenTableAnnotationComposer,
      $$ContinueHiddenTableCreateCompanionBuilder,
      $$ContinueHiddenTableUpdateCompanionBuilder,
      (
        HiddenContinueRow,
        BaseReferences<_$AppDatabase, $ContinueHiddenTable, HiddenContinueRow>,
      ),
      HiddenContinueRow,
      PrefetchHooks Function()
    >;
typedef $$DownloadsTableCreateCompanionBuilder = DownloadsCompanion Function({
  required String videoId,
  required String titleId,
  Value<int?> season,
  Value<int?> episode,
  Value<int?> episodeLast,
  Value<bool> finale,
  Value<String?> titleEn,
  Value<String?> titleAr,
  Value<String?> posterUrl,
  Value<String?> kind,
  Value<int?> year,
  Value<int?> durationMs,
  required String quality,
  required String baseDirectory,
  required String directory,
  required String fileName,
  Value<String> subtitles,
  Value<int?> totalBytes,
  Value<int> downloadedBytes,
  required String status,
  Value<bool> pausedByUser,
  Value<bool> startedOver,
  Value<String?> problem,
  Value<String?> problemDetail,
  required DateTime addedAt,
  Value<DateTime?> updatedAt,
  Value<DateTime?> completedAt,
  Value<String?> contentUri,
  Value<String?> etag,
  Value<String?> md5Checksum,
  Value<String?> checked,
  Value<int> rowid,
});
typedef $$DownloadsTableUpdateCompanionBuilder = DownloadsCompanion Function({
  Value<String> videoId,
  Value<String> titleId,
  Value<int?> season,
  Value<int?> episode,
  Value<int?> episodeLast,
  Value<bool> finale,
  Value<String?> titleEn,
  Value<String?> titleAr,
  Value<String?> posterUrl,
  Value<String?> kind,
  Value<int?> year,
  Value<int?> durationMs,
  Value<String> quality,
  Value<String> baseDirectory,
  Value<String> directory,
  Value<String> fileName,
  Value<String> subtitles,
  Value<int?> totalBytes,
  Value<int> downloadedBytes,
  Value<String> status,
  Value<bool> pausedByUser,
  Value<bool> startedOver,
  Value<String?> problem,
  Value<String?> problemDetail,
  Value<DateTime> addedAt,
  Value<DateTime?> updatedAt,
  Value<DateTime?> completedAt,
  Value<String?> contentUri,
  Value<String?> etag,
  Value<String?> md5Checksum,
  Value<String?> checked,
  Value<int> rowid,
});

class $$DownloadsTableFilterComposer
    extends Composer<_$AppDatabase, $DownloadsTable> {
  $$DownloadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get season => $composableBuilder(
    column: $table.season,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get episode => $composableBuilder(
    column: $table.episode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get episodeLast => $composableBuilder(
    column: $table.episodeLast,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get finale => $composableBuilder(
    column: $table.finale,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleEn => $composableBuilder(
    column: $table.titleEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleAr => $composableBuilder(
    column: $table.titleAr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get quality => $composableBuilder(
    column: $table.quality,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get baseDirectory => $composableBuilder(
    column: $table.baseDirectory,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get directory => $composableBuilder(
    column: $table.directory,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subtitles => $composableBuilder(
    column: $table.subtitles,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get downloadedBytes => $composableBuilder(
    column: $table.downloadedBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pausedByUser => $composableBuilder(
    column: $table.pausedByUser,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get startedOver => $composableBuilder(
    column: $table.startedOver,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get problem => $composableBuilder(
    column: $table.problem,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get problemDetail => $composableBuilder(
    column: $table.problemDetail,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentUri => $composableBuilder(
    column: $table.contentUri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etag => $composableBuilder(
    column: $table.etag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get md5Checksum => $composableBuilder(
    column: $table.md5Checksum,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get checked => $composableBuilder(
    column: $table.checked,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DownloadsTableOrderingComposer
    extends Composer<_$AppDatabase, $DownloadsTable> {
  $$DownloadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get season => $composableBuilder(
    column: $table.season,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get episode => $composableBuilder(
    column: $table.episode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get episodeLast => $composableBuilder(
    column: $table.episodeLast,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get finale => $composableBuilder(
    column: $table.finale,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleEn => $composableBuilder(
    column: $table.titleEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleAr => $composableBuilder(
    column: $table.titleAr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get quality => $composableBuilder(
    column: $table.quality,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get baseDirectory => $composableBuilder(
    column: $table.baseDirectory,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get directory => $composableBuilder(
    column: $table.directory,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subtitles => $composableBuilder(
    column: $table.subtitles,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get downloadedBytes => $composableBuilder(
    column: $table.downloadedBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pausedByUser => $composableBuilder(
    column: $table.pausedByUser,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get startedOver => $composableBuilder(
    column: $table.startedOver,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get problem => $composableBuilder(
    column: $table.problem,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get problemDetail => $composableBuilder(
    column: $table.problemDetail,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentUri => $composableBuilder(
    column: $table.contentUri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etag => $composableBuilder(
    column: $table.etag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get md5Checksum => $composableBuilder(
    column: $table.md5Checksum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get checked => $composableBuilder(
    column: $table.checked,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DownloadsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DownloadsTable> {
  $$DownloadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get videoId =>
      $composableBuilder(column: $table.videoId, builder: (column) => column);

  GeneratedColumn<String> get titleId =>
      $composableBuilder(column: $table.titleId, builder: (column) => column);

  GeneratedColumn<int> get season =>
      $composableBuilder(column: $table.season, builder: (column) => column);

  GeneratedColumn<int> get episode =>
      $composableBuilder(column: $table.episode, builder: (column) => column);

  GeneratedColumn<int> get episodeLast => $composableBuilder(
    column: $table.episodeLast,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get finale =>
      $composableBuilder(column: $table.finale, builder: (column) => column);

  GeneratedColumn<String> get titleEn =>
      $composableBuilder(column: $table.titleEn, builder: (column) => column);

  GeneratedColumn<String> get titleAr =>
      $composableBuilder(column: $table.titleAr, builder: (column) => column);

  GeneratedColumn<String> get posterUrl =>
      $composableBuilder(column: $table.posterUrl, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get year =>
      $composableBuilder(column: $table.year, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get quality =>
      $composableBuilder(column: $table.quality, builder: (column) => column);

  GeneratedColumn<String> get baseDirectory => $composableBuilder(
    column: $table.baseDirectory,
    builder: (column) => column,
  );

  GeneratedColumn<String> get directory =>
      $composableBuilder(column: $table.directory, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<String> get subtitles =>
      $composableBuilder(column: $table.subtitles, builder: (column) => column);

  GeneratedColumn<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get downloadedBytes => $composableBuilder(
    column: $table.downloadedBytes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<bool> get pausedByUser => $composableBuilder(
    column: $table.pausedByUser,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get startedOver => $composableBuilder(
    column: $table.startedOver,
    builder: (column) => column,
  );

  GeneratedColumn<String> get problem =>
      $composableBuilder(column: $table.problem, builder: (column) => column);

  GeneratedColumn<String> get problemDetail => $composableBuilder(
    column: $table.problemDetail,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get contentUri => $composableBuilder(
    column: $table.contentUri,
    builder: (column) => column,
  );

  GeneratedColumn<String> get etag =>
      $composableBuilder(column: $table.etag, builder: (column) => column);

  GeneratedColumn<String> get md5Checksum => $composableBuilder(
    column: $table.md5Checksum,
    builder: (column) => column,
  );

  GeneratedColumn<String> get checked =>
      $composableBuilder(column: $table.checked, builder: (column) => column);
}

class $$DownloadsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DownloadsTable,
          DownloadRow,
          $$DownloadsTableFilterComposer,
          $$DownloadsTableOrderingComposer,
          $$DownloadsTableAnnotationComposer,
          $$DownloadsTableCreateCompanionBuilder,
          $$DownloadsTableUpdateCompanionBuilder,
          (
            DownloadRow,
            BaseReferences<_$AppDatabase, $DownloadsTable, DownloadRow>,
          ),
          DownloadRow,
          PrefetchHooks Function()
        > {
  $$DownloadsTableTableManager(_$AppDatabase db, $DownloadsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DownloadsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DownloadsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DownloadsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> videoId = const Value.absent(),
                Value<String> titleId = const Value.absent(),
                Value<int?> season = const Value.absent(),
                Value<int?> episode = const Value.absent(),
                Value<int?> episodeLast = const Value.absent(),
                Value<bool> finale = const Value.absent(),
                Value<String?> titleEn = const Value.absent(),
                Value<String?> titleAr = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<String> quality = const Value.absent(),
                Value<String> baseDirectory = const Value.absent(),
                Value<String> directory = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<String> subtitles = const Value.absent(),
                Value<int?> totalBytes = const Value.absent(),
                Value<int> downloadedBytes = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<bool> pausedByUser = const Value.absent(),
                Value<bool> startedOver = const Value.absent(),
                Value<String?> problem = const Value.absent(),
                Value<String?> problemDetail = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<DateTime?> updatedAt = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
                Value<String?> contentUri = const Value.absent(),
                Value<String?> etag = const Value.absent(),
                Value<String?> md5Checksum = const Value.absent(),
                Value<String?> checked = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadsCompanion(
                videoId: videoId,
                titleId: titleId,
                season: season,
                episode: episode,
                episodeLast: episodeLast,
                finale: finale,
                titleEn: titleEn,
                titleAr: titleAr,
                posterUrl: posterUrl,
                kind: kind,
                year: year,
                durationMs: durationMs,
                quality: quality,
                baseDirectory: baseDirectory,
                directory: directory,
                fileName: fileName,
                subtitles: subtitles,
                totalBytes: totalBytes,
                downloadedBytes: downloadedBytes,
                status: status,
                pausedByUser: pausedByUser,
                startedOver: startedOver,
                problem: problem,
                problemDetail: problemDetail,
                addedAt: addedAt,
                updatedAt: updatedAt,
                completedAt: completedAt,
                contentUri: contentUri,
                etag: etag,
                md5Checksum: md5Checksum,
                checked: checked,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String videoId,
                required String titleId,
                Value<int?> season = const Value.absent(),
                Value<int?> episode = const Value.absent(),
                Value<int?> episodeLast = const Value.absent(),
                Value<bool> finale = const Value.absent(),
                Value<String?> titleEn = const Value.absent(),
                Value<String?> titleAr = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                required String quality,
                required String baseDirectory,
                required String directory,
                required String fileName,
                Value<String> subtitles = const Value.absent(),
                Value<int?> totalBytes = const Value.absent(),
                Value<int> downloadedBytes = const Value.absent(),
                required String status,
                Value<bool> pausedByUser = const Value.absent(),
                Value<bool> startedOver = const Value.absent(),
                Value<String?> problem = const Value.absent(),
                Value<String?> problemDetail = const Value.absent(),
                required DateTime addedAt,
                Value<DateTime?> updatedAt = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
                Value<String?> contentUri = const Value.absent(),
                Value<String?> etag = const Value.absent(),
                Value<String?> md5Checksum = const Value.absent(),
                Value<String?> checked = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadsCompanion.insert(
                videoId: videoId,
                titleId: titleId,
                season: season,
                episode: episode,
                episodeLast: episodeLast,
                finale: finale,
                titleEn: titleEn,
                titleAr: titleAr,
                posterUrl: posterUrl,
                kind: kind,
                year: year,
                durationMs: durationMs,
                quality: quality,
                baseDirectory: baseDirectory,
                directory: directory,
                fileName: fileName,
                subtitles: subtitles,
                totalBytes: totalBytes,
                downloadedBytes: downloadedBytes,
                status: status,
                pausedByUser: pausedByUser,
                startedOver: startedOver,
                problem: problem,
                problemDetail: problemDetail,
                addedAt: addedAt,
                updatedAt: updatedAt,
                completedAt: completedAt,
                contentUri: contentUri,
                etag: etag,
                md5Checksum: md5Checksum,
                checked: checked,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DownloadsTable, DownloadRow>(table),
                  BaseReferences<_$AppDatabase, $DownloadsTable, DownloadRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DownloadsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DownloadsTable,
      DownloadRow,
      $$DownloadsTableFilterComposer,
      $$DownloadsTableOrderingComposer,
      $$DownloadsTableAnnotationComposer,
      $$DownloadsTableCreateCompanionBuilder,
      $$DownloadsTableUpdateCompanionBuilder,
      (
        DownloadRow,
        BaseReferences<_$AppDatabase, $DownloadsTable, DownloadRow>,
      ),
      DownloadRow,
      PrefetchHooks Function()
    >;
typedef $$SeriesChecksTableCreateCompanionBuilder =
    SeriesChecksCompanion Function({
      required String seriesId,
      required String known,
      required String fresh,
      required DateTime checkedAt,
      Value<DateTime?> foundAt,
      Value<int> rowid,
    });
typedef $$SeriesChecksTableUpdateCompanionBuilder =
    SeriesChecksCompanion Function({
      Value<String> seriesId,
      Value<String> known,
      Value<String> fresh,
      Value<DateTime> checkedAt,
      Value<DateTime?> foundAt,
      Value<int> rowid,
    });

class $$SeriesChecksTableFilterComposer
    extends Composer<_$AppDatabase, $SeriesChecksTable> {
  $$SeriesChecksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get seriesId => $composableBuilder(
    column: $table.seriesId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get known => $composableBuilder(
    column: $table.known,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fresh => $composableBuilder(
    column: $table.fresh,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get foundAt => $composableBuilder(
    column: $table.foundAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SeriesChecksTableOrderingComposer
    extends Composer<_$AppDatabase, $SeriesChecksTable> {
  $$SeriesChecksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get seriesId => $composableBuilder(
    column: $table.seriesId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get known => $composableBuilder(
    column: $table.known,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fresh => $composableBuilder(
    column: $table.fresh,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get foundAt => $composableBuilder(
    column: $table.foundAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SeriesChecksTableAnnotationComposer
    extends Composer<_$AppDatabase, $SeriesChecksTable> {
  $$SeriesChecksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get seriesId =>
      $composableBuilder(column: $table.seriesId, builder: (column) => column);

  GeneratedColumn<String> get known =>
      $composableBuilder(column: $table.known, builder: (column) => column);

  GeneratedColumn<String> get fresh =>
      $composableBuilder(column: $table.fresh, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get foundAt =>
      $composableBuilder(column: $table.foundAt, builder: (column) => column);
}

class $$SeriesChecksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SeriesChecksTable,
          SeriesCheckRow,
          $$SeriesChecksTableFilterComposer,
          $$SeriesChecksTableOrderingComposer,
          $$SeriesChecksTableAnnotationComposer,
          $$SeriesChecksTableCreateCompanionBuilder,
          $$SeriesChecksTableUpdateCompanionBuilder,
          (
            SeriesCheckRow,
            BaseReferences<_$AppDatabase, $SeriesChecksTable, SeriesCheckRow>,
          ),
          SeriesCheckRow,
          PrefetchHooks Function()
        > {
  $$SeriesChecksTableTableManager(_$AppDatabase db, $SeriesChecksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SeriesChecksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SeriesChecksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SeriesChecksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> seriesId = const Value.absent(),
                Value<String> known = const Value.absent(),
                Value<String> fresh = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<DateTime?> foundAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SeriesChecksCompanion(
                seriesId: seriesId,
                known: known,
                fresh: fresh,
                checkedAt: checkedAt,
                foundAt: foundAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String seriesId,
                required String known,
                required String fresh,
                required DateTime checkedAt,
                Value<DateTime?> foundAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SeriesChecksCompanion.insert(
                seriesId: seriesId,
                known: known,
                fresh: fresh,
                checkedAt: checkedAt,
                foundAt: foundAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SeriesChecksTable, SeriesCheckRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SeriesChecksTable,
                    SeriesCheckRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SeriesChecksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SeriesChecksTable,
      SeriesCheckRow,
      $$SeriesChecksTableFilterComposer,
      $$SeriesChecksTableOrderingComposer,
      $$SeriesChecksTableAnnotationComposer,
      $$SeriesChecksTableCreateCompanionBuilder,
      $$SeriesChecksTableUpdateCompanionBuilder,
      (
        SeriesCheckRow,
        BaseReferences<_$AppDatabase, $SeriesChecksTable, SeriesCheckRow>,
      ),
      SeriesCheckRow,
      PrefetchHooks Function()
    >;
typedef $$SubtitleChoicesTableCreateCompanionBuilder =
    SubtitleChoicesCompanion Function({
      required String titleId,
      Value<String?> track,
      Value<String> directions,
      Value<int> rowid,
    });
typedef $$SubtitleChoicesTableUpdateCompanionBuilder =
    SubtitleChoicesCompanion Function({
      Value<String> titleId,
      Value<String?> track,
      Value<String> directions,
      Value<int> rowid,
    });

class $$SubtitleChoicesTableFilterComposer
    extends Composer<_$AppDatabase, $SubtitleChoicesTable> {
  $$SubtitleChoicesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get track => $composableBuilder(
    column: $table.track,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get directions => $composableBuilder(
    column: $table.directions,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SubtitleChoicesTableOrderingComposer
    extends Composer<_$AppDatabase, $SubtitleChoicesTable> {
  $$SubtitleChoicesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get titleId => $composableBuilder(
    column: $table.titleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get track => $composableBuilder(
    column: $table.track,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get directions => $composableBuilder(
    column: $table.directions,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SubtitleChoicesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SubtitleChoicesTable> {
  $$SubtitleChoicesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get titleId =>
      $composableBuilder(column: $table.titleId, builder: (column) => column);

  GeneratedColumn<String> get track =>
      $composableBuilder(column: $table.track, builder: (column) => column);

  GeneratedColumn<String> get directions => $composableBuilder(
    column: $table.directions,
    builder: (column) => column,
  );
}

class $$SubtitleChoicesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SubtitleChoicesTable,
          SubtitleChoiceRow,
          $$SubtitleChoicesTableFilterComposer,
          $$SubtitleChoicesTableOrderingComposer,
          $$SubtitleChoicesTableAnnotationComposer,
          $$SubtitleChoicesTableCreateCompanionBuilder,
          $$SubtitleChoicesTableUpdateCompanionBuilder,
          (
            SubtitleChoiceRow,
            BaseReferences<
              _$AppDatabase,
              $SubtitleChoicesTable,
              SubtitleChoiceRow
            >,
          ),
          SubtitleChoiceRow,
          PrefetchHooks Function()
        > {
  $$SubtitleChoicesTableTableManager(
    _$AppDatabase db,
    $SubtitleChoicesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SubtitleChoicesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SubtitleChoicesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SubtitleChoicesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> titleId = const Value.absent(),
                Value<String?> track = const Value.absent(),
                Value<String> directions = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SubtitleChoicesCompanion(
                titleId: titleId,
                track: track,
                directions: directions,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String titleId,
                Value<String?> track = const Value.absent(),
                Value<String> directions = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SubtitleChoicesCompanion.insert(
                titleId: titleId,
                track: track,
                directions: directions,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SubtitleChoicesTable, SubtitleChoiceRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SubtitleChoicesTable,
                    SubtitleChoiceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SubtitleChoicesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SubtitleChoicesTable,
      SubtitleChoiceRow,
      $$SubtitleChoicesTableFilterComposer,
      $$SubtitleChoicesTableOrderingComposer,
      $$SubtitleChoicesTableAnnotationComposer,
      $$SubtitleChoicesTableCreateCompanionBuilder,
      $$SubtitleChoicesTableUpdateCompanionBuilder,
      (
        SubtitleChoiceRow,
        BaseReferences<_$AppDatabase, $SubtitleChoicesTable, SubtitleChoiceRow>,
      ),
      SubtitleChoiceRow,
      PrefetchHooks Function()
    >;
typedef $$SubtitleDelaysTableCreateCompanionBuilder =
    SubtitleDelaysCompanion Function({
      required String videoId,
      required String track,
      required int delayMs,
      Value<int> rowid,
    });
typedef $$SubtitleDelaysTableUpdateCompanionBuilder =
    SubtitleDelaysCompanion Function({
      Value<String> videoId,
      Value<String> track,
      Value<int> delayMs,
      Value<int> rowid,
    });

class $$SubtitleDelaysTableFilterComposer
    extends Composer<_$AppDatabase, $SubtitleDelaysTable> {
  $$SubtitleDelaysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get track => $composableBuilder(
    column: $table.track,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get delayMs => $composableBuilder(
    column: $table.delayMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SubtitleDelaysTableOrderingComposer
    extends Composer<_$AppDatabase, $SubtitleDelaysTable> {
  $$SubtitleDelaysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get track => $composableBuilder(
    column: $table.track,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get delayMs => $composableBuilder(
    column: $table.delayMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SubtitleDelaysTableAnnotationComposer
    extends Composer<_$AppDatabase, $SubtitleDelaysTable> {
  $$SubtitleDelaysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get videoId =>
      $composableBuilder(column: $table.videoId, builder: (column) => column);

  GeneratedColumn<String> get track =>
      $composableBuilder(column: $table.track, builder: (column) => column);

  GeneratedColumn<int> get delayMs =>
      $composableBuilder(column: $table.delayMs, builder: (column) => column);
}

class $$SubtitleDelaysTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SubtitleDelaysTable,
          SubtitleDelayRow,
          $$SubtitleDelaysTableFilterComposer,
          $$SubtitleDelaysTableOrderingComposer,
          $$SubtitleDelaysTableAnnotationComposer,
          $$SubtitleDelaysTableCreateCompanionBuilder,
          $$SubtitleDelaysTableUpdateCompanionBuilder,
          (
            SubtitleDelayRow,
            BaseReferences<
              _$AppDatabase,
              $SubtitleDelaysTable,
              SubtitleDelayRow
            >,
          ),
          SubtitleDelayRow,
          PrefetchHooks Function()
        > {
  $$SubtitleDelaysTableTableManager(
    _$AppDatabase db,
    $SubtitleDelaysTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SubtitleDelaysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SubtitleDelaysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SubtitleDelaysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> videoId = const Value.absent(),
                Value<String> track = const Value.absent(),
                Value<int> delayMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SubtitleDelaysCompanion(
                videoId: videoId,
                track: track,
                delayMs: delayMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String videoId,
                required String track,
                required int delayMs,
                Value<int> rowid = const Value.absent(),
              }) => SubtitleDelaysCompanion.insert(
                videoId: videoId,
                track: track,
                delayMs: delayMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SubtitleDelaysTable, SubtitleDelayRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SubtitleDelaysTable,
                    SubtitleDelayRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SubtitleDelaysTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SubtitleDelaysTable,
      SubtitleDelayRow,
      $$SubtitleDelaysTableFilterComposer,
      $$SubtitleDelaysTableOrderingComposer,
      $$SubtitleDelaysTableAnnotationComposer,
      $$SubtitleDelaysTableCreateCompanionBuilder,
      $$SubtitleDelaysTableUpdateCompanionBuilder,
      (
        SubtitleDelayRow,
        BaseReferences<_$AppDatabase, $SubtitleDelaysTable, SubtitleDelayRow>,
      ),
      SubtitleDelayRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$WatchHistoryTableTableManager get watchHistory =>
      $$WatchHistoryTableTableManager(_db, _db.watchHistory);
  $$FavoritesTableTableManager get favorites =>
      $$FavoritesTableTableManager(_db, _db.favorites);
  $$ContinueHiddenTableTableManager get continueHidden =>
      $$ContinueHiddenTableTableManager(_db, _db.continueHidden);
  $$DownloadsTableTableManager get downloads =>
      $$DownloadsTableTableManager(_db, _db.downloads);
  $$SeriesChecksTableTableManager get seriesChecks =>
      $$SeriesChecksTableTableManager(_db, _db.seriesChecks);
  $$SubtitleChoicesTableTableManager get subtitleChoices =>
      $$SubtitleChoicesTableTableManager(_db, _db.subtitleChoices);
  $$SubtitleDelaysTableTableManager get subtitleDelays =>
      $$SubtitleDelaysTableTableManager(_db, _db.subtitleDelays);
}
