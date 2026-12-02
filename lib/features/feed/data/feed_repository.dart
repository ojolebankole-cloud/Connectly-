import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/feed_input_rules.dart';
import 'feed_video_processor.dart';

class FeedCursor {
  const FeedCursor(this.createdAt, this.id);
  final DateTime createdAt;
  final String id;
}

class FeedPage {
  const FeedPage({required this.posts, required this.nextCursor});
  final List<Map<String, dynamic>> posts;
  final FeedCursor? nextCursor;
}

class FeedRepository {
  FeedRepository(this.client);
  final SupabaseClient client;
  static const String mediaBucket = 'feed-media';
  String? get currentUserId => client.auth.currentUser?.id;

  Future<FeedPage> getFeed({FeedCursor? cursor, int pageSize = 15}) async {
    if (currentUserId == null) throw AuthException('Sign in to view your feed.');
    var query = client.from('posts').select('''
      id, author_id, body, visibility, shared_post_id, created_at, updated_at,
      profiles!posts_author_id_fkey(id, username, display_name, avatar_path, is_verified),
      post_media(id, storage_path, thumbnail_path, media_type, mime_type, file_size_bytes, width, height, duration_ms, transcode_status, position),
      shared_post:posts!posts_shared_post_id_fkey(id, body, author_id,
        profiles!posts_author_id_fkey(id, username, display_name),
        post_media(id, storage_path, thumbnail_path, media_type, mime_type, file_size_bytes, width, height, duration_ms, transcode_status, position))
    ''');
    if (cursor != null) {
      final String time = cursor.createdAt.toUtc().toIso8601String();
      query = query.or('created_at.lt.$time,and(created_at.eq.$time,id.lt.${cursor.id})');
    }
    final List<dynamic> raw = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(pageSize);
    final List<Map<String, dynamic>> posts = raw.cast<Map<String, dynamic>>();
    if (posts.isEmpty) return const FeedPage(posts: <Map<String, dynamic>>[], nextCursor: null);
    final List<String> ids = posts.map((Map<String, dynamic> p) => p['id'] as String).toList();
    final String userId = currentUserId!;
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      client.from('feed_post_stats').select('post_id,reaction_count,comment_count,share_count,ranking_score').inFilter('post_id', ids),
      client.from('post_reactions').select('post_id,reaction').eq('user_id', userId).inFilter('post_id', ids),
      client.from('saved_posts').select('post_id').eq('user_id', userId).inFilter('post_id', ids),
    ]);
    final Map<String, Map<String, dynamic>> stats = <String, Map<String, dynamic>>{
      for (final dynamic row in results[0] as List<dynamic>) (row['post_id'] as String): row as Map<String, dynamic>,
    };
    final Map<String, String> myReactions = <String, String>{
      for (final dynamic row in results[1] as List<dynamic>) (row['post_id'] as String): row['reaction'] as String,
    };
    final Set<String> savedIds = (results[2] as List<dynamic>).map((dynamic row) => row['post_id'] as String).toSet();
    for (final Map<String, dynamic> post in posts) {
      post['stats'] = stats[post['id']] ?? <String, dynamic>{};
      post['my_reaction'] = myReactions[post['id']];
      post['is_saved'] = savedIds.contains(post['id']);
    }
    final Map<String, dynamic> last = posts.last;
    return FeedPage(
      posts: posts,
      nextCursor: posts.length < pageSize
          ? null
          : FeedCursor(DateTime.parse(last['created_at'] as String), last['id'] as String),
    );
  }

  Future<String> createPost({
    required String body,
    required String visibility,
    required List<PlatformFile> media,
    String? sharedPostId,
  }) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to publish.');
    final String trimmed = body.trim();
    final String? validation = FeedInputRules.validatePost(
      body: trimmed,
      extensions: media.map((PlatformFile file) => file.extension ?? '').toList(),
      sharedPostId: sharedPostId,
    );
    if (validation != null) throw ArgumentError(validation);
    final Map<String, dynamic> row = await client.from('posts').insert(<String, dynamic>{
      'author_id': userId,
      'body': trimmed,
      'visibility': visibility,
      'shared_post_id': sharedPostId,
    }).select('id').single();
    final String postId = row['id'] as String;
    final List<String> uploaded = <String>[];
    try {
      for (int i = 0; i < media.length; i++) {
        final PlatformFile file = media[i];
        final Uint8List? bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) throw ArgumentError('Could not read ${file.name}. Please choose it again.');
        if (bytes.length > FeedInputRules.maximumMediaBytes) throw ArgumentError('${file.name} exceeds the 50 MB limit.');
        final String extension = file.extension?.toLowerCase() ?? '';
        final bool video = <String>{'mp4', 'mov', 'webm'}.contains(extension);
        final String mime = switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          'gif' => 'image/gif',
          'mp4' => 'video/mp4',
          'mov' => 'video/quicktime',
          'webm' => 'video/webm',
          _ => throw ArgumentError('Unsupported media format: ${file.name}.'),
        };
        if (video && media.length > 1) throw ArgumentError('Video posts currently support one video per post.');
        if (!video && media.any((PlatformFile f) => <String>{'mp4', 'mov', 'webm'}.contains(f.extension?.toLowerCase()))) {
          throw ArgumentError('A post cannot mix video and images.');
        }
        final String safeName = file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        PreparedFeedVideo? preparedVideo;
        if (video) {
          try {
            preparedVideo = await const FeedVideoProcessor().prepare(file);
          } catch (_) {
            // A valid source video must still publish if local poster extraction
            // is unavailable on a particular device or codec.
            preparedVideo = const PreparedFeedVideo();
          }
        }
        final String path = '$userId/$postId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
        await client.storage.from(mediaBucket).uploadBinary(path, bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false));
        uploaded.add(path);
        String? thumbnailPath;
        if (video && preparedVideo?.thumbnailBytes != null) {
          final String candidatePosterPath = '$userId/$postId/${DateTime.now().microsecondsSinceEpoch}_poster.jpg';
          try {
            await client.storage.from(mediaBucket).uploadBinary(
              candidatePosterPath,
              preparedVideo!.thumbnailBytes!,
              fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
            );
            thumbnailPath = candidatePosterPath;
            uploaded.add(candidatePosterPath);
          } catch (_) {
            // Poster upload is non-blocking; the video remains publishable and
            // the server-side poster can be used after adaptive processing.
            thumbnailPath = null;
          }
        }
        await client.from('post_media').insert(<String, dynamic>{
          'post_id': postId,
          'storage_path': path,
          'thumbnail_path': thumbnailPath,
          'media_type': video ? 'video' : 'image',
          'mime_type': mime,
          'file_size_bytes': bytes.length,
          'width': preparedVideo?.width,
          'height': preparedVideo?.height,
          'duration_ms': preparedVideo?.durationMs,
          'transcode_status': video ? 'queued' : 'not_required',
          'position': i,
        });
      }
      return postId;
    } catch (_) {
      if (uploaded.isNotEmpty) await client.storage.from(mediaBucket).remove(uploaded);
      await client.from('posts').delete().eq('id', postId);
      rethrow;
    }
  }

  Future<void> editPost(String postId, String body, String visibility) async {
    final Map<String, dynamic>? current = await client.from('posts').select('shared_post_id').eq('id', postId).maybeSingle();
    if (body.trim().isEmpty && current?['shared_post_id'] == null && (await client.from('post_media').select('id').eq('post_id', postId).limit(1)).isEmpty) {
      throw ArgumentError('A post must contain text or media.');
    }
    if (body.trim().length > 5000) throw ArgumentError('Posts can contain up to 5,000 characters.');
    await client.from('posts').update(<String, dynamic>{'body': body.trim(), 'visibility': visibility, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', postId).eq('author_id', currentUserId!);
  }

  Future<void> deletePost(String postId) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to delete a post.');
    // The database transaction removes the post and its relational children,
    // while an AFTER DELETE trigger queues original, poster and Stream assets
    // for Storage/provider deletion. Reposts are detached, not silently erased.
    await client.rpc('connectly_delete_post', params: <String, dynamic>{'p_post_id': postId});
  }

  Future<void> react(String postId, String? reaction) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to react.');
    if (reaction == null) {
      await client.from('post_reactions').delete().eq('post_id', postId).eq('user_id', userId);
    } else {
      await client.from('post_reactions').upsert(<String, dynamic>{'post_id': postId, 'user_id': userId, 'reaction': reaction, 'updated_at': DateTime.now().toUtc().toIso8601String()});
    }
  }

  Future<List<Map<String, dynamic>>> getComments(String postId) async {
    final List<dynamic> rows = await client.from('post_comments').select('''
      id, post_id, author_id, parent_comment_id, body, created_at, updated_at,
      profiles!post_comments_author_id_fkey(id, username, display_name, avatar_path, is_verified)
    ''').eq('post_id', postId).order('created_at', ascending: true);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> addComment(String postId, String body, {String? parentCommentId}) async {
    final String? userId = currentUserId;
    final String value = body.trim();
    if (userId == null) throw AuthException('Sign in to comment.');
    final String? validation = FeedInputRules.validateComment(value);
    if (validation != null) throw ArgumentError(validation);
    await client.from('post_comments').insert(<String, dynamic>{'post_id': postId, 'author_id': userId, 'parent_comment_id': parentCommentId, 'body': value});
  }

  Future<void> editComment(String commentId, String body) async {
    final String value = body.trim();
    final String? validation = FeedInputRules.validateComment(value);
    if (validation != null) throw ArgumentError(validation);
    await client.from('post_comments').update(<String, dynamic>{'body': value, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', commentId).eq('author_id', currentUserId!);
  }

  Future<void> deleteComment(String commentId) async {
    await client.from('post_comments').delete().eq('id', commentId).eq('author_id', currentUserId!);
  }

  Future<void> sharePost(String postId, {String note = ''}) async {
    await createPost(body: note, visibility: 'public', media: <PlatformFile>[], sharedPostId: postId);
  }

  Future<void> toggleSaved(String postId, bool saved) async {
    final String? userId = currentUserId;
    if (userId == null) throw AuthException('Sign in to save posts.');
    if (saved) {
      await client.from('saved_posts').delete().eq('user_id', userId).eq('post_id', postId);
    } else {
      await client.from('saved_posts').insert(<String, dynamic>{'user_id': userId, 'post_id': postId});
    }
  }

  Future<List<Map<String, dynamic>>> getSavedPosts({int limit = 30}) async {
    final String? userId = currentUserId;
    if (userId == null) return <Map<String, dynamic>>[];
    final List<dynamic> rows = await client.from('saved_posts').select('''
      created_at, posts!saved_posts_post_id_fkey(id, author_id, body, visibility, created_at, updated_at,
      profiles!posts_author_id_fkey(id, username, display_name, avatar_path, is_verified),
      post_media(id, storage_path, thumbnail_path, media_type, mime_type, file_size_bytes, width, height, duration_ms, transcode_status, position))
    ''').eq('user_id', userId).order('created_at', ascending: false).limit(limit);
    return rows.cast<Map<String, dynamic>>()
        .map((Map<String, dynamic> row) => row['posts'])
        .whereType<Map<String, dynamic>>()
        .toList();
  }


  Future<Map<String, dynamic>?> getPostById(String postId) async {
    if (currentUserId == null) throw AuthException('Sign in to view this post.');
    final Map<String, dynamic>? row = await client.from('posts').select('''
      id, author_id, body, visibility, shared_post_id, created_at, updated_at,
      profiles!posts_author_id_fkey(id, username, display_name, avatar_path, is_verified),
      post_media(id, storage_path, thumbnail_path, media_type, mime_type, file_size_bytes, width, height, duration_ms, transcode_status, position),
      shared_post:posts!posts_shared_post_id_fkey(
        id, body, author_id,
        profiles!posts_author_id_fkey(id, username, display_name),
        post_media(id, storage_path, thumbnail_path, media_type, mime_type, file_size_bytes, width, height, duration_ms, transcode_status, position)
      )
    ''').eq('id', postId).maybeSingle();
    if (row == null) return null;
    final List<dynamic> media = row['post_media'] as List<dynamic>? ?? <dynamic>[];
    final List<Map<String, dynamic>> resolved = <Map<String, dynamic>>[];
    for (final dynamic raw in media) {
      final Map<String, dynamic> item = Map<String, dynamic>.from(raw as Map<Object?, Object?>);
      item['url'] = await mediaUrl(item['storage_path'] as String);
      resolved.add(item);
    }
    resolved.sort((Map<String, dynamic> left, Map<String, dynamic> right) =>
        (left['position'] as int? ?? 0).compareTo(right['position'] as int? ?? 0));
    row['post_media'] = resolved;
    final Map<String, dynamic>? shared = row['shared_post'] as Map<String, dynamic>?;
    if (shared != null) {
      final List<dynamic> sharedMedia = shared['post_media'] as List<dynamic>? ?? <dynamic>[];
      final List<Map<String, dynamic>> resolvedShared = <Map<String, dynamic>>[];
      for (final dynamic raw in sharedMedia) {
        final Map<String, dynamic> item = Map<String, dynamic>.from(raw as Map<Object?, Object?>);
        item['url'] = await mediaUrl(item['storage_path'] as String);
        resolvedShared.add(item);
      }
      resolvedShared.sort((Map<String, dynamic> left, Map<String, dynamic> right) =>
          (left['position'] as int? ?? 0).compareTo(right['position'] as int? ?? 0));
      shared['post_media'] = resolvedShared;
    }
    return row;
  }

  Future<String?> videoPosterUrl(Map<String, dynamic> item) async {
    if (item['transcode_status'] != 'ready') return null;
    try {
      final String platform = Platform.isAndroid ? 'android'
          : Platform.isIOS ? 'ios'
          : Platform.isMacOS ? 'macos'
          : Platform.isWindows ? 'windows'
          : Platform.isLinux ? 'linux' : 'other';
      final response = await client.functions.invoke(
        'connectly-feed-video-playback',
        body: <String, dynamic>{'media_id': item['id'], 'platform': platform},
      );
      final dynamic data = response.data;
      if (data is Map && data['poster_url'] is String && (data['poster_url'] as String).isNotEmpty) {
        return data['poster_url'] as String;
      }
    } catch (_) {
      // A missing provider poster is non-fatal; the player still has MP4 fallback.
    }
    return null;
  }

  Future<String> videoPlaybackUrl(Map<String, dynamic> item) async {
    final String mediaId = item['id'] as String;
    try {
      final String platform = Platform.isAndroid ? 'android'
          : Platform.isIOS ? 'ios'
          : Platform.isMacOS ? 'macos'
          : Platform.isWindows ? 'windows'
          : Platform.isLinux ? 'linux' : 'other';
      final response = await client.functions.invoke(
        'connectly-feed-video-playback',
        body: <String, dynamic>{'media_id': mediaId, 'platform': platform},
      );
      final dynamic data = response.data;
      if (data is Map && data['url'] is String && (data['url'] as String).isNotEmpty) {
        return data['url'] as String;
      }
    } catch (_) {
      // Preserve playback during provider outages by falling back to the
      // private Supabase MP4 object and its short-lived signed URL.
    }
    return mediaUrl(item['storage_path'] as String);
  }

  Future<String> mediaUrl(String path) async {
    return client.storage.from(mediaBucket).createSignedUrl(path, 3600);
  }
}
