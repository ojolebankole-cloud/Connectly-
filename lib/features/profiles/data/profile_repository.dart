import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class ProfileRepository {
  ProfileRepository(this.client);

  final SupabaseClient client;
  String? get currentUserId => client.auth.currentUser?.id;

  Future<Map<String, dynamic>?> getProfile(String userId) async => client
      .from('profiles')
      .select('id, username, display_name, bio, avatar_path, cover_path, is_private, is_verified, verified_at, website, location, created_at')
      .eq('id', userId)
      .maybeSingle();

  Future<Map<String, dynamic>?> findByUsername(String username) async => client
      .from('profiles')
      .select('id, username, display_name, bio, avatar_path, cover_path, is_private, is_verified, website, location')
      .eq('username', username.trim().replaceFirst('@', '').toLowerCase())
      .maybeSingle();

  Future<List<Map<String, dynamic>>> searchProfiles(String query) async {
    final String term = query.trim().replaceFirst('@', '').replaceAll(RegExp(r'[^a-zA-Z0-9_ ]'), '');
    if (term.length < 2) return <Map<String, dynamic>>[];
    final List<dynamic> rows = await client
        .from('profiles')
        .select('id, username, display_name, bio, avatar_path, is_verified, is_private')
        .or('username.ilike.%$term%,display_name.ilike.%$term%')
        .neq('id', currentUserId ?? '')
        .limit(25);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> updateProfile({
    required String displayName,
    required String username,
    required String bio,
    required String website,
    required String location,
    required bool isPrivate,
  }) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in to edit your profile.');
    await client.from('profiles').update(<String, dynamic>{
      'display_name': displayName.trim(),
      'username': username.trim().toLowerCase().replaceFirst('@', ''),
      'bio': bio.trim(),
      'website': website.trim().isEmpty ? null : website.trim(),
      'location': location.trim().isEmpty ? null : location.trim(),
      'is_private': isPrivate,
    }).eq('id', id);
  }

  Future<String> uploadProfileImage({
    required Uint8List bytes,
    required String fileName,
    required String kind,
  }) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in to upload profile images.');
    if (kind != 'avatar' && kind != 'cover') throw ArgumentError.value(kind, 'kind');
    if (bytes.length > 10 * 1024 * 1024) throw ArgumentError('Images must be 10 MB or smaller.');
    final String extension = fileName.split('.').last.toLowerCase();
    final String mime = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => throw ArgumentError('Choose a JPG, PNG or WebP image.'),
    };
    final String path = '$id/$kind-${DateTime.now().microsecondsSinceEpoch}.$extension';
    await client.storage.from('profile-media').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mime, upsert: false),
    );
    final String publicUrl = client.storage.from('profile-media').getPublicUrl(path);
    await client.from('profiles').update(<String, dynamic>{
      kind == 'avatar' ? 'avatar_path' : 'cover_path': path,
    }).eq('id', id);
    return publicUrl;
  }

  String? publicImageUrl(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    return client.storage.from('profile-media').getPublicUrl(path);
  }

  Future<void> follow(String targetId) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in to follow people.');
    await client.from('user_follows').insert(<String, dynamic>{'follower_id': id, 'followed_id': targetId});
  }

  Future<void> unfollow(String targetId) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in first.');
    await client.from('user_follows').delete().eq('follower_id', id).eq('followed_id', targetId);
  }

  Future<void> removeFollower(String followerId) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in first.');
    await client.from('user_follows').delete().eq('follower_id', followerId).eq('followed_id', id);
  }

  Future<void> acceptFollowRequest(String followerId) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in first.');
    await client.from('user_follows').update(<String, dynamic>{'status': 'accepted'}).eq('follower_id', followerId).eq('followed_id', id).eq('status', 'pending');
  }

  Future<List<Map<String, dynamic>>> getFollowRequests() async {
    final String? id = currentUserId;
    if (id == null) return <Map<String, dynamic>>[];
    final List<dynamic> rows = await client.from('user_follows')
        .select('follower_id, created_at, profiles!user_follows_follower_id_fkey(id, username, display_name, avatar_path, is_verified)')
        .eq('followed_id', id).eq('status', 'pending').order('created_at', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> getConnections(String userId, {required bool followers}) async {
    final String column = followers ? 'followed_id' : 'follower_id';
    final String relation = followers ? 'follower_id' : 'followed_id';
    final List<dynamic> rows = await client.from('user_follows')
        .select('$relation, profiles!${followers ? 'user_follows_follower_id_fkey' : 'user_follows_followed_id_fkey'}(id, username, display_name, avatar_path, is_verified)')
        .eq(column, userId).eq('status', 'accepted').order('created_at', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> relationship(String targetId) async {
    final String? id = currentUserId;
    if (id == null) return <String, dynamic>{};
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      client.from('user_follows').select('status').eq('follower_id', id).eq('followed_id', targetId).maybeSingle(),
      client.from('user_follows').select('status').eq('follower_id', targetId).eq('followed_id', id).maybeSingle(),
      client.from('user_blocks').select('blocked_id').eq('blocker_id', id).eq('blocked_id', targetId).maybeSingle(),
      client.from('user_restrictions').select('restricted_id').eq('restrictor_id', id).eq('restricted_id', targetId).maybeSingle(),
    ]);
    return <String, dynamic>{'outgoing': results[0], 'incoming': results[1], 'blocked': results[2] != null, 'restricted': results[3] != null};
  }

  Future<int> count(String userId, {required bool followers}) async {
    final String column = followers ? 'followed_id' : 'follower_id';
    final response = await client.from('user_follows').select('follower_id').eq(column, userId).eq('status', 'accepted').count(CountOption.exact);
    return response.count ?? 0;
  }

  Future<void> setBlocked(String targetId, bool blocked) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in first.');
    if (blocked) {
      await client.from('user_blocks').insert(<String, dynamic>{'blocker_id': id, 'blocked_id': targetId});
    } else {
      await client.from('user_blocks').delete().eq('blocker_id', id).eq('blocked_id', targetId);
    }
  }

  Future<void> setRestricted(String targetId, bool restricted) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in first.');
    if (restricted) {
      await client.from('user_restrictions').insert(<String, dynamic>{'restrictor_id': id, 'restricted_id': targetId});
    } else {
      await client.from('user_restrictions').delete().eq('restrictor_id', id).eq('restricted_id', targetId);
    }
  }

  Future<List<Map<String, dynamic>>> getModeratedUsers({required bool blocked}) async {
    final String? id = currentUserId;
    if (id == null) return <Map<String, dynamic>>[];
    final String table = blocked ? 'user_blocks' : 'user_restrictions';
    final String owner = blocked ? 'blocker_id' : 'restrictor_id';
    final String target = blocked ? 'blocked_id' : 'restricted_id';
    final List<dynamic> rows = await client.from(table)
        .select('$target, profiles!${blocked ? 'user_blocks_blocked_id_fkey' : 'user_restrictions_restricted_id_fkey'}(id, username, display_name, avatar_path)')
        .eq(owner, id).order('created_at', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> submitVerificationRequest(String reason) async {
    final String? id = currentUserId;
    if (id == null) throw AuthException('Sign in first.');
    await client.from('verification_requests').insert(<String, dynamic>{'user_id': id, 'reason': reason.trim()});
  }
}
