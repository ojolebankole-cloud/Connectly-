import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/discovery_rules.dart';

class DiscoveryRepository {
  DiscoveryRepository(this.client);

  final SupabaseClient client;

  String? get _userId => client.auth.currentUser?.id;

  Map<String, dynamic> _emptySearch(String query, String category) => <String, dynamic>{
    'query': query,
    'category': category,
    'users': <dynamic>[],
    'posts': <dynamic>[],
    'moments': <dynamic>[],
    'hashtags': <dynamic>[],
    'communities': <dynamic>[],
  };

  Future<Map<String, dynamic>> search(
    String rawQuery, {
    String category = 'all',
    int limit = 20,
    int offset = 0,
  }) async {
    final String query = DiscoveryRules.normalizeQuery(rawQuery);
    final String? uid = _userId;
    if (uid == null) throw AuthException('Sign in to search Connectly.');
    if (!DiscoveryRules.categories.contains(category)) {
      throw ArgumentError('Unsupported discovery category.');
    }
    if (query.length < 2) return _emptySearch(query, category);

    final String key = _cacheKey(uid, query, category, offset);
    try {
      final dynamic response = await client.rpc('connectly_search', params: <String, dynamic>{
        'p_query': query,
        'p_category': category,
        'p_limit': limit,
        'p_offset': offset,
      });
      final Map<String, dynamic> data = Map<String, dynamic>.from(response as Map<Object?, Object?>);
      try {
        await _saveCache(key, _cacheSafeSearch(data));
      } catch (_) {
        // A cache write must never turn a successful online search into a failure.
      }
      return data;
    } catch (_) {
      Map<String, dynamic>? cached;
      try {
        cached = await _readCache(key);
      } catch (_) {
        // Preserve the original network error if local preferences are unavailable.
      }
      if (cached != null) return <String, dynamic>{...cached, '_offline_cache': true};
      rethrow;
    }
  }

  Future<Map<String, dynamic>> discoveryHome() async {
    final String? uid = _userId;
    if (uid == null) throw AuthException('Sign in to explore Connectly.');
    final String key = 'connectly_discovery_home_${sha256.convert(utf8.encode(uid))}';
    try {
      final dynamic response = await client.rpc('connectly_discovery_home');
      final Map<String, dynamic> data = Map<String, dynamic>.from(response as Map<Object?, Object?>);
      try {
        await _saveCache(key, _cacheSafeHome(data));
      } catch (_) {
        // Local caching is optional; online discovery remains usable without it.
      }
      return data;
    } catch (_) {
      Map<String, dynamic>? cached;
      try {
        cached = await _readCache(key);
      } catch (_) {
        // No local cache is available.
      }
      if (cached != null) return <String, dynamic>{...cached, '_offline_cache': true};
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> searchHistory({int limit = 12}) async {
    final String? uid = _userId;
    if (uid == null) return <Map<String, dynamic>>[];
    final List<dynamic> rows = await client
        .from('search_history')
        .select('id,query_text,created_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> clearSearchHistory() async {
    final String? uid = _userId;
    if (uid == null) return;
    await client.from('search_history').delete().eq('user_id', uid);
  }

  Future<Map<String, dynamic>> settings() async {
    final String? uid = _userId;
    if (uid == null) throw AuthException('Sign in to manage search privacy.');
    final Map<String, dynamic>? row = await client
        .from('discovery_settings')
        .select('profile_searchable,recommendations_enabled,search_history_enabled')
        .eq('user_id', uid)
        .maybeSingle();
    return row ?? <String, dynamic>{
      'profile_searchable': true,
      'recommendations_enabled': true,
      'search_history_enabled': true,
    };
  }

  Future<void> saveSettings({
    required bool profileSearchable,
    required bool recommendationsEnabled,
    required bool searchHistoryEnabled,
  }) async {
    final String? uid = _userId;
    if (uid == null) throw AuthException('Sign in to manage search privacy.');
    await client.from('discovery_settings').upsert(<String, dynamic>{
      'user_id': uid,
      'profile_searchable': profileSearchable,
      'recommendations_enabled': recommendationsEnabled,
      'search_history_enabled': searchHistoryEnabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    if (!searchHistoryEnabled) await clearSearchHistory();
  }

  Future<void> dismissCreator(String creatorId) async {
    final String? uid = _userId;
    if (uid == null) throw AuthException('Sign in first.');
    await client.from('creator_recommendation_feedback').upsert(<String, dynamic>{
      'user_id': uid,
      'creator_id': creatorId,
      'reason': 'not_interested',
    });
  }

  Future<void> followCreator(String creatorId, {required bool isPrivate}) async {
    final String? uid = _userId;
    if (uid == null) throw AuthException('Sign in to follow people.');
    await client.from('user_follows').insert(<String, dynamic>{
      'follower_id': uid,
      'followed_id': creatorId,
      'status': isPrivate ? 'pending' : 'accepted',
    });
  }

  String _cacheKey(String uid, String query, String category, int offset) {
    final String digest = sha256.convert(utf8.encode('$uid|${query.toLowerCase()}|$category|$offset')).toString();
    return 'connectly_discovery_cache_$digest';
  }



  Map<String, dynamic> _cacheSafeHome(Map<String, dynamic> data) {
    final Map<String, dynamic> safe = Map<String, dynamic>.from(data);
    // Keep public trend aggregates offline, but never cache creator profile suggestions.
    safe['creators'] = <dynamic>[];
    return safe;
  }

  bool _isPublicContent(dynamic item) {
    if (item is! Map<Object?, Object?> || item['visibility'] != 'public') {
      return false;
    }
    final Object? rawProfile = item['profiles'];
    if (rawProfile is! Map<Object?, Object?>) return false;
    return rawProfile['is_private'] != true;
  }

  Map<String, dynamic> _cacheSafeSearch(Map<String, dynamic> data) {
    final Map<String, dynamic> safe = Map<String, dynamic>.from(data);
    // Only globally public content is cached; people results are always online-only.
    safe['users'] = <dynamic>[];
    safe['posts'] = (safe['posts'] as List<dynamic>? ?? <dynamic>[])
        .where(_isPublicContent)
        .toList();
    safe['moments'] = (safe['moments'] as List<dynamic>? ?? <dynamic>[])
        .where(_isPublicContent)
        .toList();
    return safe;
  }

  Future<void> _saveCache(String key, Map<String, dynamic> value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(<String, dynamic>{
      'saved_at': DateTime.now().toUtc().toIso8601String(),
      'value': value,
    }));
    const String indexKey = 'connectly_discovery_cache_index';
    final List<String> keys = prefs.getStringList(indexKey) ?? <String>[];
    keys.remove(key);
    keys.insert(0, key);
    while (keys.length > 20) {
      await prefs.remove(keys.removeLast());
    }
    await prefs.setStringList(indexKey, keys);
  }

  Future<Map<String, dynamic>?> _readCache(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final Map<String, dynamic> envelope = jsonDecode(raw) as Map<String, dynamic>;
      final DateTime savedAt = DateTime.parse(envelope['saved_at'] as String);
      if (DateTime.now().toUtc().difference(savedAt).inHours >= 12) {
        await prefs.remove(key);
        return null;
      }
      return Map<String, dynamic>.from(envelope['value'] as Map<Object?, Object?>);
    } catch (_) {
      await prefs.remove(key);
      return null;
    }
  }
}
