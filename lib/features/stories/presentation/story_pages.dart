import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../../../design_system/components/connectly_avatar.dart';
import '../../../design_system/components/connectly_card.dart';
import '../../../design_system/components/connectly_states.dart';
import '../../profiles/data/profile_repository.dart';
import '../../profiles/domain/profile_providers.dart';
import '../../security/presentation/privacy_security_pages.dart';
import '../domain/story_input_rules.dart';
import '../domain/story_providers.dart';

class StoriesTray extends ConsumerWidget {
  const StoriesTray({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Map<String, dynamic>>> value = ref.watch(storiesTrayProvider);
    final Map<String, dynamic>? me = ref.watch(myProfileProvider).valueOrNull;
    return ConnectlyCard(padding: const EdgeInsets.fromLTRB(14, 14, 14, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Row(children: <Widget>[Expanded(child: Text('Stories', style: Theme.of(context).textTheme.titleLarge)), IconButton(tooltip: 'Story archive', onPressed: () => context.push('/story-archive'), icon: const Icon(Icons.archive_outlined))]),
      SizedBox(height: 112, child: value.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => Center(child: Text('Stories unavailable: $error', maxLines: 2, overflow: TextOverflow.ellipsis)),
        data: (List<Map<String, dynamic>> stories) {
          final String? myId = ref.read(storyRepositoryProvider).currentUserId;
          final Map<String, List<Map<String, dynamic>>> grouped = <String, List<Map<String, dynamic>>>{};
          for (final Map<String, dynamic> story in stories) {
            final Map<String, dynamic> profile = _map(story['profiles']);
            final String authorId = profile['id'] as String? ?? story['author_id'] as String;
            grouped.putIfAbsent(authorId, () => <Map<String, dynamic>>[]).add(story);
          }
          final List<MapEntry<String, List<Map<String, dynamic>>>> others = grouped.entries.where((entry) => entry.key != myId).toList();
          others.sort((a, b) {
            final bool aUnseen = a.value.any((Map<String, dynamic> s) => s['is_viewed'] != true);
            final bool bUnseen = b.value.any((Map<String, dynamic> s) => s['is_viewed'] != true);
            if (aUnseen != bUnseen) return aUnseen ? -1 : 1;
            return DateTime.parse(b.value.last['created_at'] as String).compareTo(DateTime.parse(a.value.last['created_at'] as String));
          });
          final List<Map<String, dynamic>> mine = myId == null ? <Map<String, dynamic>>[] : grouped[myId] ?? <Map<String, dynamic>>[];
          return ListView(scrollDirection: Axis.horizontal, children: <Widget>[
            _StoryTrayItem(label: 'Your story', imagePath: me?['avatar_path'] as String?, isOwn: true, hasUnseen: false, onTap: () { if (mine.isEmpty) { context.push('/create-story').then((_) => ref.invalidate(storiesTrayProvider)); } else { _openStories(ref, context, mine, 0); } }, onAdd: () { context.push('/create-story').then((_) => ref.invalidate(storiesTrayProvider)); }),
            for (final MapEntry<String, List<Map<String, dynamic>>> entry in others)
              _StoryTrayItem(label: _displayName(_map(entry.value.first['profiles'])), imagePath: _map(entry.value.first['profiles'])['avatar_path'] as String?, isOwn: false, hasUnseen: entry.value.any((Map<String, dynamic> s) => s['is_viewed'] != true), onTap: () => _openStories(ref, context, entry.value, _firstUnseen(entry.value))),
          ]);
        },
      )),
    ]));
  }

  static int _firstUnseen(List<Map<String, dynamic>> stories) {
    final int index = stories.indexWhere((Map<String, dynamic> story) => story['is_viewed'] != true);
    return index < 0 ? 0 : index;
  }
  static void _openStories(WidgetRef ref, BuildContext context, List<Map<String, dynamic>> stories, int index) {
    context.push('/stories', extra: <String, dynamic>{'stories': stories, 'index': index}).then((_) => ref.invalidate(storiesTrayProvider));
  }
}

class _StoryTrayItem extends ConsumerWidget {
  const _StoryTrayItem({required this.label, required this.imagePath, required this.isOwn, required this.hasUnseen, required this.onTap, this.onAdd});
  final String label;
  final String? imagePath;
  final bool isOwn;
  final bool hasUnseen;
  final VoidCallback onTap;
  final VoidCallback? onAdd;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? url = ref.read(profileRepositoryProvider).publicImageUrl(imagePath);
    return SizedBox(width: 76, child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Column(children: <Widget>[
      Stack(alignment: Alignment.bottomRight, children: <Widget>[
        Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(width: 2.5, color: hasUnseen ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant)), child: ConnectlyAvatar(size: 56, image: url == null ? null : NetworkImage(url), initials: label)),
        if (isOwn) Positioned(right: 0, bottom: 0, child: InkWell(onTap: onAdd ?? onTap, customBorder: const CircleBorder(), child: Container(width: 23, height: 23, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2)), child: const Icon(Icons.add_rounded, size: 17, color: Colors.white)))),
      ]),
      const SizedBox(height: 6), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
    ]))));
  }
}

class StoryCreatePage extends ConsumerStatefulWidget {
  const StoryCreatePage({super.key});
  @override
  ConsumerState<StoryCreatePage> createState() => _StoryCreatePageState();
}
class _StoryCreatePageState extends ConsumerState<StoryCreatePage> {
  final TextEditingController _caption = TextEditingController();
  PlatformFile? _file;
  String _visibility = 'public';
  String _replyMode = 'everyone';
  bool _publishing = false;
  String? _error;
  @override
  void dispose() { _caption.dispose(); super.dispose(); }
  Future<void> _pick() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: <String>['jpg','jpeg','png','webp','gif','mp4','mov','webm'], withData: true);
    if (result == null || result.files.isEmpty) return;
    final PlatformFile selected = result.files.first;
    final String ext = selected.extension ?? '';
    final bool video = StoryInputRules.videoExtensions.contains(ext.toLowerCase());
    final String? error = StoryInputRules.validateMedia(extension: ext, size: selected.size, isVideo: video);
    setState(() { _file = error == null ? selected : null; _error = error; });
  }
  Future<void> _publish() async {
    if (_file == null) { setState(() => _error = 'Choose a photo or video for your story.'); return; }
    setState(() { _publishing = true; _error = null; });
    try {
      await ref.read(storyRepositoryProvider).createStory(file: _file!, caption: _caption.text, visibility: _visibility, replyMode: _replyMode);
      ref.invalidate(storiesTrayProvider);
      if (mounted) context.pop(true);
    } catch (error) { if (mounted) setState(() => _error = error.toString()); }
    finally { if (mounted) setState(() => _publishing = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Create story'), actions: <Widget>[TextButton(onPressed: _publishing ? null : _publish, child: _publishing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Share'))]), body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: ListView(padding: const EdgeInsets.all(20), children: <Widget>[
    Text('A moment that disappears from your story tray after 24 hours.', style: Theme.of(context).textTheme.bodyMedium), const SizedBox(height: 18),
    if (_file == null) InkWell(onTap: _pick, borderRadius: BorderRadius.circular(22), child: Container(height: 260, decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(22), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)), child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[Icon(Icons.add_photo_alternate_outlined, size: 54), SizedBox(height: 12), Text('Choose a photo or video'), SizedBox(height: 4), Text('JPG, PNG, WebP, GIF, MP4, MOV or WebM')]))),
    if (_file != null) ConnectlyCard(child: Row(children: <Widget>[Icon(StoryInputRules.videoExtensions.contains(_file!.extension?.toLowerCase()) ? Icons.videocam_outlined : Icons.image_outlined, size: 34), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text(_file!.name, maxLines: 1, overflow: TextOverflow.ellipsis), Text('${(_file!.size / (1024 * 1024)).toStringAsFixed(1)} MB', style: Theme.of(context).textTheme.bodySmall)])), IconButton(onPressed: () => setState(() => _file = null), icon: const Icon(Icons.close))])),
    const SizedBox(height: 16), TextField(controller: _caption, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Add a caption (optional)', border: OutlineInputBorder())), const SizedBox(height: 14),
    DropdownButtonFormField<String>(value: _visibility, decoration: const InputDecoration(labelText: 'Who can see this story?', border: OutlineInputBorder()), items: const <DropdownMenuItem<String>>[DropdownMenuItem(value: 'public', child: Text('Public (subject to profile privacy)')), DropdownMenuItem(value: 'followers', child: Text('Followers only'))], onChanged: (String? value) { if (value != null) setState(() => _visibility = value); }),
    const SizedBox(height: 14), DropdownButtonFormField<String>(value: _replyMode, decoration: const InputDecoration(labelText: 'Who can reply?', border: OutlineInputBorder()), items: const <DropdownMenuItem<String>>[DropdownMenuItem(value: 'everyone', child: Text('Everyone who can view')), DropdownMenuItem(value: 'followers', child: Text('Accepted followers only')), DropdownMenuItem(value: 'none', child: Text('No replies'))], onChanged: (String? value) { if (value != null) setState(() => _replyMode = value); }),
    if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))), const SizedBox(height: 18), FilledButton.icon(onPressed: _publishing ? null : _publish, icon: const Icon(Icons.send_rounded), label: const Text('Share story')),
    const SizedBox(height: 10), Text('One photo or video per story. Maximum file size: 50 MB. Your story is automatically unavailable to other people after 24 hours. Archived stories remain visible only to you for up to 365 days after they expire.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  ]))));
}

class StoryViewerPage extends ConsumerStatefulWidget {
  const StoryViewerPage({super.key, required this.stories, this.initialIndex = 0});
  final List<Map<String, dynamic>> stories;
  final int initialIndex;
  @override
  ConsumerState<StoryViewerPage> createState() => _StoryViewerPageState();
}
class _StoryViewerPageState extends ConsumerState<StoryViewerPage> {
  late final PageController _pages;
  final Map<String, String> _urls = <String, String>{};
  Timer? _timer;
  int _index = 0;
  double _progress = 0;
  bool _loading = true;
  bool _loadingMedia = false;
  bool _canReply = false;
  bool _paused = false;
  final TextEditingController _reply = TextEditingController();
  @override
  void initState() { super.initState(); _index = widget.stories.isEmpty ? 0 : widget.initialIndex.clamp(0, widget.stories.length - 1).toInt(); _pages = PageController(initialPage: _index); unawaited(_prepare()); }
  @override
  void dispose() { _timer?.cancel(); _pages.dispose(); _reply.dispose(); super.dispose(); }
  Future<void> _prepare() async {
    if (!mounted) return;
    setState(() => _loading = false);
    if (widget.stories.isEmpty) return;
    await _showCurrent();
  }
  Future<void> _showCurrent() async {
    _timer?.cancel(); _progress = 0; _paused = false;
    final Map<String, dynamic> story = widget.stories[_index];
    final List<dynamic> media = story['story_media'] as List<dynamic>? ?? <dynamic>[];
    if (mounted) setState(() => _canReply = false);
    try { final bool allowed = await ref.read(storyRepositoryProvider).canReplyToStory(story); if (mounted) setState(() => _canReply = allowed); } catch (_) { if (mounted) setState(() => _canReply = false); }
    if (media.isNotEmpty) {
      setState(() => _loadingMedia = true);
      try {
        final bool own = story['author_id'] == ref.read(storyRepositoryProvider).currentUserId;
        final DateTime expiresAt = DateTime.parse(story['expires_at'] as String).toUtc();
        final bool archivedOwner = own && !expiresAt.isAfter(DateTime.now().toUtc()) && story['archive_enabled'] == true;
        final String url = await ref.read(storyRepositoryProvider).mediaUrl(media.first['storage_path'] as String, expiresAt: expiresAt, allowExpired: archivedOwner);
        if (!mounted) return;
        _urls[story['id'] as String] = url;
      } catch (error) {
        if (mounted) _message(error.toString());
      } finally {
        if (mounted) setState(() => _loadingMedia = false);
      }
    }
    if (story['author_id'] != ref.read(storyRepositoryProvider).currentUserId) {
      try { await ref.read(storyRepositoryProvider).markViewed(story['id'] as String); }
      catch (error) { if (mounted) _message(error.toString()); }
    }
    if (!mounted) return;
    final bool video = media.isNotEmpty && media.first['media_type'] == 'video';
    const int seconds = 6;
    if (video) return;
    _timer = Timer.periodic(const Duration(milliseconds: 100), (Timer timer) {
      if (!mounted || _paused) return;
      setState(() => _progress = (_progress + .1 / seconds).clamp(0, 1).toDouble());
      if (_progress >= 1) _next();
    });
  }
  void _next() { if (_index < widget.stories.length - 1) { setState(() => _index++); _pages.animateToPage(_index, duration: const Duration(milliseconds: 180), curve: Curves.easeOut); unawaited(_showCurrent()); } else { context.pop(); } }
  void _previous() { if (_index > 0) { setState(() => _index--); _pages.animateToPage(_index, duration: const Duration(milliseconds: 180), curve: Curves.easeOut); unawaited(_showCurrent()); } }
  void _message(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value))); }
  Future<void> _react(String emoji) async { try { await ref.read(storyRepositoryProvider).react(widget.stories[_index]['id'] as String, emoji); _message('Reaction sent $emoji'); } catch (error) { _message(error.toString()); } }
  Future<void> _sendReply() async { try { await ref.read(storyRepositoryProvider).reply(widget.stories[_index]['id'] as String, _reply.text); _reply.clear(); _message('Reply sent.'); } catch (error) { _message(error.toString()); } }
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(backgroundColor: Colors.black, body: Center(child: CircularProgressIndicator()));
    if (widget.stories.isEmpty) return const Scaffold(backgroundColor: Colors.black, body: Center(child: Text('No stories are available.', style: TextStyle(color: Colors.white))));
    final Map<String, dynamic> story = widget.stories[_index];
    final Map<String, dynamic> profile = _map(story['profiles']);
    final bool own = story['author_id'] == ref.read(storyRepositoryProvider).currentUserId;
    return Scaffold(backgroundColor: Colors.black, body: SafeArea(child: Stack(children: <Widget>[
      Positioned.fill(child: PageView(controller: _pages, physics: const NeverScrollableScrollPhysics(), children: widget.stories.map((Map<String, dynamic> item) {
        final String? itemUrl = _urls[item['id'] as String]; final List<dynamic> itemMedia = item['story_media'] as List<dynamic>? ?? <dynamic>[]; final bool itemVideo = itemMedia.isNotEmpty && itemMedia.first['media_type'] == 'video';
        return Container(color: Colors.black, alignment: Alignment.center, child: itemUrl == null ? (widget.stories.indexOf(item) == _index && _loadingMedia ? const CircularProgressIndicator(color: Colors.white) : const Icon(Icons.broken_image_outlined, color: Colors.white, size: 60)) : itemVideo ? _StoryVideoPlayer(key: ValueKey<String>(item['id'] as String), url: itemUrl, active: widget.stories.indexOf(item) == _index, onCompleted: _next, onProgress: (double value) { if (mounted && _index == widget.stories.indexOf(item)) setState(() => _progress = value); }) : GestureDetector(onTapDown: (TapDownDetails details) { final double x = details.localPosition.dx; if (x < MediaQuery.sizeOf(context).width * .32) _previous(); else if (x > MediaQuery.sizeOf(context).width * .68) _next(); else setState(() => _paused = !_paused); }, child: Image.network(itemUrl, fit: BoxFit.contain, width: double.infinity, height: double.infinity, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white, size: 60))));
      }).toList())),
      Positioned(top: 10, left: 12, right: 12, child: Column(children: <Widget>[
        Row(children: <Widget>[Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: _progress, minHeight: 3, backgroundColor: Colors.white24, color: Colors.white))), const SizedBox(width: 8), IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.close, color: Colors.white))]),
        Row(children: <Widget>[ConnectlyAvatar(size: 38, image: _avatar(profile['avatar_path'] as String?, ref), initials: _displayName(profile)), const SizedBox(width: 9), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text(_displayName(profile), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), Text(_timeLabel(story['created_at'] as String), style: const TextStyle(color: Colors.white70, fontSize: 12))])), if (own) IconButton(tooltip: 'Viewers', onPressed: () => context.push('/story-viewers/${story['id']}'), icon: const Icon(Icons.visibility_outlined, color: Colors.white)), if (own) IconButton(tooltip: 'Story replies', onPressed: () => context.push('/story-replies/${story['id']}'), icon: const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white)), if (own) PopupMenuButton<String>(iconColor: Colors.white, onSelected: (String value) async { if (value == 'delete') { await ref.read(storyRepositoryProvider).deleteStory(story['id'] as String); ref.invalidate(storiesTrayProvider); if (mounted) context.pop(); } }, itemBuilder: (_) => const <PopupMenuEntry<String>>[PopupMenuItem(value: 'delete', child: Text('Delete story'))]), if (!own) IconButton(tooltip:'Report story',onPressed:()=>showContentReportDialog(context,contentType:'story',contentId:story['id'] as String,reportedUserId:story['author_id'] as String?),icon:const Icon(Icons.flag_outlined,color:Colors.white))]),
      ])),
      if ((story['caption'] as String? ?? '').isNotEmpty) Positioned(left: 22, right: 22, bottom: own ? 84 : 140, child: Text(story['caption'] as String, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600, shadows: <Shadow>[Shadow(blurRadius: 8, color: Colors.black)]))),
      if (!own) Positioned(left: 12, right: 12, bottom: 12, child: Column(children: <Widget>[
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: <Widget>[for (final String emoji in <String>['❤️','😂','😮','😢','👏','🔥']) IconButton(onPressed: () => _react(emoji), icon: Text(emoji, style: const TextStyle(fontSize: 25)))]),
        if (_canReply) Row(children: <Widget>[Expanded(child: TextField(controller: _reply, style: const TextStyle(color: Colors.white), decoration: InputDecoration(hintText: 'Reply to ${_displayName(profile)}…', hintStyle: const TextStyle(color: Colors.white70), filled: true, fillColor: Colors.white12, border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10)))), const SizedBox(width: 8), IconButton.filled(onPressed: _sendReply, icon: const Icon(Icons.send_rounded))]),
      ])),
    ])));
  }
}

class _StoryVideoPlayer extends StatefulWidget {
  const _StoryVideoPlayer({super.key, required this.url, required this.active, required this.onCompleted, required this.onProgress});
  final String url;
  final bool active;
  final VoidCallback onCompleted;
  final ValueChanged<double> onProgress;
  @override
  State<_StoryVideoPlayer> createState() => _StoryVideoPlayerState();
}
class _StoryVideoPlayerState extends State<_StoryVideoPlayer> {
  late final VideoPlayerController _controller;
  bool _failed = false;
  bool _completed = false;
  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller.addListener(_onUpdate);
    _initialize();
  }
  Future<void> _initialize() async {
    try { await _controller.initialize(); if (!mounted) return; await _controller.setLooping(false); if (widget.active) await _controller.play(); setState(() {}); }
    catch (_) { if (mounted) setState(() => _failed = true); }
  }
  @override
  void didUpdateWidget(covariant _StoryVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active && _controller.value.isInitialized) {
      if (widget.active) { _completed = false; _controller.play(); } else { _controller.pause(); }
    }
  }
  void _onUpdate() {
    if (!_controller.value.isInitialized || !widget.active) return;
    final Duration duration = _controller.value.duration;
    if (duration.inMilliseconds > 0) widget.onProgress((_controller.value.position.inMilliseconds / duration.inMilliseconds).clamp(0, 1).toDouble());
    if (_controller.value.isCompleted && !_completed) { _completed = true; widget.onCompleted(); }
  }
  @override
  void dispose() { _controller.removeListener(_onUpdate); _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (_failed) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[const Text('This video could not be played on this device.', style: TextStyle(color: Colors.white)), const SizedBox(height: 12), OutlinedButton(onPressed: widget.onCompleted, child: const Text('Next story'))]));
    if (!_controller.value.isInitialized) return const Center(child: CircularProgressIndicator(color: Colors.white));
    return GestureDetector(onTap: () { if (_controller.value.isPlaying) { _controller.pause(); } else { _controller.play(); } setState(() {}); }, child: Stack(alignment: Alignment.center, children: <Widget>[
      Center(child: AspectRatio(aspectRatio: _controller.value.aspectRatio, child: VideoPlayer(_controller))),
      if (!_controller.value.isPlaying) const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 70),
    ]));
  }
}

class StoryViewersPage extends ConsumerWidget {
  const StoryViewersPage({super.key, required this.storyId});
  final String storyId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: const Text('Story viewers')), body: FutureBuilder<List<Map<String, dynamic>>>(future: ref.read(storyRepositoryProvider).getViewers(storyId), builder: (BuildContext context, AsyncSnapshot<List<Map<String, dynamic>>> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Text('Could not load viewers: ${snapshot.error}'));
    final List<Map<String, dynamic>> viewers = snapshot.data ?? <Map<String, dynamic>>[];
    if (viewers.isEmpty) return const ConnectlyEmptyState(icon: Icons.visibility_outlined, title: 'No views yet', message: 'When someone watches your story, they will appear here.');
    return ListView.separated(itemCount: viewers.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (BuildContext context, int index) { final Map<String, dynamic> profile = _map(viewers[index]['profiles']); return ListTile(leading: ConnectlyAvatar(image: _avatar(profile['avatar_path'] as String?, ref), initials: _displayName(profile)), title: Text(_displayName(profile)), subtitle: Text('@${profile['username'] ?? 'connectly'}'), trailing: Text(_timeLabel(viewers[index]['viewed_at'] as String))); });
  }));
}

class StoryRepliesPage extends ConsumerWidget {
  const StoryRepliesPage({super.key, required this.storyId});
  final String storyId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: const Text('Story replies')), body: FutureBuilder<List<Map<String, dynamic>>>(future: ref.read(storyRepositoryProvider).getReplies(storyId), builder: (BuildContext context, AsyncSnapshot<List<Map<String, dynamic>>> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Text('Could not load replies: ${snapshot.error}'));
    final List<Map<String, dynamic>> replies = snapshot.data ?? <Map<String, dynamic>>[];
    if (replies.isEmpty) return const ConnectlyEmptyState(icon: Icons.chat_bubble_outline_rounded, title: 'No replies yet', message: 'Replies to this story will appear here.');
    return ListView.separated(itemCount: replies.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (BuildContext context, int index) { final Map<String, dynamic> row = replies[index]; final Map<String, dynamic> profile = _map(row['profiles']); final String? conversationId = row['conversation_id'] as String?; return ListTile(isThreeLine: true, leading: ConnectlyAvatar(image: _avatar(profile['avatar_path'] as String?, ref), initials: _displayName(profile)), title: Text(_displayName(profile)), subtitle: Text(row['body'] as String? ?? ''), trailing: conversationId == null ? Text(_timeLabel(row['created_at'] as String)) : const Icon(Icons.chat_bubble_outline_rounded), onTap: conversationId == null ? null : () => context.push('/chat/$conversationId', extra: profile)); });
  }));
}

class StoryArchivePage extends ConsumerStatefulWidget {
  const StoryArchivePage({super.key});
  @override
  ConsumerState<StoryArchivePage> createState() => _StoryArchivePageState();
}
class _StoryArchivePageState extends ConsumerState<StoryArchivePage> {
  bool? _archiveEnabled;
  bool _saving = false;
  @override
  void initState() { super.initState(); _loadPreference(); }
  Future<void> _loadPreference() async { try { final String? id = ref.read(storyRepositoryProvider).currentUserId; if (id == null) return; final row = await ref.read(storyRepositoryProvider).client.from('profiles').select('story_archive_enabled').eq('id', id).maybeSingle(); if (mounted) setState(() => _archiveEnabled = row?['story_archive_enabled'] as bool? ?? true); } catch (_) { if (mounted) setState(() => _archiveEnabled = true); } }
  Future<void> _setArchive(bool value) async { setState(() => _saving = true); try { await ref.read(storyRepositoryProvider).setArchiveEnabled(value); setState(() => _archiveEnabled = value); ref.invalidate(storyArchiveProvider); } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString()))); } finally { if (mounted) setState(() => _saving = false); } }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Story archive')), body: Column(children: <Widget>[
    if (_archiveEnabled != null) SwitchListTile(title: const Text('Save stories to archive'), subtitle: const Text('New stories are kept privately in your archive after 24 hours.'), value: _archiveEnabled!, onChanged: _saving ? null : _setArchive),
    Expanded(child: ref.watch(storyArchiveProvider).when(loading: () => const Center(child: CircularProgressIndicator()), error: (Object error, StackTrace stack) => Center(child: Text('Could not load archive: $error')), data: (List<Map<String, dynamic>> stories) {
      if (stories.isEmpty) return const ConnectlyEmptyState(icon: Icons.archive_outlined, title: 'Your archive is empty', message: 'Stories you share will appear here after their 24-hour lifetime.');
      return GridView.builder(padding: const EdgeInsets.all(12), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: .72), itemCount: stories.length, itemBuilder: (BuildContext context, int index) { final Map<String, dynamic> story = stories[index]; return _ArchiveStoryTile(story: story, onOpen: () => context.push('/stories', extra: <String, dynamic>{'stories': <Map<String, dynamic>>[story], 'index': 0}), onDelete: () async { await ref.read(storyRepositoryProvider).deleteStory(story['id'] as String); ref.invalidate(storyArchiveProvider); }); });
    })),
  ]));
}

class _ArchiveStoryTile extends ConsumerWidget {
  const _ArchiveStoryTile({required this.story, required this.onOpen, required this.onDelete}); final Map<String, dynamic> story; final VoidCallback onOpen; final VoidCallback onDelete;
  @override
  Widget build(BuildContext context, WidgetRef ref) { final List<dynamic> media = story['story_media'] as List<dynamic>? ?? <dynamic>[]; final String? path = media.isEmpty ? null : media.first['storage_path'] as String?; return FutureBuilder<String?>(future: path == null ? Future<String?>.value(null) : ref.read(storyRepositoryProvider).mediaUrl(path, allowExpired: true), builder: (context, snapshot) => InkWell(onTap: onOpen, borderRadius: BorderRadius.circular(14), child: Stack(fit: StackFit.expand, children: <Widget>[
    ClipRRect(borderRadius: BorderRadius.circular(14), child: snapshot.data == null ? Container(color: Theme.of(context).colorScheme.surfaceContainerHighest, child: const Icon(Icons.auto_stories_outlined, size: 35)) : media.first['media_type'] == 'video' ? Container(color: Colors.black, child: const Icon(Icons.play_circle_outline, color: Colors.white, size: 42)) : Image.network(snapshot.data!, fit: BoxFit.cover)),
    Positioned(left: 7, right: 7, bottom: 7, child: Text(_dateLabel(story['created_at'] as String), style: const TextStyle(color: Colors.white, fontSize: 11, shadows: <Shadow>[Shadow(blurRadius: 6, color: Colors.black)]))),
    Positioned(right: 0, top: 0, child: IconButton(onPressed: onDelete, icon: const Icon(Icons.delete_outline, color: Colors.white))),
  ]))); }
}

String _displayName(Map<String, dynamic> profile) => profile['display_name'] as String? ?? 'Connectly member';
Map<String, dynamic> _map(dynamic value) => value is Map<String, dynamic> ? value : <String, dynamic>{};
ImageProvider<Object>? _avatar(String? path, WidgetRef ref) { if (path == null || path.isEmpty) return null; final String url = ref.read(profileRepositoryProvider).publicImageUrl(path) ?? path; return NetworkImage(url); }
String _timeLabel(String value) { final DateTime time = DateTime.parse(value).toLocal(); final Duration age = DateTime.now().difference(time); if (age.inMinutes < 1) return 'Just now'; if (age.inHours < 1) return '${age.inMinutes}m ago'; if (age.inDays < 1) return '${age.inHours}h ago'; return '${age.inDays}d ago'; }
String _dateLabel(String value) { final DateTime date = DateTime.parse(value).toLocal(); return '${date.day}/${date.month}/${date.year}'; }
