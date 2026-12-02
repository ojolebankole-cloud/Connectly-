import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../../design_system/components/connectly_avatar.dart';
import '../../../design_system/components/connectly_card.dart';
import '../../feed/domain/feed_providers.dart';

class DiscoveryPostDetailPage extends ConsumerStatefulWidget {
  const DiscoveryPostDetailPage({super.key, required this.postId});
  final String postId;

  @override
  ConsumerState<DiscoveryPostDetailPage> createState() => _DiscoveryPostDetailPageState();
}

class _DiscoveryPostDetailPageState extends ConsumerState<DiscoveryPostDetailPage> {
  Map<String, dynamic>? _post;
  VideoPlayerController? _video;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final Map<String, dynamic>? post = await ref.read(feedRepositoryProvider).getPostById(widget.postId);
      if (post == null) {
        if (mounted) setState(() { _loading = false; _error = 'This post is no longer available.'; });
        return;
      }
      final List<Map<String, dynamic>> media = (post['post_media'] as List<dynamic>? ?? <dynamic>[])
          .map((dynamic item) => Map<String, dynamic>.from(item as Map<Object?, Object?>))
          .toList();
      if (media.isNotEmpty && media.first['media_type'] == 'video') {
        final String? url = media.first['url'] as String?;
        if (url != null) {
          _video = VideoPlayerController.networkUrl(Uri.parse(url));
          await _video!.initialize();
          await _video!.setLooping(true);
        }
      }
      if (mounted) setState(() { _post = post; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error is PostgrestException ? error.message : error.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> author = Map<String, dynamic>.from(_post?['profiles'] as Map<Object?, Object?>? ?? <String, dynamic>{});
    final String name = author['display_name'] as String? ?? 'Connectly member';
    final String? avatarPath = author['avatar_path'] as String?;
    final String? avatar = avatarPath == null ? null : Supabase.instance.client.storage.from('profile-media').getPublicUrl(avatarPath);
    final List<Map<String, dynamic>> media = (_post?['post_media'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) => Map<String, dynamic>.from(item as Map<Object?, Object?>))
        .toList();
    final Map<String, dynamic>? shared = _post?['shared_post'] as Map<String, dynamic>?;
    return Scaffold(
      appBar: AppBar(title: const Text('Post')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: <Widget>[
                        ConnectlyCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                            Row(children: <Widget>[
                              ConnectlyAvatar(initials: name, image: avatar == null ? null : NetworkImage(avatar), size: 44),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                                Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text('@${author['username'] ?? 'connectly'}', style: Theme.of(context).textTheme.bodySmall),
                              ])),
                              Text(_dateLabel(_post?['created_at'] as String?), style: Theme.of(context).textTheme.labelSmall),
                            ]),
                            if ((_post?['body'] as String? ?? '').isNotEmpty)
                              Padding(padding: const EdgeInsets.only(top: 16), child: SelectableText(_post!['body'] as String)),
                            if (media.isNotEmpty) Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: _buildMedia(media),
                            ),
                            if (_post?['shared_post_id'] != null) Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: ConnectlyCard(
                                variant: ConnectlyCardVariant.subtle,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                                  const Text('Shared post', style: TextStyle(fontWeight: FontWeight.w700)),
                                  if (shared == null)
                                    const Text('The original post is no longer available to this account.')
                                  else ...<Widget>[
                                    Text('@${(shared['profiles'] as Map<String, dynamic>?)?['username'] ?? 'creator'}', style: Theme.of(context).textTheme.labelMedium),
                                    if ((shared['body'] as String? ?? '').isNotEmpty)
                                      Padding(padding: const EdgeInsets.only(top: 8), child: Text(shared['body'] as String)),
                                  ],
                                ]),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _post?['visibility'] == 'followers' ? 'Shared with approved followers' : 'Public post',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }

  Widget _buildMedia(List<Map<String, dynamic>> media) {
    if (media.first['media_type'] == 'video') {
      if (_video?.value.isInitialized != true) {
        return const AspectRatio(aspectRatio: 16 / 9, child: Center(child: CircularProgressIndicator()));
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: _video!.value.aspectRatio,
          child: Stack(alignment: Alignment.center, children: <Widget>[
            VideoPlayer(_video!),
            IconButton.filledTonal(
              onPressed: () {
                if (_video!.value.isPlaying) {
                  unawaited(_video!.pause());
                } else {
                  unawaited(_video!.play());
                }
                setState(() {});
              },
              icon: Icon(_video!.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            Positioned(left: 8, right: 8, bottom: 8, child: VideoProgressIndicator(_video!, allowScrubbing: true)),
          ]),
        ),
      );
    }
    return SizedBox(
      height: 360,
      child: PageView(
        children: media.map((Map<String, dynamic> item) => ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.network(
            item['url'] as String,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => const Center(child: Icon(Icons.broken_image_outlined, size: 42)),
          ),
        )).toList(),
      ),
    );
  }

  String _dateLabel(String? value) {
    final DateTime? date = DateTime.tryParse(value ?? '')?.toLocal();
    if (date == null) return '';
    final Duration age = DateTime.now().difference(date);
    if (age.inDays > 0) return '${age.inDays}d ago';
    if (age.inHours > 0) return '${age.inHours}h ago';
    if (age.inMinutes > 0) return '${age.inMinutes}m ago';
    return 'Just now';
  }
}
