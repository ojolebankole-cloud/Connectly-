import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../../design_system/components/connectly_avatar.dart';
import '../../../design_system/components/connectly_card.dart';
import '../../../design_system/components/connectly_states.dart';
import '../../../design_system/layout/connectly_scaffold.dart';
import '../../../design_system/tokens/app_tokens.dart';
import '../../profiles/domain/profile_providers.dart';
import '../../security/presentation/privacy_security_pages.dart';
import '../../stories/presentation/story_pages.dart';
import '../../stories/domain/story_providers.dart';
import '../data/feed_repository.dart';
import '../domain/feed_providers.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final ScrollController _scroll = ScrollController();
  final List<Map<String, dynamic>> _posts = <Map<String, dynamic>>[];
  FeedCursor? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  Object? _error;
  String _feedMode = 'For you';
  int _requestVersion = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_loadFirstPage());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 700 && !_loading && !_loadingMore && _hasMore) {
      unawaited(_loadNextPage());
    }
  }

  Future<void> _loadFirstPage() async {
    ref.invalidate(storiesTrayProvider);
    final int version = ++_requestVersion;
    setState(() { _loading = true; _loadingMore = false; _error = null; _posts.clear(); _cursor = null; _hasMore = true; });
    try {
      final FeedPage page = await ref.read(feedRepositoryProvider).getFeed();
      if (!mounted || version != _requestVersion) return;
      setState(() { _posts.addAll(page.posts); _cursor = page.nextCursor; _hasMore = page.nextCursor != null; _loading = false; _sortPosts(); });
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() { _error = error; _loading = false; });
    }
  }

  Future<void> _loadNextPage() async {
    final int version = _requestVersion;
    if (_cursor == null) { setState(() => _hasMore = false); return; }
    setState(() => _loadingMore = true);
    try {
      final FeedPage page = await ref.read(feedRepositoryProvider).getFeed(cursor: _cursor);
      if (!mounted || version != _requestVersion) return;
      setState(() { _posts.addAll(page.posts); _cursor = page.nextCursor; _hasMore = page.nextCursor != null; _loadingMore = false; _sortPosts(); });
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() { _loadingMore = false; _error = error; });
    }
  }

  void _sortPosts() {
    if (_feedMode == 'For you') {
      _posts.sort((a, b) => ((b['stats'] as Map?)?['ranking_score'] as num? ?? 0).compareTo(((a['stats'] as Map?)?['ranking_score'] as num? ?? 0)));
    } else {
      _posts.sort((a, b) => DateTime.parse(b['created_at'] as String).compareTo(DateTime.parse(a['created_at'] as String)));
    }
  }

  Future<void> _createPost() async {
    final bool? created = await context.push<bool>('/create-post');
    if (created == true) await _loadFirstPage();
  }

  Future<void> _mutate(Future<void> Function() action) async {
    try { await action(); await _loadFirstPage(); }
    catch (error) { if (mounted) _message(error.toString()); }
  }

  void _message(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider).valueOrNull;
    final bool wide = MediaQuery.sizeOf(context).width >= AppTokens.expandedBreakpoint;
    return ConnectlyScaffold(
      title: 'Home', selectedIndex: 0, onDestinationSelected: (int index) {
        if (index == 1) context.go('/moments');
        else if (index == 2) context.go('/messages');
        else if (index == 4) context.push('/profile');
        else if (index == 3) context.go('/communities');
      },
      actions: <Widget>[
        IconButton(tooltip: 'Search Connectly', onPressed: () => context.push('/search'), icon: const Icon(Icons.search_rounded)),
        IconButton(tooltip: 'Saved posts', onPressed: () => context.push('/saved-posts'), icon: const Icon(Icons.bookmark_border_rounded)),
        IconButton(tooltip: 'Find people', onPressed: () => context.push('/find-people'), icon: const Icon(Icons.person_search_outlined)),
        IconButton(tooltip: 'My profile', onPressed: () => context.push('/profile'), icon: const Icon(Icons.account_circle_outlined)),
      ],
      floatingActionButton: FloatingActionButton.extended(onPressed: _createPost, icon: const Icon(Icons.edit_rounded), label: const Text('Create post')),
      body: RefreshIndicator(
        onRefresh: _loadFirstPage,
        child: ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 18, wide ? 28 : 14, 110),
          children: <Widget>[
            Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
              const _FeedHeader(),
              const SizedBox(height: 14),
              const StoriesTray(),
              const SizedBox(height: 16),
              _ComposerPrompt(profile: profile, onTap: _createPost),
              const SizedBox(height: 18),
              Row(children: <Widget>[
                Expanded(child: Text('Your feed', style: Theme.of(context).textTheme.headlineSmall)),
                PopupMenuButton<String>(initialValue: _feedMode, onSelected: (String value) { setState(() { _feedMode = value; _sortPosts(); }); }, itemBuilder: (context) => const <PopupMenuEntry<String>>[
                  PopupMenuItem(value: 'For you', child: Text('For you')),
                  PopupMenuItem(value: 'Latest', child: Text('Latest')),
                ], child: Chip(avatar: const Icon(Icons.tune_rounded, size: 17), label: Text(_feedMode))),
              ]),
              if (_feedMode == 'For you') Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Recent posts with more conversation and activity get a gentle boost.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
              if (_loading && _posts.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
              if (_error != null && _posts.isEmpty) ConnectlyErrorState(message: _error.toString(), onRetry: _loadFirstPage),
              if (!_loading && _posts.isEmpty && _error == null) const _EmptyFeed(),
              for (final Map<String, dynamic> post in _posts)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: FeedPostCard(
                  key: ValueKey<String>(post['id'] as String), post: post,
                  onChanged: _loadFirstPage,
                  onEdit: () async { await _editPost(post); },
                  onDelete: () => _confirmDelete(post),
                )),
              if (_loadingMore) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (!_hasMore && _posts.isNotEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('You’re all caught up.', style: Theme.of(context).textTheme.bodySmall))),
              if (_error != null && _posts.isNotEmpty) TextButton(onPressed: _loadNextPage, child: const Text('Could not load more. Try again')),
            ]))),
          ],
        ),
      ),
    );
  }

  Future<void> _editPost(Map<String, dynamic> post) async {
    final TextEditingController controller = TextEditingController(text: post['body'] as String? ?? '');
    String visibility = post['visibility'] as String? ?? 'public';
    final bool? saved = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
      title: const Text('Edit post'),
      content: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        TextField(controller: controller, minLines: 3, maxLines: 8, maxLength: 5000, decoration: const InputDecoration(hintText: 'What would you like to say?')),
        DropdownButtonFormField<String>(value: visibility, decoration: const InputDecoration(labelText: 'Audience'), items: const <DropdownMenuItem<String>>[
          DropdownMenuItem(value: 'public', child: Text('Public')),
          DropdownMenuItem(value: 'followers', child: Text('Followers')),
        ], onChanged: (value) { if (value != null) setDialogState(() => visibility = value); }),
      ]),
      actions: <Widget>[TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save'))],
    )));
    if (saved == true) await _mutate(() => ref.read(feedRepositoryProvider).editPost(post['id'] as String, controller.text, visibility));
    controller.dispose();
  }

  Future<void> _confirmDelete(Map<String, dynamic> post) async {
    final bool? confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Delete this post?'), content: const Text('This permanently removes the post, its media references, reactions and comments.'),
      actions: <Widget>[TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep post')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete'))],
    ));
    if (confirmed == true) await _mutate(() => ref.read(feedRepositoryProvider).deletePost(post['id'] as String));
  }
}

class _FeedHeader extends StatelessWidget {
  const _FeedHeader();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
    Text('Connectly', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1)),
    Text('One Platform. Endless Possibilities.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  ]);
}

class _ComposerPrompt extends StatelessWidget {
  const _ComposerPrompt({required this.profile, required this.onTap});
  final Map<String, dynamic>? profile;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final String? avatar = profile?['avatar_path'] as String?;
    final String name = profile?['display_name'] as String? ?? 'Share something';
    final String? url = avatar == null ? null : Supabase.instance.client.storage.from('profile-media').getPublicUrl(avatar);
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(20), child: ConnectlyCard(child: Row(children: <Widget>[
      ConnectlyAvatar(initials: name, image: url == null ? null : NetworkImage(url), size: 44), const SizedBox(width: 12),
      Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: .55), borderRadius: BorderRadius.circular(24)), child: const Text('What’s on your mind?'))),
      const SizedBox(width: 8), Icon(Icons.add_photo_alternate_outlined, color: Theme.of(context).colorScheme.primary),
    ])));
  }
}

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed();
  @override
  Widget build(BuildContext context) => ConnectlyCard(child: Padding(padding: const EdgeInsets.symmetric(vertical: 26), child: Column(children: <Widget>[
    Icon(Icons.forum_outlined, size: 42, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 12),
    Text('Your story starts here', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 6),
    Text('Create your first post or follow people to fill your feed with ideas, updates and moments.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
  ])));
}

class FeedPostCard extends ConsumerStatefulWidget {
  const FeedPostCard({super.key, required this.post, required this.onChanged, required this.onEdit, required this.onDelete});
  final Map<String, dynamic> post;
  final Future<void> Function() onChanged;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  @override
  ConsumerState<FeedPostCard> createState() => _FeedPostCardState();
}

class _FeedPostCardState extends ConsumerState<FeedPostCard> {
  bool _busy = false;
  bool _saved = false;
  String? _reaction;
  @override
  void initState() { super.initState(); _reaction = widget.post['my_reaction'] as String?; _saved = widget.post['is_saved'] == true; }
  @override
  void didUpdateWidget(covariant FeedPostCard oldWidget) { super.didUpdateWidget(oldWidget); _reaction = widget.post['my_reaction'] as String?; _saved = widget.post['is_saved'] == true; }
  Map<String, dynamic> get author => (widget.post['profiles'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  List<Map<String, dynamic>> get media => ((widget.post['post_media'] as List?) ?? const <dynamic>[]).cast<Map<String, dynamic>>();
  Map<String, dynamic> get stats => (widget.post['stats'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  String get postId => widget.post['id'] as String;
  bool get mine => widget.post['author_id'] == Supabase.instance.client.auth.currentUser?.id;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await action(); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString()))); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final String name = author['display_name'] as String? ?? 'Connectly member';
    final String? avatarPath = author['avatar_path'] as String?;
    final String? avatarUrl = avatarPath == null ? null : Supabase.instance.client.storage.from('profile-media').getPublicUrl(avatarPath);
    final String? username = author['username'] as String?;
    final DateTime created = DateTime.tryParse(widget.post['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now();
    final int reactions = (stats['reaction_count'] as num?)?.toInt() ?? 0;
    final int comments = (stats['comment_count'] as num?)?.toInt() ?? 0;
    final int shares = (stats['share_count'] as num?)?.toInt() ?? 0;
    return ConnectlyCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
      Row(children: <Widget>[
        InkWell(onTap: () { final String? id = author['id'] as String?; if (id != null) context.push('/profile/$id'); }, child: ConnectlyAvatar(initials: name, image: avatarUrl == null ? null : NetworkImage(avatarUrl), size: 46)),
        const SizedBox(width: 11),
        Expanded(child: InkWell(onTap: () { final String? id = author['id'] as String?; if (id != null) context.push('/profile/$id'); }, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Row(children: <Widget>[Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))), if (author['is_verified'] == true) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.verified_rounded, size: 16, color: Colors.blue))]),
          Text('${username == null ? '' : '@$username · '}${_timeAgo(created)} · ${widget.post['visibility'] == 'followers' ? 'Followers' : 'Public'}', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]))),
        if (mine) PopupMenuButton<String>(onSelected: (value) { if (value == 'edit') widget.onEdit(); if (value == 'delete') widget.onDelete(); if (value == 'save') _saveToggle(); }, itemBuilder: (context) => <PopupMenuEntry<String>>[
          PopupMenuItem(value: 'save', child: ListTile(leading: Icon(_saved ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined), title: Text(_saved ? 'Remove saved post' : 'Save post'))),
          PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit post'))),
          PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Delete post'))),
        ]),
        if (!mine) PopupMenuButton<String>(onSelected: (value) { if (value == 'save') _saveToggle(); if (value == 'report') showContentReportDialog(context, contentType: 'post', contentId: postId, reportedUserId: widget.post['author_id'] as String?); }, itemBuilder: (context) => <PopupMenuEntry<String>>[
          PopupMenuItem(value: 'save', child: ListTile(leading: Icon(_saved ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined), title: Text(_saved ? 'Remove saved post' : 'Save post'))),
          const PopupMenuItem(value: 'report', child: ListTile(leading: Icon(Icons.flag_outlined), title: Text('Report post'))),
        ]),
      ]),
      if ((widget.post['body'] as String? ?? '').trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14, bottom: 8), child: SelectableText(widget.post['body'] as String, style: Theme.of(context).textTheme.bodyLarge)),
      if (widget.post['shared_post'] != null) _SharedPostPreview(post: (widget.post['shared_post'] as Map).cast<String, dynamic>()),
      if (media.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: _PostMediaGrid(items: media)),
      const SizedBox(height: 12),
      Row(children: <Widget>[
        if (reactions > 0) const Icon(Icons.favorite_rounded, size: 15, color: Colors.pink),
        if (reactions > 0) Padding(padding: const EdgeInsets.only(left: 5), child: Text('$reactions', style: Theme.of(context).textTheme.bodySmall)),
        const Spacer(),
        Text('$comments comments  ·  $shares shares', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]),
      const Divider(height: 20),
      Row(children: <Widget>[
        Expanded(child: _ActionButton(icon: _reaction == null ? Icons.thumb_up_alt_outlined : _reactionIcon(_reaction!), label: _reaction == null ? 'Like' : _reaction!.capitalize(), active: _reaction != null, onTap: () => _run(() async { final String? next = _reaction == null ? 'like' : null; await ref.read(feedRepositoryProvider).react(postId, next); setState(() => _reaction = next); await widget.onChanged(); }), onLongPress: _chooseReaction)),
        Expanded(child: _ActionButton(icon: Icons.mode_comment_outlined, label: 'Comment', onTap: _openComments)),
        Expanded(child: _ActionButton(icon: Icons.repeat_rounded, label: 'Share', onTap: _share)),
      ]),
      if (_busy) const LinearProgressIndicator(minHeight: 2),
    ]));
  }

  Future<void> _chooseReaction() async {
    const Map<String, IconData> choices = <String, IconData>{'like': Icons.thumb_up, 'love': Icons.favorite, 'laugh': Icons.sentiment_very_satisfied, 'wow': Icons.sentiment_very_satisfied_outlined, 'sad': Icons.sentiment_dissatisfied, 'angry': Icons.sentiment_very_dissatisfied};
    final String? selected = await showModalBottomSheet<String>(context: context, builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: Wrap(alignment: WrapAlignment.spaceEvenly, spacing: 18, runSpacing: 16, children: choices.entries.map((entry) => IconButton(tooltip: entry.key, iconSize: 30, onPressed: () => Navigator.pop(context, entry.key), icon: Icon(entry.value, color: entry.key == 'love' ? Colors.pink : Theme.of(context).colorScheme.primary))).toList()))));
    if (selected != null) await _run(() async { await ref.read(feedRepositoryProvider).react(postId, selected); setState(() => _reaction = selected); await widget.onChanged(); });
  }

  Future<void> _saveToggle() async {
    await _run(() async { await ref.read(feedRepositoryProvider).toggleSaved(postId, _saved); setState(() => _saved = !_saved); await widget.onChanged(); });
  }

  Future<void> _openComments() async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (context) => CommentsSheet(postId: postId));
    await widget.onChanged();
  }

  Future<void> _share() async {
    final TextEditingController controller = TextEditingController();
    final bool? share = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Share this post'), content: TextField(controller: controller, maxLines: 3, maxLength: 500, decoration: const InputDecoration(hintText: 'Add a thought (optional)')),
      actions: <Widget>[TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Share'))],
    ));
    if (share == true) await _run(() async { await ref.read(feedRepositoryProvider).sharePost(postId, note: controller.text); await widget.onChanged(); });
    controller.dispose();
  }
}

class _SharedPostPreview extends StatelessWidget {
  const _SharedPostPreview({required this.post});
  final Map<String, dynamic> post;
  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> profile = (post['profiles'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    return Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Text('Shared from ${profile['display_name'] ?? 'Connectly member'}', style: Theme.of(context).textTheme.labelMedium), const SizedBox(height: 6), Text(post['body'] as String? ?? 'Shared post', maxLines: 5, overflow: TextOverflow.ellipsis),
      if ((post['post_media'] as List? ?? const <dynamic>[]).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: _PostMediaGrid(items: (post['post_media'] as List).cast<Map<String, dynamic>>())),
    ]));
  }
}

class _PostMediaGrid extends StatelessWidget {
  const _PostMediaGrid({required this.items});
  final List<Map<String, dynamic>> items;
  @override
  Widget build(BuildContext context) {
    final List<Widget> tiles = items.map((item) => _PostMediaTile(item: item, single: items.length == 1)).toList();
    if (tiles.length == 1) return tiles.single;
    return GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, mainAxisSpacing: 5, crossAxisSpacing: 5, childAspectRatio: 1, children: tiles);
  }
}

class _PostMediaTile extends StatefulWidget {
  const _PostMediaTile({required this.item, required this.single});
  final Map<String, dynamic> item;
  final bool single;
  @override
  State<_PostMediaTile> createState() => _PostMediaTileState();
}

class _PostMediaTileState extends State<_PostMediaTile> with WidgetsBindingObserver {
  late Future<String?> _posterUrl;
  VideoPlayerController? _controller;
  String? _playbackUrl;
  late Future<String> _imageUrl;
  bool _starting = false;
  String? _playError;

  bool get _isVideo => widget.item['media_type'] == 'video';
  double get _aspectRatio {
    final int? width = (widget.item['width'] as num?)?.toInt();
    final int? height = (widget.item['height'] as num?)?.toInt();
    if (width != null && height != null && width > 0 && height > 0) {
      return (width / height).clamp(.56, 2.2).toDouble();
    }
    return 16 / 9;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _posterUrl = _loadPoster();
    _imageUrl = FeedRepository(Supabase.instance.client).mediaUrl(widget.item['storage_path'] as String);
  }

  @override
  void didUpdateWidget(covariant _PostMediaTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item['storage_path'] != widget.item['storage_path'] ||
        oldWidget.item['thumbnail_path'] != widget.item['thumbnail_path']) {
      _posterUrl = _loadPoster();
      _imageUrl = FeedRepository(Supabase.instance.client).mediaUrl(widget.item['storage_path'] as String);
      _disposeController();
      _playbackUrl = null;
      _playError = null;
    }
  }

  Future<String?> _loadPoster() async {
    final FeedRepository repository = FeedRepository(Supabase.instance.client);
    final String? path = widget.item['thumbnail_path'] as String?;
    if (path != null && path.isNotEmpty) {
      try { return await repository.mediaUrl(path); } catch (_) { /* Try the transcoded poster below. */ }
    }
    return repository.videoPosterUrl(widget.item);
  }

  Future<void> _startVideo() async {
    final VideoPlayerController? existing = _controller;
    if (existing != null && existing.value.isInitialized) {
      if (existing.value.isPlaying) {
        await existing.pause();
      } else {
        await existing.play();
      }
      if (mounted) setState(() {});
      return;
    }
    if (_starting) return;
    setState(() { _starting = true; _playError = null; });
    VideoPlayerController? created;
    try {
      final String url = await FeedRepository(Supabase.instance.client).videoPlaybackUrl(widget.item);
      _playbackUrl = url;
      created = VideoPlayerController.networkUrl(
        Uri.parse(url),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await created.initialize();
      if (!mounted) {
        await created.dispose();
        return;
      }
      setState(() { _controller = created; _starting = false; });
      await created.play();
    } catch (error) {
      await created?.dispose();
      if (mounted) setState(() { _starting = false; _playError = 'Video could not be played. Tap to retry.'; });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _controller?.value.isPlaying == true) {
      unawaited(_controller!.pause());
    }
  }

  Future<void> _openFullscreen() async {
    final String? url = _playbackUrl;
    if (url == null || !mounted) return;
    await _controller?.pause();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _FeedVideoFullscreen(url: url)));
  }

  void _disposeController() {
    final VideoPlayerController? old = _controller;
    _controller = null;
    if (old != null) unawaited(old.dispose());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double ratio = widget.single && _isVideo ? _aspectRatio : (widget.single ? 16 / 10 : 1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: ratio,
        child: _isVideo ? _buildVideo(context) : FutureBuilder<String>(
          future: _imageUrl,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const ColoredBox(color: Colors.black12, child: Center(child: Icon(Icons.broken_image_outlined)));
            if (!snapshot.hasData) return const ColoredBox(color: Colors.black12, child: Center(child: CircularProgressIndicator()));
            return Image.network(snapshot.data!, fit: BoxFit.cover, width: double.infinity, height: double.infinity,
              errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black12, child: Center(child: Icon(Icons.broken_image_outlined))));
          },
        ),
      ),
    );
  }

  Widget _buildVideo(BuildContext context) {
    final VideoPlayerController? controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      return Stack(fit: StackFit.expand, children: <Widget>[
        ColoredBox(color: Colors.black, child: Center(child: AspectRatio(aspectRatio: controller!.value.aspectRatio, child: VideoPlayer(controller)))),
        Align(alignment: Alignment.bottomCenter, child: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[Colors.transparent, Colors.black87])),
          child: Padding(padding: const EdgeInsets.fromLTRB(8, 24, 8, 4), child: Row(children: <Widget>[
            ValueListenableBuilder<VideoPlayerValue>(valueListenable: controller, builder: (context, value, _) => IconButton(
              visualDensity: VisualDensity.compact, color: Colors.white,
              onPressed: () async { value.isPlaying ? await controller.pause() : await controller.play(); },
              icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded))),
            Expanded(child: VideoProgressIndicator(controller, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white54, backgroundColor: Colors.white24))),
            IconButton(visualDensity: VisualDensity.compact, color: Colors.white, tooltip: 'Full screen',
              onPressed: _openFullscreen,
              icon: const Icon(Icons.fullscreen_rounded)),
          ])),
        )),
      ]);
    }

    return Stack(fit: StackFit.expand, children: <Widget>[
      FutureBuilder<String?>(future: _posterUrl, builder: (context, snapshot) {
        final String? poster = snapshot.data;
        if (poster == null) return const ColoredBox(color: Color(0xFF151515));
        return Image.network(poster, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF151515)));
      }),
      ColoredBox(color: Colors.black.withValues(alpha: .28)),
      Center(child: _starting
          ? const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
          : IconButton.filledTonal(
              tooltip: 'Play video',
              style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: .58), foregroundColor: Colors.white, fixedSize: const Size(68, 68)),
              onPressed: _startVideo,
              icon: const Icon(Icons.play_arrow_rounded, size: 42))),
      if (_playError != null) Positioned(left: 8, right: 8, bottom: 8, child: Text(_playError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12))),
      if (widget.item['transcode_status'] == 'processing')
        Positioned(left: 8, top: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(20)), child: const Row(mainAxisSize: MainAxisSize.min, children: <Widget>[Icon(Icons.auto_awesome, color: Colors.white, size: 13), SizedBox(width: 5), Text('Optimizing', style: TextStyle(color: Colors.white, fontSize: 11))]))),
      if (widget.item['duration_ms'] is num && (widget.item['duration_ms'] as num).toInt() > 0)
        Positioned(right: 8, top: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4), decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(6)), child: Text(_formatDuration((widget.item['duration_ms'] as num).toInt()), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)))),
    ]);
  }

  String _formatDuration(int milliseconds) {
    final int seconds = milliseconds ~/ 1000;
    final String minutes = (seconds ~/ 60).toString();
    final String remainder = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remainder';
  }
}

class _FeedVideoFullscreen extends StatefulWidget {
  const _FeedVideoFullscreen({required this.url});
  final String url;
  @override
  State<_FeedVideoFullscreen> createState() => _FeedVideoFullscreenState();
}

class _FeedVideoFullscreenState extends State<_FeedVideoFullscreen> {
  late final VideoPlayerController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller.initialize().then((_) { if (mounted) setState(() {}); _controller.play(); }).catchError((Object error) { if (mounted) setState(() => _error = 'Video playback is unavailable.'); });
  }

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Video'), actions: <Widget>[
      IconButton(onPressed: () { final bool muted = _controller.value.volume == 0; _controller.setVolume(muted ? 1 : 0); setState(() {}); }, icon: Icon(_controller.value.volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded)),
    ]),
    body: Center(child: _error != null ? Text(_error!, style: const TextStyle(color: Colors.white)) : !_controller.value.isInitialized
      ? const CircularProgressIndicator(color: Colors.white)
      : AspectRatio(aspectRatio: _controller.value.aspectRatio, child: Stack(fit: StackFit.expand, children: <Widget>[
          VideoPlayer(_controller),
          Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.all(16), child: Row(children: <Widget>[
            ValueListenableBuilder<VideoPlayerValue>(valueListenable: _controller, builder: (context, value, _) => IconButton(color: Colors.white, onPressed: () => value.isPlaying ? _controller.pause() : _controller.play(), icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded))),
            Expanded(child: VideoProgressIndicator(_controller, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white54, backgroundColor: Colors.white24))),
          ]))),
        ]))),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onTap, this.active = false, this.onLongPress});
  final IconData icon; final String label; final VoidCallback onTap; final bool active; final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) => GestureDetector(onLongPress: onLongPress, child: TextButton.icon(onPressed: onTap, icon: Icon(icon, size: 18, color: active ? Theme.of(context).colorScheme.primary : null), label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: active ? Theme.of(context).colorScheme.primary : null))));
}

class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({super.key, required this.postId});
  final String postId;
  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final TextEditingController _controller = TextEditingController();
  List<Map<String, dynamic>> _comments = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _sending = false;
  String? _replyTo;
  String? _replyName;
  @override
  void initState() { super.initState(); unawaited(_load()); }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  Future<void> _load() async {
    try { final rows = await ref.read(feedRepositoryProvider).getComments(widget.postId); if (mounted) setState(() { _comments = rows; _loading = false; }); }
    catch (error) { if (mounted) setState(() => _loading = false); }
  }
  Future<void> _send() async {
    if (_controller.text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try { await ref.read(feedRepositoryProvider).addComment(widget.postId, _controller.text, parentCommentId: _replyTo); _controller.clear(); _replyTo = null; _replyName = null; await _load(); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString()))); }
    finally { if (mounted) setState(() => _sending = false); }
  }
  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> roots = _comments.where((c) => c['parent_comment_id'] == null).toList();
    return SizedBox(height: MediaQuery.sizeOf(context).height * .82, child: Column(children: <Widget>[
      Padding(padding: const EdgeInsets.all(18), child: Row(children: <Widget>[Text('Comments', style: Theme.of(context).textTheme.titleLarge), const Spacer(), Text('${_comments.length}', style: Theme.of(context).textTheme.bodySmall), IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))])),
      const Divider(height: 1),
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : roots.isEmpty ? const Center(child: Text('Be the first to comment.')) : ListView.builder(itemCount: roots.length, itemBuilder: (context, index) {
        final Map<String, dynamic> root = roots[index];
        final List<Map<String, dynamic>> replies = _comments.where((c) => c['parent_comment_id'] == root['id']).toList();
        return Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          _CommentTile(comment: root, onReply: () => setState(() { _replyTo = root['id'] as String; _replyName = (root['profiles'] as Map?)?['display_name'] as String? ?? 'this person'; })),
          for (final reply in replies) Padding(padding: const EdgeInsets.only(left: 44, top: 10), child: _CommentTile(comment: reply, onReply: () => setState(() { _replyTo = root['id'] as String; _replyName = (root['profiles'] as Map?)?['display_name'] as String? ?? 'this person'; }))),
        ]));
      })),
      if (_replyTo != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Row(children: <Widget>[Expanded(child: Text('Replying to $_replyName', style: Theme.of(context).textTheme.bodySmall)), TextButton(onPressed: () => setState(() { _replyTo = null; _replyName = null; }), child: const Text('Cancel'))])),
      Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + MediaQuery.viewInsetsOf(context).bottom), child: Row(children: <Widget>[
        Expanded(child: TextField(controller: _controller, minLines: 1, maxLines: 4, maxLength: 2000, decoration: InputDecoration(hintText: _replyTo == null ? 'Write a comment…' : 'Write a reply…', counterText: '', border: OutlineInputBorder(borderRadius: BorderRadius.circular(24))))),
        const SizedBox(width: 8), IconButton.filled(onPressed: _sending ? null : _send, icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded)),
      ])),
    ]));
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment, required this.onReply});
  final Map<String, dynamic> comment; final VoidCallback onReply;
  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> profile = (comment['profiles'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final String name = profile['display_name'] as String? ?? 'Connectly member';
    final String? avatar = profile['avatar_path'] as String?;
    final String? url = avatar == null ? null : Supabase.instance.client.storage.from('profile-media').getPublicUrl(avatar);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      ConnectlyAvatar(initials: name, image: url == null ? null : NetworkImage(url), size: 34), const SizedBox(width: 9),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Container(padding: const EdgeInsets.all(11), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: .55), borderRadius: BorderRadius.circular(14)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text(name, style: Theme.of(context).textTheme.labelLarge), const SizedBox(height: 3), Text(comment['body'] as String)])),
        TextButton(onPressed: onReply, child: const Text('Reply', style: TextStyle(fontSize: 12))),
      ])),
    ]);
  }
}

class CreatePostPage extends ConsumerStatefulWidget {
  const CreatePostPage({super.key});
  @override
  ConsumerState<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends ConsumerState<CreatePostPage> {
  final TextEditingController _body = TextEditingController();
  final List<PlatformFile> _media = <PlatformFile>[];
  String _visibility = 'public';
  bool _publishing = false;
  String? _error;
  @override
  void dispose() { _body.dispose(); super.dispose(); }
  Future<void> _pickImages() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true, withData: true);
    if (result == null) return;
    if (result.files.length + _media.length > 10) { setState(() => _error = 'You can attach up to 10 images.'); return; }
    setState(() { _media.addAll(result.files); _error = null; });
  }
  Future<void> _pickVideo() async {
    if (_media.isNotEmpty) { setState(() => _error = 'Remove existing media before adding a video.'); return; }
    final FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.video, withData: true);
    if (result == null) return;
    setState(() { _media.addAll(result.files.take(1)); _error = null; });
  }
  Future<void> _publish() async {
    setState(() { _publishing = true; _error = null; });
    try {
      await ref.read(feedRepositoryProvider).createPost(body: _body.text, visibility: _visibility, media: _media);
      if (mounted) context.pop(true);
    } catch (error) { if (mounted) setState(() => _error = error.toString()); }
    finally { if (mounted) setState(() => _publishing = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Create a post'), actions: <Widget>[TextButton(onPressed: _publishing ? null : _publish, child: _publishing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Publish'))]),
    body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: ListView(padding: const EdgeInsets.all(20), children: <Widget>[
      Row(children: <Widget>[const Icon(Icons.edit_note_rounded, size: 30), const SizedBox(width: 10), Text('Share with your people', style: Theme.of(context).textTheme.titleLarge)]),
      const SizedBox(height: 18),
      TextField(controller: _body, autofocus: true, minLines: 5, maxLines: 12, maxLength: 5000, decoration: const InputDecoration(hintText: 'What’s happening? Share an update, an idea or a moment…', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: _visibility, decoration: const InputDecoration(labelText: 'Who can see this post?', border: OutlineInputBorder()), items: const <DropdownMenuItem<String>>[
        DropdownMenuItem(value: 'public', child: Text('Public')),
        DropdownMenuItem(value: 'followers', child: Text('Followers only')),
      ], onChanged: (value) { if (value != null) setState(() => _visibility = value); }),
      const SizedBox(height: 16),
      Wrap(spacing: 10, runSpacing: 10, children: <Widget>[
        OutlinedButton.icon(onPressed: _pickImages, icon: const Icon(Icons.photo_library_outlined), label: const Text('Add photos')),
        OutlinedButton.icon(onPressed: _pickVideo, icon: const Icon(Icons.video_library_outlined), label: const Text('Add video')),
      ]),
      if (_media.isNotEmpty) ...<Widget>[
        const SizedBox(height: 14), Text('${_media.length} attachment${_media.length == 1 ? '' : 's'}', style: Theme.of(context).textTheme.titleSmall),
        for (int i = 0; i < _media.length; i++) ListTile(leading: Icon(_media[i].extension != null && <String>{'mp4','mov','webm'}.contains(_media[i].extension!.toLowerCase()) ? Icons.movie_outlined : Icons.image_outlined), title: Text(_media[i].name, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(_formatBytes(_media[i].size)), trailing: IconButton(onPressed: () => setState(() => _media.removeAt(i)), icon: const Icon(Icons.close))),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      const SizedBox(height: 22),
      FilledButton.icon(onPressed: _publishing ? null : _publish, icon: const Icon(Icons.send_rounded), label: const Text('Publish post')),
      const SizedBox(height: 10), Text('Images and videos are limited to 50 MB per file. Photos support JPG, PNG, WebP and GIF; videos support MP4, MOV and WebM.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ])))),
  );
}

class SavedPostsPage extends ConsumerStatefulWidget {
  const SavedPostsPage({super.key});
  @override
  ConsumerState<SavedPostsPage> createState() => _SavedPostsPageState();
}
class _SavedPostsPageState extends ConsumerState<SavedPostsPage> {
  late Future<List<Map<String, dynamic>>> _future;
  @override
  void initState() { super.initState(); _future = ref.read(feedRepositoryProvider).getSavedPosts(); }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Saved posts')), body: FutureBuilder<List<Map<String, dynamic>>>(future: _future, builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Text('Could not load saved posts: ${snapshot.error}'));
    final posts = snapshot.data ?? <Map<String, dynamic>>[];
    if (posts.isEmpty) return const Center(child: Text('Posts you save will appear here.'));
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: posts.length, itemBuilder: (context, index) => Padding(padding: const EdgeInsets.only(bottom: 12), child: _SavedPostTile(post: posts[index])));
  }));
}
class _SavedPostTile extends StatelessWidget {
  const _SavedPostTile({required this.post}); final Map<String, dynamic> post;
  @override
  Widget build(BuildContext context) { final Map<String, dynamic> profile = (post['profiles'] as Map?)?.cast<String,dynamic>() ?? <String,dynamic>{}; return ConnectlyCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text(profile['display_name'] as String? ?? 'Connectly member', style: Theme.of(context).textTheme.titleSmall), const SizedBox(height: 8), Text(post['body'] as String? ?? ''), if ((post['post_media'] as List? ?? const []).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: _PostMediaGrid(items: (post['post_media'] as List).cast<Map<String, dynamic>>()))])); }
}

IconData _reactionIcon(String reaction) => switch (reaction) { 'love' => Icons.favorite, 'laugh' => Icons.sentiment_very_satisfied, 'wow' => Icons.sentiment_very_satisfied_outlined, 'sad' => Icons.sentiment_dissatisfied, 'angry' => Icons.sentiment_very_dissatisfied, _ => Icons.thumb_up };
String _timeAgo(DateTime date) { final Duration age = DateTime.now().difference(date); if (age.inMinutes < 1) return 'now'; if (age.inHours < 1) return '${age.inMinutes}m'; if (age.inDays < 1) return '${age.inHours}h'; if (age.inDays < 7) return '${age.inDays}d'; return '${date.day}/${date.month}/${date.year}'; }
String _formatBytes(int bytes) => bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(0)} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
extension on String { String capitalize() => isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}'; }
