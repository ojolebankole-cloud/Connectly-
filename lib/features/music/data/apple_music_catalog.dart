import 'dart:convert';
import 'package:http/http.dart' as http;
import '../domain/music_track.dart';

class AppleMusicCatalog {
  AppleMusicCatalog({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final Map<String, List<MusicTrack>> _cache = <String, List<MusicTrack>>{};
  final Map<String, DateTime> _cacheTime = <String, DateTime>{};
  DateTime? _lastRequestAt;
  void dispose() => _client.close();

  Future<List<MusicTrack>> search(String term, {String country = 'ng'}) async {
    final query = term.trim();
    if (query.length < 2) return <MusicTrack>[];
    final cacheKey = '${country.toLowerCase()}:${query.toLowerCase()}';
    final cachedAt = _cacheTime[cacheKey];
    if (cachedAt != null && DateTime.now().difference(cachedAt) < const Duration(hours: 1)) {
      return List<MusicTrack>.from(_cache[cacheKey] ?? <MusicTrack>[]);
    }
    if (_lastRequestAt != null) {
      final elapsed = DateTime.now().difference(_lastRequestAt!);
      if (elapsed < const Duration(seconds: 3)) await Future<void>.delayed(const Duration(seconds: 3) - elapsed);
    }
    _lastRequestAt = DateTime.now();
    final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': query, 'country': country, 'media': 'music', 'entity': 'song', 'limit': '30', 'explicit': 'No',
    });
    final response = await _client.get(uri, headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('Apple music search is temporarily unavailable (${response.statusCode}).');
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final results = decoded['results'] as List<dynamic>? ?? <dynamic>[];
    final tracks = results.whereType<Map<String, dynamic>>()
        .where((e) => e['trackId'] != null && e['trackViewUrl'] is String)
        .map((e) {
      final storeUrl = (e['trackViewUrl'] as String).replaceFirst(RegExp(r'^http:'), 'https:');
      return MusicTrack(
        id: 'apple:${e['trackId']}',
        title: e['trackName'] as String? ?? 'Unknown track',
        artist: e['artistName'] as String? ?? 'Unknown artist',
        album: e['collectionName'] as String? ?? '',
        uri: storeUrl,
        source: 'apple_catalog',
        storeUrl: storeUrl,
      );
    }).toList();
    _cache[cacheKey] = tracks;
    _cacheTime[cacheKey] = DateTime.now();
    return List<MusicTrack>.from(tracks);
  }
}
