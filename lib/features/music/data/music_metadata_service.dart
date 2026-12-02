import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart' as tags;
import 'package:crypto/crypto.dart';
import 'package:media_metadata/media_metadata.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/music_track.dart';
import '../domain/music_rules.dart';

/// Reads tags with a pure-Dart ID3/Vorbis parser, then supplements them with
/// native technical metadata where the operating system exposes it. The
/// imported audio file is never modified.
class MusicMetadataService {
  static const int _maximumArtworkBytes = 12 * 1024 * 1024;

  Future<MusicTrack> enrichLocalTrack(MusicTrack track) async {
    if (!track.isLocal) return track;
    final file = File(track.uri);
    if (!await file.exists()) return track;

    // Tag parsing and embedded-picture decoding run away from the UI isolate.
    Map<String, dynamic>? tagData;
    try {
      if (tags.supportedFileExtensions.any(
        (extension) => file.path.toLowerCase().endsWith(extension),
      )) {
        final sourcePath = track.uri;
        tagData = await Isolate.run(() => _readTagsForIsolate(sourcePath));
      }
    } catch (_) {
      // A malformed or unsupported tag block must not block import/playback.
    }

    Metadata? nativeData;
    try {
      if (MediaMetadata.isSupported(track.uri)) {
        nativeData = await MediaMetadata.read(track.uri);
      }
    } catch (_) {
      // Native technical metadata is supplementary, not required for import.
    }

    if (tagData == null && nativeData == null) return track;

    String? artworkUrl = track.artworkUrl;
    final pictures = (tagData?['pictures'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final frontCovers = pictures
        .where((picture) => picture['isFrontCover'] == true)
        .toList(growable: false);
    final selectedPicture = frontCovers.isNotEmpty
        ? frontCovers.first
        : pictures.isNotEmpty
            ? pictures.first
            : null;
    final artworkBytes = selectedPicture?['bytes'] as List<int>? ??
        nativeData?.imageMetadata?.data;
    final artworkType = selectedPicture?['mimeType'] as String? ??
        nativeData?.imageMetadata?.type;

    if (artworkBytes != null &&
        artworkBytes.isNotEmpty &&
        artworkBytes.length <= _maximumArtworkBytes) {
      final artworkDirectory = Directory(
        '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}Connectly Music${Platform.pathSeparator}Artwork',
      );
      if (!await artworkDirectory.exists()) {
        await artworkDirectory.create(recursive: true);
      }
      final extension = switch ((artworkType ?? '').toLowerCase()) {
        'image/png' || 'png' => 'png',
        'image/webp' || 'webp' => 'webp',
        'image/heic' || 'heic' => 'heic',
        'image/gif' || 'gif' => 'gif',
        'image/bmp' || 'bmp' => 'bmp',
        _ => 'jpg',
      };
      final digest = sha256.convert(artworkBytes).toString();
      final artworkFile = File(
        '${artworkDirectory.path}${Platform.pathSeparator}$digest.$extension',
      );
      if (!await artworkFile.exists()) {
        final temporary = File('${artworkFile.path}.tmp');
        await temporary.writeAsBytes(artworkBytes, flush: true);
        await temporary.rename(artworkFile.path);
      }
      artworkUrl = Uri.file(artworkFile.path).toString();
    }

    final filenameTitle = MusicRules.cleanTitle(file.uri.pathSegments.isEmpty
        ? file.uri.path
        : file.uri.pathSegments.last);
    final parsedYear = tagData?['year'] as int?;
    final tagYear = parsedYear != null && parsedYear > 0 ? parsedYear : null;
    final genres = (tagData?['genres'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>()
        .where((value) => value.trim().isNotEmpty)
        .join(', ');
    final performers = (tagData?['performers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>()
        .toList(growable: false);

    return MusicTrack(
      id: track.id,
      title: _nonEmpty(tagData?['title'] as String?) ??
          _nonEmpty(nativeData?.title) ??
          (track.title == 'Unknown track' ? filenameTitle : track.title),
      artist: _nonEmpty(tagData?['artist'] as String?) ??
          _nonEmpty(nativeData?.artist) ??
          track.artist,
      uri: track.uri,
      source: track.source,
      album: _nonEmpty(tagData?['album'] as String?) ??
          _nonEmpty(nativeData?.album) ??
          track.album,
      artworkUrl: artworkUrl,
      storeUrl: track.storeUrl,
      durationMs: tagData?['durationMs'] as int? ??
          nativeData?.duration?.inMilliseconds ??
          track.durationMs,
      albumArtist: _nonEmpty(tagData?['albumArtist'] as String?) ??
          _nonEmpty(nativeData?.albumArtist) ??
          track.albumArtist,
      genre: _nonEmpty(genres) ??
          _nonEmpty(nativeData?.genre) ??
          track.genre,
      year: tagYear ?? nativeData?.year ?? track.year,
      trackNumber: tagData?['trackNumber'] as int? ??
          nativeData?.trackNumber ??
          track.trackNumber,
      discNumber: tagData?['discNumber'] as int? ??
          nativeData?.discNumber ??
          track.discNumber,
      sampleRate: tagData?['sampleRate'] as int? ??
          nativeData?.sampleRate ??
          track.sampleRate,
      audioBitrate: nativeData?.audioBitrate ?? track.audioBitrate,
      audioCodec: _nonEmpty(nativeData?.audioCodec) ?? track.audioCodec,
      audioChannels: nativeData?.audioChannels ?? track.audioChannels,
      bitsPerSample: nativeData?.bitsPerSample ?? track.bitsPerSample,
      comment: _nonEmpty(nativeData?.comment) ?? track.comment,
      lyrics: _nonEmpty(tagData?['lyrics'] as String?) ?? track.lyrics,
      language: _nonEmpty(tagData?['language'] as String?) ?? track.language,
      trackTotal: tagData?['trackTotal'] as int? ?? track.trackTotal,
      discTotal: tagData?['discTotal'] as int? ?? track.discTotal,
      performers: performers.isNotEmpty ? performers : track.performers,
    );
  }

  String? _nonEmpty(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }
}

/// Runs in a worker isolate. Only simple values and typed byte arrays cross
/// the isolate boundary; plugin objects and file handles stay local.
Map<String, dynamic> _readTagsForIsolate(String path) {
  final metadata = tags.readMetadata(File(path), getImage: true);
  return <String, dynamic>{
    'title': metadata.title,
    'artist': metadata.artist,
    'album': metadata.album,
    'albumArtist': metadata.albumArtist,
    'year': metadata.year?.year,
    'trackNumber': metadata.trackNumber,
    'trackTotal': metadata.trackTotal,
    'discNumber': metadata.discNumber,
    'discTotal': metadata.totalDisc,
    'durationMs': metadata.duration?.inMilliseconds,
    'sampleRate': metadata.sampleRate,
    'genres': metadata.genres,
    'language': metadata.language,
    'lyrics': metadata.lyrics,
    'performers': metadata.performers,
    'pictures': metadata.pictures.map((picture) => <String, dynamic>{
      'bytes': picture.bytes,
      'mimeType': picture.mimetype,
      'isFrontCover': picture.pictureType == tags.PictureType.coverFront,
    }).toList(growable: false),
  };
}
