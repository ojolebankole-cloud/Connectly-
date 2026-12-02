import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/story_input_rules.dart';

class StoryRepository {
  StoryRepository(this.client);
  final SupabaseClient client;
  static const String mediaBucket = 'stories-media';
  String? get currentUserId => client.auth.currentUser?.id;

  Future<List<Map<String, dynamic>>> getTray() async {
    if (currentUserId == null) return <Map<String, dynamic>>[];
    final String now = DateTime.now().toUtc().toIso8601String();
    final List<dynamic> rows = await client.from('stories').select('''
      id, author_id, caption, visibility, reply_mode, archive_enabled, created_at, expires_at,
      profiles!stories_author_id_fkey(id, username, display_name, avatar_path, is_verified),
      story_media(id, storage_path, media_type, mime_type, position)
    ''').gt('expires_at', now).order('created_at', ascending: false).limit(250);
    final List<Map<String, dynamic>> stories = rows.cast<Map<String, dynamic>>().reversed.toList();
    if (stories.isEmpty) return stories;
    final List<String> ids = stories.map((Map<String, dynamic> row) => row['id'] as String).toList();
    final List<dynamic> results = await Future.wait<dynamic>(<Future<dynamic>>[
      client.from('story_views').select('story_id').eq('viewer_id', currentUserId!).inFilter('story_id', ids),
      client.from('story_views').select('story_id').inFilter('story_id', ids),
    ]);
    final Set<String> viewed = (results[0] as List<dynamic>).map((dynamic row) => row['story_id'] as String).toSet();
    final Map<String, int> counts = <String, int>{};
    for (final dynamic row in results[1] as List<dynamic>) {
      final String id = row['story_id'] as String;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    for (final Map<String, dynamic> story in stories) {
      story['is_viewed'] = viewed.contains(story['id']);
      story['viewer_count'] = counts[story['id']] ?? 0;
    }
    return stories;
  }

  Future<List<Map<String, dynamic>>> getArchive() async {
    final String? userId = currentUserId;
    if (userId == null) return <Map<String, dynamic>>[];
    final List<dynamic> rows = await client.from('stories').select('''
      id, author_id, caption, visibility, reply_mode, archive_enabled, created_at, expires_at,
      profiles!stories_author_id_fkey(id, username, display_name, avatar_path, is_verified),
      story_media(id, storage_path, media_type, mime_type, position)
    ''').eq('author_id', userId).eq('archive_enabled', true)
      .lte('expires_at', DateTime.now().toUtc().toIso8601String())
      .order('created_at', ascending: false).limit(200);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<String> createStory({required PlatformFile file, required String caption, required String visibility, required String replyMode}) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to share a story.');
    final Uint8List? bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) throw ArgumentError('Could not read this file. Please choose it again.');
    final String extension = file.extension?.toLowerCase() ?? '';
    final bool video = StoryInputRules.videoExtensions.contains(extension);
    final String? mediaError = StoryInputRules.validateMedia(extension: extension, size: bytes.length, isVideo: video);
    if (mediaError != null) throw ArgumentError(mediaError);
    final String? captionError = StoryInputRules.validateCaption(caption);
    if (captionError != null) throw ArgumentError(captionError);
    if (!<String>{'public', 'followers'}.contains(visibility)) throw ArgumentError('Choose a valid story audience.');
    if (!<String>{'everyone', 'followers', 'none'}.contains(replyMode)) throw ArgumentError('Choose a valid reply setting.');
    final Map<String, dynamic> created = await client.from('stories').insert(<String, dynamic>{
      'author_id': userId, 'caption': caption.trim(), 'visibility': visibility,
      'reply_mode': replyMode,
    }).select('id').single();
    final String storyId = created['id'] as String;
    String? uploadedPath;
    try {
      final String mime = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', 'gif' => 'image/gif',
        'mp4' => 'video/mp4', 'mov' => 'video/quicktime', 'webm' => 'video/webm',
        _ => throw ArgumentError('Unsupported story media format.'),
      };
      final String safeName = file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      uploadedPath = '$userId/$storyId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
      await client.storage.from(mediaBucket).uploadBinary(uploadedPath, bytes, fileOptions: FileOptions(contentType: mime, upsert: false));
      await client.from('story_media').insert(<String, dynamic>{
        'story_id': storyId, 'storage_path': uploadedPath, 'media_type': video ? 'video' : 'image',
        'mime_type': mime, 'file_size_bytes': bytes.length, 'position': 0,
      });
      return storyId;
    } catch (_) {
      // Best-effort immediate cleanup. If Storage is temporarily unavailable,
      // the scheduled orphan sweep will reclaim the unreferenced object.
      if (uploadedPath != null) {
        try { await client.storage.from(mediaBucket).remove(<String>[uploadedPath]); } catch (_) { /* retry via cleanup worker */ }
      }
      try { await client.from('stories').delete().eq('id', storyId).eq('author_id', userId); } catch (_) { /* retain original upload error */ }
      rethrow;
    }
  }

  Future<String> mediaUrl(String path, {DateTime? expiresAt, bool allowExpired = false}) {
    int lifetime = 3600;
    if (expiresAt != null && !allowExpired) {
      final int remaining = expiresAt.difference(DateTime.now().toUtc()).inSeconds;
      if (remaining <= 0) throw StateError('This story has expired.');
      lifetime = remaining < 3600 ? remaining : 3600;
    }
    return client.storage.from(mediaBucket).createSignedUrl(path, lifetime);
  }

  Future<void> markViewed(String storyId) async {
    final String? userId = currentUserId;
    if (userId == null) return;
    await client.from('story_views').upsert(<String, dynamic>{'story_id': storyId, 'viewer_id': userId}, onConflict: 'story_id,viewer_id', ignoreDuplicates: true);
  }

  Future<void> react(String storyId, String reaction) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to react.');
    const Set<String> allowed = <String>{'❤️', '😂', '😮', '😢', '👏', '🔥'};
    if (!allowed.contains(reaction)) throw ArgumentError('Unsupported story reaction.');
    await client.from('story_reactions').upsert(<String, dynamic>{'story_id': storyId, 'user_id': userId, 'reaction': reaction}, onConflict: 'story_id,user_id');
  }

  Future<bool> canReplyToStory(Map<String, dynamic> story) async {
    final String? userId = currentUserId;
    if (userId == null || story['author_id'] == userId) return false;
    final String mode = story['reply_mode'] as String? ?? 'everyone';
    if (mode == 'none') return false;
    if (mode == 'everyone') return true;
    final dynamic follow = await client.from('user_follows').select('status')
      .eq('follower_id', userId).eq('followed_id', story['author_id']).eq('status', 'accepted').maybeSingle();
    return follow != null;
  }

  Future<void> reply(String storyId, String body) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to reply.');
    final String text = body.trim();
    if (text.isEmpty || text.length > 1000) throw ArgumentError('Replies must contain 1–1,000 characters.');
    await client.rpc('connectly_create_story_reply', params: <String, dynamic>{'p_story_id': storyId, 'p_body': text});
  }

  Future<List<Map<String, dynamic>>> getViewers(String storyId) async {
    final List<dynamic> rows = await client.from('story_views').select('''
      viewed_at, profiles!story_views_viewer_id_fkey(id, username, display_name, avatar_path, is_verified)
    ''').eq('story_id', storyId).order('viewed_at', ascending: false).limit(500);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> getReplies(String storyId) async {
    final List<dynamic> rows = await client.from('story_replies').select('''
      id, body, created_at, conversation_id, message_id, profiles!story_replies_author_id_fkey(id, username, display_name, avatar_path, is_verified)
    ''').eq('story_id', storyId).order('created_at', ascending: false).limit(300);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> setArchiveEnabled(bool enabled) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in first.');
    await client.from('profiles').update(<String, dynamic>{'story_archive_enabled': enabled}).eq('id', userId);
  }

  Future<void> deleteStory(String storyId) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in first.');
    final List<dynamic> media = await client.from('story_media').select('storage_path').eq('story_id', storyId);
    final List<String> paths = media.map((dynamic row) => row['storage_path'] as String).toList();
    await client.from('stories').delete().eq('id', storyId).eq('author_id', userId);
    if (paths.isNotEmpty) await client.storage.from(mediaBucket).remove(paths);
  }
}
