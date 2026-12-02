import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/music_rules.dart';
import '../domain/music_track.dart';
import 'music_metadata_service.dart';

class MusicLibraryRepository {
  final MusicMetadataService _metadata = MusicMetadataService();
  static const _libraryKey = 'connectly.music.library.v1';
  static const _favoritesKey = 'connectly.music.favorites.v1';
  static const _recentKey = 'connectly.music.recent.v1';
  static const _playlistsKey = 'connectly.music.playlists.v1';
  static const _queueKey = 'connectly.music.queue.v1';

  Future<List<MusicTrack>> _readTracks(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return <MusicTrack>[];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(MusicTrack.fromJson).toList();
    } catch (_) { return <MusicTrack>[]; }
  }

  Future<void> _writeTracks(String key, List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(tracks.map((e) => e.toJson()).toList()));
  }

  Future<List<MusicTrack>> library() => _readTracks(_libraryKey);
  Future<List<MusicTrack>> favorites() => _readTracks(_favoritesKey);
  Future<List<MusicTrack>> recentlyPlayed() => _readTracks(_recentKey);
  Future<List<MusicTrack>> savedQueue() => _readTracks(_queueKey);
  Future<void> saveQueue(List<MusicTrack> tracks) => _writeTracks(_queueKey, tracks);

  Future<List<MusicTrack>> importFiles() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio, allowMultiple: true, withData: false);
    if (result == null || result.files.isEmpty) return <MusicTrack>[];
    final directory = await getApplicationDocumentsDirectory();
    final musicDirectory = Directory('${directory.path}${Platform.pathSeparator}Connectly Music');
    if (!await musicDirectory.exists()) await musicDirectory.create(recursive: true);
    final existing = await library();
    final imported = <MusicTrack>[];
    for (final picked in result.files) {
      final path = picked.path;
      if (path == null || !MusicRules.supportedFile(picked.name)) continue;
      final source = File(path);
      if (!await source.exists()) continue;
      final safeName = picked.name.replaceAll(RegExp(r'[^a-zA-Z0-9._ -]'), '_');
      final targetPath = '${musicDirectory.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_$safeName';
      final copied = await source.copy(targetPath);
      final basicTrack = MusicTrack(
        id: 'local:${copied.path}', title: MusicRules.cleanTitle(picked.name),
        artist: 'Local audio', uri: copied.path, source: 'local',
      );
      final track = await _metadata.enrichLocalTrack(basicTrack);
      if (!existing.any((e) => e.uri == track.uri)) { existing.add(track); imported.add(track); }
    }
    await _writeTracks(_libraryKey, existing);
    return imported;
  }


  /// Re-reads local tags for older library entries and propagates enriched
  /// metadata into favourites, queue and playlist snapshots.
  Future<int> refreshLocalMetadata() async {
    final tracks = await library();
    final replacements = <String, MusicTrack>{};
    for (var index = 0; index < tracks.length; index++) {
      final current = tracks[index];
      if (!current.isLocal || !await File(current.uri).exists()) continue;
      final enriched = await _metadata.enrichLocalTrack(current);
      tracks[index] = enriched;
      replacements[enriched.id] = enriched;
    }
    await _writeTracks(_libraryKey, tracks);

    Future<void> refreshTrackList(String key) async {
      final rows = await _readTracks(key);
      var changed = false;
      for (var index = 0; index < rows.length; index++) {
        final replacement = replacements[rows[index].id];
        if (replacement != null) {
          rows[index] = replacement;
          changed = true;
        }
      }
      if (changed) await _writeTracks(key, rows);
    }

    await refreshTrackList(_favoritesKey);
    await refreshTrackList(_recentKey);
    await refreshTrackList(_queueKey);
    final playlistRows = await playlists();
    var playlistsChanged = false;
    for (final playlist in playlistRows) {
      final entries = (playlist['tracks'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map((entry) {
            final replacement = replacements[entry['id']];
            if (replacement == null) return entry;
            playlistsChanged = true;
            return replacement.toJson();
          }).toList();
      playlist['tracks'] = entries;
    }
    if (playlistsChanged) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_playlistsKey, jsonEncode(playlistRows));
    }
    return replacements.length;
  }

  Future<void> addExternal(MusicTrack track) async {
    final tracks = await library();
    if (!tracks.any((e) => e.id == track.id)) tracks.insert(0, track);
    await _writeTracks(_libraryKey, tracks);
  }

  Future<void> toggleFavorite(MusicTrack track) async {
    final tracks = await favorites();
    if (tracks.any((e) => e.id == track.id)) {
      tracks.removeWhere((e) => e.id == track.id);
    } else { tracks.insert(0, track); }
    await _writeTracks(_favoritesKey, tracks);
  }

  Future<bool> isFavorite(String id) async => (await favorites()).any((e) => e.id == id);

  Future<void> recordPlayed(MusicTrack track) async {
    final tracks = await recentlyPlayed();
    tracks.removeWhere((e) => e.id == track.id);
    tracks.insert(0, track);
    if (tracks.length > 100) tracks.removeRange(100, tracks.length);
    await _writeTracks(_recentKey, tracks);
  }

  Future<List<Map<String, dynamic>>> playlists() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playlistsKey);
    if (raw == null) return <Map<String, dynamic>>[];
    try { return (jsonDecode(raw) as List<dynamic>).whereType<Map<String,dynamic>>().toList(); }
    catch (_) { return <Map<String,dynamic>>[]; }
  }

  Future<void> createPlaylist(String name) async {
    final value = name.trim();
    if (value.isEmpty || value.length > 60) throw ArgumentError('Playlist names must contain 1–60 characters.');
    final rows = await playlists();
    rows.insert(0, <String, dynamic>{'id': DateTime.now().microsecondsSinceEpoch.toString(), 'name': value, 'tracks': <dynamic>[], 'createdAt': DateTime.now().toIso8601String()});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(rows));
  }

  Future<void> addToPlaylist(String playlistId, MusicTrack track) async {
    if (track.isAppleCatalog) throw ArgumentError('Apple catalogue links can be saved as favourites or shared, but cannot be added as playable playlist audio.');
    final rows = await playlists();
    final row = rows.firstWhere((e) => e['id'] == playlistId);
    final tracks = (row['tracks'] as List<dynamic>? ?? <dynamic>[]).whereType<Map<String,dynamic>>().toList();
    if (!tracks.any((e) => e['id'] == track.id)) tracks.add(track.toJson());
    row['tracks'] = tracks;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(rows));
  }

  Future<void> removeFromPlaylist(String playlistId, String trackId) async {
    final rows = await playlists();
    final row = rows.firstWhere((e) => e['id'] == playlistId);
    final tracks = (row['tracks'] as List<dynamic>? ?? <dynamic>[]).whereType<Map<String,dynamic>>().where((e) => e['id'] != trackId).toList();
    row['tracks'] = tracks;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(rows));
  }

  Future<void> deletePlaylist(String playlistId) async {
    final rows = await playlists()..removeWhere((e) => e['id'] == playlistId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(rows));
  }

  Future<void> removeTrack(MusicTrack track) async {
    if (track.isLocal) {
      final file = File(track.uri);
      if (await file.exists()) await file.delete();
    }
    final tracks = await library()..removeWhere((e) => e.id == track.id);
    await _writeTracks(_libraryKey, tracks);
    final favoritesList = await favorites()..removeWhere((e) => e.id == track.id);
    await _writeTracks(_favoritesKey, favoritesList);
    final queue = await savedQueue()..removeWhere((e) => e.id == track.id);
    await saveQueue(queue);
    final rows = await playlists();
    for (final row in rows) {
      row['tracks'] = (row['tracks'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map<String,dynamic>>()
          .where((entry) => entry['id'] != track.id).toList();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(rows));
  }
}
