class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.uri,
    required this.source,
    this.album = '',
    this.artworkUrl,
    this.storeUrl,
    this.durationMs,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.sampleRate,
    this.audioBitrate,
    this.audioCodec,
    this.audioChannels,
    this.bitsPerSample,
    this.comment,
    this.lyrics,
    this.language,
    this.trackTotal,
    this.discTotal,
    this.performers = const <String>[],
  });

  final String id;
  final String title;
  final String artist;
  final String uri;
  final String source; // local, apple_catalog, external_url
  final String album;
  /// HTTP(S) URL for catalogue artwork, or a file:// URI for extracted local art.
  final String? artworkUrl;
  final String? storeUrl;
  final int? durationMs;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int? sampleRate;
  final int? audioBitrate;
  final String? audioCodec;
  final int? audioChannels;
  final int? bitsPerSample;
  final String? comment;
  final String? lyrics;
  final String? language;
  final int? trackTotal;
  final int? discTotal;
  final List<String> performers;

  bool get isLocal => source == 'local';
  bool get isAppleCatalog => source == 'apple_catalog';
  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id, 'title': title, 'artist': artist, 'uri': uri, 'source': source,
    'album': album, 'artworkUrl': artworkUrl, 'storeUrl': storeUrl, 'durationMs': durationMs,
    'albumArtist': albumArtist, 'genre': genre, 'year': year,
    'trackNumber': trackNumber, 'discNumber': discNumber,
    'sampleRate': sampleRate, 'audioBitrate': audioBitrate,
    'audioCodec': audioCodec, 'audioChannels': audioChannels,
    'bitsPerSample': bitsPerSample,
    'comment': comment, 'lyrics': lyrics, 'language': language,
    'trackTotal': trackTotal, 'discTotal': discTotal,
    'performers': performers,
  };

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
    id: json['id'] as String,
    title: json['title'] as String? ?? 'Unknown track',
    artist: json['artist'] as String? ?? 'Unknown artist',
    uri: json['uri'] as String,
    source: json['source'] as String? ?? 'local',
    album: json['album'] as String? ?? '',
    artworkUrl: json['artworkUrl'] as String?,
    storeUrl: json['storeUrl'] as String?,
    durationMs: (json['durationMs'] as num?)?.toInt(),
    albumArtist: json['albumArtist'] as String?,
    genre: json['genre'] as String?,
    year: (json['year'] as num?)?.toInt(),
    trackNumber: (json['trackNumber'] as num?)?.toInt(),
    discNumber: (json['discNumber'] as num?)?.toInt(),
    sampleRate: (json['sampleRate'] as num?)?.toInt(),
    audioBitrate: (json['audioBitrate'] as num?)?.toInt(),
    audioCodec: json['audioCodec'] as String?,
    audioChannels: (json['audioChannels'] as num?)?.toInt(),
    bitsPerSample: (json['bitsPerSample'] as num?)?.toInt(),
    comment: json['comment'] as String?,
    lyrics: json['lyrics'] as String?,
    language: json['language'] as String?,
    trackTotal: (json['trackTotal'] as num?)?.toInt(),
    discTotal: (json['discTotal'] as num?)?.toInt(),
    performers: (json['performers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>().toList(growable: false),
  );

  Map<String, dynamic> toMomentSoundtrack() => <String, dynamic>{
    'title': title, 'artist': artist, 'album': album, 'source': source,
    if (source == 'external_url') 'stream_url': uri,
    if (storeUrl != null) 'store_url': storeUrl,
  };
}
