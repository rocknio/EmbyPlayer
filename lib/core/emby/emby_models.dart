import 'package:flutter/foundation.dart' show immutable;

/// Emby 的时间单位：1 tick = 100 纳秒。
const int embyTicksPerSecond = 10000000;

Duration embyTicksToDuration(int? ticks) =>
    Duration(microseconds: ticks == null ? 0 : ticks ~/ 10);

int durationToEmbyTicks(Duration value) => value.inMicroseconds * 10;

int? _asInt(Object? value) => switch (value) {
  int v => v,
  num v => v.toInt(),
  String s => int.tryParse(s),
  _ => null,
};

double? _asDouble(Object? value) => switch (value) {
  num v => v.toDouble(),
  String s => double.tryParse(s),
  _ => null,
};

bool? _asBool(Object? value) => value is bool ? value : null;

String? _asString(Object? value) => value is String ? value : null;

Map<String, Object?> _asMap(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry(k.toString(), v)) : const {};

List<Map<String, Object?>> _asMapList(Object? value) => value is List
    ? value
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList(growable: false)
    : const [];

List<String> _asStringList(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

/// Emby 的条目类型（`Type` 字段）。
enum EmbyItemType {
  movie('Movie'),
  series('Series'),
  season('Season'),
  episode('Episode'),
  boxSet('BoxSet'),
  audioBook('AudioBook'),
  musicAlbum('MusicAlbum'),
  audio('Audio'),
  folder('Folder'),
  userView('UserView'),
  other('');

  const EmbyItemType(this.wireName);

  final String wireName;

  static EmbyItemType fromWire(String? wire) => values.firstWhere(
    (t) => t.wireName == wire,
    orElse: () => EmbyItemType.other,
  );

  /// 能用视频播放器直接播的条目。
  bool get isVideo =>
      this == EmbyItemType.movie || this == EmbyItemType.episode;
}

/// `GET /System/Info/Public`：不需要登录的服务器信息，用来探测某个地址后面是不是 Emby。
@immutable
class EmbyPublicServerInfo {
  const EmbyPublicServerInfo({
    required this.serverName,
    required this.version,
    required this.id,
    this.operatingSystem,
  });

  factory EmbyPublicServerInfo.fromJson(Map<String, Object?> json) =>
      EmbyPublicServerInfo(
        serverName: _asString(json['ServerName']) ?? '',
        version: _asString(json['Version']) ?? '',
        id: _asString(json['Id']) ?? '',
        operatingSystem: _asString(json['OperatingSystem']),
      );

  final String serverName;
  final String version;
  final String id;
  final String? operatingSystem;

  bool get looksLikeEmby =>
      id.isNotEmpty || serverName.isNotEmpty || version.isNotEmpty;

  @override
  String toString() => 'EmbyPublicServerInfo($serverName $version)';
}

@immutable
class EmbyUser {
  const EmbyUser({
    required this.id,
    required this.name,
    this.isAdministrator = false,
  });

  factory EmbyUser.fromJson(Map<String, Object?> json) => EmbyUser(
    id: _asString(json['Id']) ?? '',
    name: _asString(json['Name']) ?? '',
    isAdministrator:
        _asBool(_asMap(json['Policy'])['IsAdministrator']) ?? false,
  );

  final String id;
  final String name;
  final bool isAdministrator;

  @override
  bool operator ==(Object other) =>
      other is EmbyUser && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// `POST /Users/AuthenticateByName` 的结果。
@immutable
class EmbyAuthenticationResult {
  const EmbyAuthenticationResult({
    required this.user,
    required this.accessToken,
    required this.serverId,
  });

  factory EmbyAuthenticationResult.fromJson(Map<String, Object?> json) =>
      EmbyAuthenticationResult(
        user: EmbyUser.fromJson(_asMap(json['User'])),
        accessToken: _asString(json['AccessToken']) ?? '',
        serverId: _asString(json['ServerId']) ?? '',
      );

  final EmbyUser user;

  /// 之后的请求都带这个令牌；服务器上表现为一台已登录的设备。
  final String accessToken;
  final String serverId;
}

/// 用户的媒体库（`GET /Users/{id}/Views` 里的一项）。
@immutable
class EmbyLibrary {
  const EmbyLibrary({
    required this.id,
    required this.name,
    required this.collectionType,
  });

  factory EmbyLibrary.fromJson(Map<String, Object?> json) => EmbyLibrary(
    id: _asString(json['Id']) ?? '',
    name: _asString(json['Name']) ?? '',
    collectionType: _asString(json['CollectionType']) ?? '',
  );

  final String id;
  final String name;

  /// `movies` / `tvshows` / `audiobooks` / `boxsets` …
  final String collectionType;

  bool get isMovies => collectionType == 'movies';
  bool get isTvShows => collectionType == 'tvshows';
}

/// 条目与当前用户相关的水位与已看状态。
@immutable
class EmbyUserData {
  const EmbyUserData({
    required this.playbackPositionTicks,
    required this.played,
    this.playedPercentage,
    this.unplayedItemCount,
    this.favorite = false,
  });

  factory EmbyUserData.fromJson(Map<String, Object?> json) => EmbyUserData(
    playbackPositionTicks: _asInt(json['PlaybackPositionTicks']) ?? 0,
    played: _asBool(json['Played']) ?? false,
    playedPercentage: _asDouble(json['PlayedPercentage']),
    unplayedItemCount: _asInt(json['UnplayedItemCount']),
    favorite: _asBool(json['IsFavorite']) ?? false,
  );

  final int playbackPositionTicks;
  final bool played;
  final double? playedPercentage;
  final int? unplayedItemCount;
  final bool favorite;

  Duration get playbackPosition => embyTicksToDuration(playbackPositionTicks);
}

/// 媒体里的一条流（视频 / 音频 / 字幕）。
@immutable
class EmbyMediaStream {
  const EmbyMediaStream({
    required this.index,
    required this.kind,
    this.codec,
    this.profile,
    this.language,
    this.title,
    this.displayTitle,
    this.channels,
    this.bitDepth,
    this.width,
    this.height,
    this.videoRangeType,
    this.isDefault = false,
    this.isForced = false,
    this.isExternal = false,
    this.isTextSubtitleStream = false,
    this.deliveryMethod,
    this.deliveryUrl,
  });

  factory EmbyMediaStream.fromJson(Map<String, Object?> json) =>
      EmbyMediaStream(
        index: _asInt(json['Index']) ?? -1,
        // Emby 用 'Video' / 'Audio' / 'Subtitle'
        kind: (_asString(json['Type']) ?? '').toLowerCase(),
        codec: _asString(json['Codec'])?.toLowerCase(),
        profile: _asString(json['Profile']),
        language: _asString(json['Language']),
        title: _asString(json['Title']),
        displayTitle: _asString(json['DisplayTitle']),
        channels: _asInt(json['Channels']),
        bitDepth: _asInt(json['BitDepth']),
        width: _asInt(json['Width']),
        height: _asInt(json['Height']),
        videoRangeType:
            _asString(json['VideoRangeType']) ?? _asString(json['VideoRange']),
        isDefault: _asBool(json['IsDefault']) ?? false,
        isForced: _asBool(json['IsForced']) ?? false,
        isExternal: _asBool(json['IsExternal']) ?? false,
        isTextSubtitleStream: _asBool(json['IsTextSubtitleStream']) ?? false,
        deliveryMethod: _asString(json['DeliveryMethod']),
        deliveryUrl: _asString(json['DeliveryUrl']),
      );

  final int index;

  /// `'video'` / `'audio'` / `'subtitle'`
  final String kind;
  final String? codec;
  final String? profile;
  final String? language;
  final String? title;
  final String? displayTitle;
  final int? channels;
  final int? bitDepth;
  final int? width;
  final int? height;

  /// `SDR` / `HDR10` / `HLG` / `DOVI` / `DOVIWithHDR10` …
  final String? videoRangeType;
  final bool isDefault;
  final bool isForced;

  /// 不在容器里、而是服务器目录里的独立字幕文件。
  final bool isExternal;
  final bool isTextSubtitleStream;

  /// 转码会话里字幕的交付方式：`External`（另发文本）/ `Encode`（烧录）/ `Embed`。
  final String? deliveryMethod;
  final String? deliveryUrl;

  bool get isVideo => kind == 'video';
  bool get isAudio => kind == 'audio';
  bool get isSubtitle => kind == 'subtitle';

  /// 人读得懂的轨名，优先用服务器给的 [displayTitle]，例如「英语 AAC 5.1 默认」。
  String get label {
    final explicit = displayTitle ?? title;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return [
      ?language,
      ?codec?.toUpperCase(),
      if (isDefault) '默认',
      if (isExternal) '外挂',
    ].join(' · ');
  }
}

/// 一个条目的一个版本（同一部影片的多画质 / 多版本会对应多个 MediaSource）。
@immutable
class EmbyMediaSource {
  const EmbyMediaSource({
    required this.id,
    required this.name,
    this.container,
    this.bitrate,
    this.size,
    this.defaultAudioStreamIndex,
    this.defaultSubtitleStreamIndex,
    this.isDefault = false,
    this.supportsDirectPlay = false,
    this.supportsDirectStream = false,
    this.supportsTranscoding = false,
    this.transcodingUrl,
    this.transcodingSubtitles = const [],
    this.directStreamUrl,
    this.mediaStreams = const [],
  });

  factory EmbyMediaSource.fromJson(Map<String, Object?> json) =>
      EmbyMediaSource(
        id: _asString(json['Id']) ?? '',
        name: _asString(json['Name']) ?? '',
        container: _asString(json['Container'])?.toLowerCase(),
        bitrate: _asInt(json['Bitrate']),
        size: _asInt(json['Size']),
        defaultAudioStreamIndex: _asInt(json['DefaultAudioStreamIndex']),
        defaultSubtitleStreamIndex: _asInt(json['DefaultSubtitleStreamIndex']),
        isDefault: _asBool(json['IsDefault']) ?? false,
        supportsDirectPlay: _asBool(json['SupportsDirectPlay']) ?? false,
        supportsDirectStream: _asBool(json['SupportsDirectStream']) ?? false,
        supportsTranscoding: _asBool(json['SupportsTranscoding']) ?? false,
        transcodingUrl: _asString(json['TranscodingUrl']),
        transcodingSubtitles:
            ((json['TranscodingSubtitles'] as List?) ?? const [])
                .whereType<num>()
                .map((e) => e.toInt())
                .toList(growable: false),
        directStreamUrl: _asString(json['DirectStreamUrl']),
        mediaStreams: _asMapList(json['MediaStreams'])
            .map(EmbyMediaStream.fromJson)
            .toList(growable: false),
      );

  final String id;
  final String name;
  final String? container;
  final int? bitrate;
  final int? size;
  final int? defaultAudioStreamIndex;
  final int? defaultSubtitleStreamIndex;
  final bool isDefault;

  /// 以下三项只有 `PlaybackInfo` 的响应里才有意义。
  final bool supportsDirectPlay;
  final bool supportsDirectStream;
  final bool supportsTranscoding;

  /// 相对地址，已带 `PlaySessionId` 与 `api_key`。
  final String? transcodingUrl;
  final List<int> transcodingSubtitles;
  final String? directStreamUrl;

  final List<EmbyMediaStream> mediaStreams;

  EmbyMediaStream? get videoStream =>
      mediaStreams.where((s) => s.isVideo).firstOrNull;
  Iterable<EmbyMediaStream> get audioStreams =>
      mediaStreams.where((s) => s.isAudio);
  Iterable<EmbyMediaStream> get subtitleStreams =>
      mediaStreams.where((s) => s.isSubtitle);

  /// 服务器给的默认字幕：优先它选定的默认轨，其次带默认标记的，最后第一条；没有字幕时为 null。
  EmbyMediaStream? get defaultSubtitleStream {
    final subtitles = subtitleStreams;
    if (subtitles.isEmpty) return null;
    return subtitles.firstWhere(
      (s) => s.index == defaultSubtitleStreamIndex,
      orElse: () => subtitles.firstWhere(
        (s) => s.isDefault,
        orElse: () => subtitles.first,
      ),
    );
  }

  double get bitrateMbps => (bitrate ?? 0) / 1e6;

  /// 视频规格的一行摘要，例如「hevc 10bit 1080p HDR10 9.8Mbps mkv」。
  String get videoSummary {
    final v = videoStream;
    if (v == null) return name;
    return [
      ?v.codec,
      if (v.bitDepth != null) '${v.bitDepth}bit',
      if (v.height != null) '${v.height}p',
      if (v.videoRangeType != null && v.videoRangeType != 'SDR')
        v.videoRangeType!,
      if (bitrate != null) '${bitrateMbps.toStringAsFixed(1)}Mbps',
      ?container,
    ].join(' ');
  }
}

@immutable
class EmbyPlaybackInfo {
  const EmbyPlaybackInfo({required this.mediaSources, this.playSessionId});

  factory EmbyPlaybackInfo.fromJson(Map<String, Object?> json) =>
      EmbyPlaybackInfo(
        mediaSources: _asMapList(json['MediaSources'])
            .map(EmbyMediaSource.fromJson)
            .toList(growable: false),
        playSessionId: _asString(json['PlaySessionId']),
      );

  final List<EmbyMediaSource> mediaSources;

  /// 一次播放会话的标识，进度上报和停止转码都要带上。
  final String? playSessionId;
}

@immutable
class EmbyItem {
  const EmbyItem({
    required this.id,
    required this.name,
    required this.type,
    this.serverId,
    this.productionYear,
    this.overview,
    this.seriesName,
    this.parentId,
    this.indexNumber,
    this.parentIndexNumber,
    this.childCount,
    this.collectionType,
    this.runTimeTicks,
    this.userData,
    this.mediaSources = const [],
    this.primaryImageTag,
    this.backdropImageTags = const [],
    this.genres = const [],
    this.officialRating,
    this.communityRating,
  });

  factory EmbyItem.fromJson(Map<String, Object?> json) {
    final imageTags = _asMap(json['ImageTags']);
    final userData = _asMap(json['UserData']);
    return EmbyItem(
      id: _asString(json['Id']) ?? '',
      name: _asString(json['Name']) ?? '',
      type: EmbyItemType.fromWire(
        _asString(json['Type']) ?? _asString(json['CollectionType']),
      ),
      serverId: _asString(json['ServerId']),
      productionYear: _asInt(json['ProductionYear']),
      overview: _asString(json['Overview']),
      seriesName: _asString(json['SeriesName']),
      parentId: _asString(json['ParentId']),
      indexNumber: _asInt(json['IndexNumber']),
      parentIndexNumber: _asInt(json['ParentIndexNumber']),
      childCount: _asInt(json['ChildCount']),
      collectionType: _asString(json['CollectionType']),
      runTimeTicks: _asInt(json['RunTimeTicks']),
      userData: userData.isEmpty ? null : EmbyUserData.fromJson(userData),
      mediaSources: _asMapList(json['MediaSources'])
          .map(EmbyMediaSource.fromJson)
          .toList(growable: false),
      primaryImageTag: _asString(imageTags['Primary']),
      backdropImageTags: _asStringList(json['BackdropImageTags']),
      genres: _asStringList(json['Genres']),
      officialRating: _asString(json['OfficialRating']),
      communityRating: _asDouble(json['CommunityRating']),
    );
  }

  final String id;
  final String name;
  final EmbyItemType type;
  final String? serverId;
  final int? productionYear;
  final String? overview;
  final String? seriesName;
  final String? parentId;
  final int? indexNumber;
  final int? parentIndexNumber;
  final int? childCount;
  final String? collectionType;
  final int? runTimeTicks;
  final EmbyUserData? userData;
  final List<EmbyMediaSource> mediaSources;
  final String? primaryImageTag;
  final List<String> backdropImageTags;
  final List<String> genres;
  final String? officialRating;
  final double? communityRating;

  Duration? get runTime =>
      runTimeTicks == null ? null : embyTicksToDuration(runTimeTicks);

  @override
  bool operator ==(Object other) => other is EmbyItem && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'EmbyItem($id $name ${type.wireName})';
}

/// 分页查询的结果（`GET /Items` 等接口的通用外壳）。
@immutable
class EmbyQueryResult<T> {
  const EmbyQueryResult({required this.items, required this.totalRecordCount});

  final List<T> items;
  final int totalRecordCount;
}
