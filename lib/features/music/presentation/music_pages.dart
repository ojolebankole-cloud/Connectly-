import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/tokens/app_tokens.dart';
import '../data/apple_music_catalog.dart';
import '../data/music_audio_handler.dart';
import '../data/music_library_repository.dart';
import '../domain/music_rules.dart';
import '../domain/music_track.dart';
import 'music_artwork.dart';
import '../../messaging/data/messaging_repository.dart';


Future<void> _showMusicShareSheet(BuildContext context, MusicTrack track) async {
  final destination = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(child: Wrap(children: [
      const ListTile(title: Text('Share music', style: TextStyle(fontWeight: FontWeight.w800))),
      ListTile(leading: const Icon(Icons.chat_bubble_outline_rounded), title: const Text('Share with a Connectly friend'), subtitle: const Text('Send it in a private chat'), onTap: () => Navigator.pop(context, 'friend')),
      ListTile(leading: const Icon(Icons.ios_share_rounded), title: const Text('Share using other apps'), subtitle: const Text('WhatsApp, Telegram, messages and more'), onTap: () => Navigator.pop(context, 'apps')),
    ])),
  );
  if (destination == null || !context.mounted) return;
  final url = track.storeUrl ?? (track.source == 'external_url' ? track.uri : null);
  final description = url == null
      ? '🎵 ${track.title} — ${track.artist}\nThis track is in my offline Connectly library. The private audio file is not attached.'
      : '🎵 ${track.title} — ${track.artist}\n$url';
  if (destination == 'friend') {
    final repository = MessagingRepository(Supabase.instance.client);
    try {
      final chats = await repository.conversations();
      if (!context.mounted) return;
      if (chats.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Start a private chat before sharing music with a Connectly friend.')));
        return;
      }
      final target = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        builder: (context) => SafeArea(child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Choose a friend')),
          ...chats.map((chat) {
            final profile = (chat['other_profile'] ?? {}) as Map;
            return ListTile(
              leading: CircleAvatar(child: Text(((profile['display_name'] ?? '?').toString().isEmpty ? '?' : (profile['display_name'] ?? '?').toString().substring(0, 1)).toUpperCase())),
              title: Text(profile['display_name'] ?? 'Connectly member'),
              subtitle: Text('@${profile['username'] ?? ''}'),
              onTap: () => Navigator.pop(context, chat),
            );
          }),
        ])),
      );
      if (target == null || !context.mounted) return;
      try {
        await repository.send(target['id'] as String, description);
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Music shared in your Connectly chat.')));
      } catch (_) {
        await repository.queueOffline(target['id'] as String, description);
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Music share saved on this device and will retry when online.')));
      }
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not share this track: $e')));
    }
  } else {
    await SharePlus.instance.share(ShareParams(text: description, subject: 'Connectly Music · ${track.title}'));
  }
}

class MusicPage extends StatefulWidget {
  const MusicPage({super.key});
  @override State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> with SingleTickerProviderStateMixin {
  final library = MusicLibraryRepository();
  final catalog = AppleMusicCatalog();
  final search = TextEditingController();
  late final TabController tabs = TabController(length: 4, vsync: this);
  List<MusicTrack> local = [], favorites = [], recent = [], apple = [];
  List<Map<String,dynamic>> playlists = [];
  bool loading = true, searching = false;
  String? error;
  MusicAudioHandler get handler => MusicAudioHandler.instance!;

  @override void initState() { super.initState(); _load(); }
  @override void dispose() { search.dispose(); tabs.dispose(); catalog.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      await MusicAudioHandler.ensureInitialized();
      if (!mounted) return;
      final values = await Future.wait([library.library(), library.favorites(), library.recentlyPlayed(), library.playlists()]);
      if (!mounted) return;
      setState(() { local = values[0] as List<MusicTrack>; favorites = values[1] as List<MusicTrack>; recent = values[2] as List<MusicTrack>; playlists = values[3] as List<Map<String,dynamic>>; error = null; });
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => loading = false); }
  }

  Future<void> _import() async {
    try { final imported = await library.importFiles(); await _load(); if (mounted) _message(imported.isEmpty ? 'No supported audio files were imported.' : '${imported.length} track(s) added to your offline library.'); }
    catch (e) { if (mounted) _message(e.toString()); }
  }

  Future<void> _refreshMetadata() async {
    try {
      final count = await library.refreshLocalMetadata();
      await handler.refreshTrackMetadata(await library.library());
      await _load();
      if (mounted) _message(count == 0
          ? 'No local tracks needed a metadata refresh.'
          : 'Updated tags and embedded artwork for $count track(s).');
    } catch (e) {
      if (mounted) _message('Could not refresh audio metadata: $e');
    }
  }

  Future<void> _searchApple() async {
    if (search.text.trim().length < 2) return;
    setState(() { searching = true; error = null; });
    try { final rows = await catalog.search(search.text); if (mounted) setState(() => apple = rows); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => searching = false); }
  }

  Future<void> _play(List<MusicTrack> tracks, int index) async {
    if (index < 0 || index >= tracks.length) return;
    final selected = tracks[index];
    if (selected.isAppleCatalog) { await _openApple(selected); return; }
    final playable = tracks.where((track) => !track.isAppleCatalog).toList();
    final targetIndex = playable.indexWhere((track) => track.id == selected.id);
    if (targetIndex < 0) return;
    try { await handler.playTracks(playable, initialIndex: targetIndex); }
    catch (e) { if (mounted) _message('Could not play this audio: $e'); }
  }

  Future<void> _openApple(MusicTrack track) async {
    final url = track.storeUrl ?? track.uri;
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _favorite(MusicTrack track) async { await library.toggleFavorite(track); await _load(); }

  Future<void> _share(MusicTrack track) => _showMusicShareSheet(context, track);

  Future<void> _addStream() async {
    final url = TextEditingController();
    final title = TextEditingController();
    final artist = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Add an online audio stream'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Track title')),
        TextField(controller: artist, decoration: const InputDecoration(labelText: 'Artist / creator')),
        TextField(controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Direct HTTPS audio URL')),
        const SizedBox(height: 12), const Text('Only add a direct audio URL that you own or are authorised to stream. Connectly does not unlock or scrape commercial music services.', style: TextStyle(fontSize: 12)),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add stream'))],
    ));
    if (!mounted) { url.dispose(); title.dispose(); artist.dispose(); return; }
    if (accepted == true) {
      if (!MusicRules.validStreamUrl(url.text)) { _message('Use a direct HTTPS link ending in a supported audio extension.'); }
      else if (title.text.trim().isEmpty || artist.text.trim().isEmpty) { _message('Add the track title and artist.'); }
      else {
        final track = MusicTrack(id: 'url:${url.text.trim()}', title: title.text.trim(), artist: artist.text.trim(), uri: url.text.trim(), source: 'external_url');
        await library.addExternal(track); await _load();
      }
    }
    url.dispose(); title.dispose(); artist.dispose();
  }

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connectly Music', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: 'Add online audio', onPressed: _addStream, icon: const Icon(Icons.link_rounded)), IconButton(tooltip: 'Import music', onPressed: _import, icon: const Icon(Icons.add_rounded))],
        bottom: TabBar(controller: tabs, isScrollable: width < 520, tabs: const [Tab(text: 'Discover'), Tab(text: 'My library'), Tab(text: 'Playlists'), Tab(text: 'Favourites')]),
      ),
      body: Column(children: [
        _MusicWelcomeCard(onOpenPlayer: () => context.push('/music/now-playing'), onImport: _import),
        if (error != null) Padding(padding: const EdgeInsets.all(8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        Expanded(child: loading ? const Center(child: CircularProgressIndicator()) : TabBarView(controller: tabs, children: [
          _discoverTab(), _libraryTab(), _playlistsTab(), _favoritesTab(),
        ])),
      ]),
    );
  }

  Widget _discoverTab() => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 28), children: [
    TextField(controller: search, textInputAction: TextInputAction.search, onSubmitted: (_) => _searchApple(), decoration: InputDecoration(hintText: 'Search songs, artists and albums', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: searching ? null : _searchApple, icon: searching ? const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.arrow_forward_rounded)), filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none))),
    const SizedBox(height: 16),
    _sectionTitle('Apple music catalogue', 'Official iTunes Search API'),
    const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Discover songs, artists and albums, then open the Apple Store listing. Catalogue search does not grant Connectly a licence to stream commercial full tracks.', style: TextStyle(fontSize: 12))),
    if (apple.isEmpty) _emptyPanel(Icons.travel_explore_rounded, 'Find your next favourite', 'Search Apple’s catalogue and open a track in Apple Music or iTunes to listen there.')
    else ...apple.asMap().entries.map((entry) => _TrackTile(track: entry.value, onPlay: () => _openApple(entry.value), onFavorite: () => _favorite(entry.value), onShare: () => _share(entry.value), trailing: Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Favourite',onPressed:()=>_favorite(entry.value),icon:const Icon(Icons.favorite_border_rounded,size:20)),PopupMenuButton<String>(onSelected:(v){if(v=='share')_share(entry.value);},itemBuilder:(_)=>const[PopupMenuItem(value:'share',child:Text('Share track'))]),TextButton.icon(onPressed:entry.value.storeUrl==null?null:()=>launchUrl(Uri.parse(entry.value.storeUrl!),mode:LaunchMode.externalApplication),icon:const Icon(Icons.open_in_new_rounded,size:15),label:const Text('Apple'))]))),
  ]);

  Widget _libraryTab() => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 28), children: [
    Row(children: [
      Expanded(child: _sectionTitle('Your music library', '${local.where((e) => e.isLocal).length} offline · ${local.where((e) => !e.isLocal).length} online')),
      IconButton(tooltip: 'Refresh tags and embedded artwork', onPressed: _refreshMetadata, icon: const Icon(Icons.library_music_rounded)),
      FilledButton.icon(onPressed: _import, icon: const Icon(Icons.add), label: const Text('Import')),
    ]),
    if (local.isEmpty) _emptyPanel(Icons.library_music_rounded, 'Your music lives here', 'Import audio files for offline listening, or add a direct HTTPS stream that you are authorised to play.')
    else ...local.asMap().entries.map((e) => _TrackTile(track: e.value, onPlay: () => _play(local, e.key), onFavorite: () => _favorite(e.value), onShare: () => _share(e.value), trailing: Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Favourite',onPressed:()=>_favorite(e.value),icon:const Icon(Icons.favorite_border_rounded,size:20)),IconButton(tooltip:'Share',onPressed:()=>_share(e.value),icon:const Icon(Icons.ios_share_rounded,size:19)),PopupMenuButton<String>(onSelected:(v)async{if(v=='playlist')await _choosePlaylist(e.value);if(v=='remove'){final queueIndex=handler.tracks.indexWhere((t)=>t.id==e.value.id);if(queueIndex>=0)await handler.removeQueueItemAt(queueIndex);await library.removeTrack(e.value);await _load();}},itemBuilder:(_)=>const[PopupMenuItem(value:'playlist',child:Text('Add to playlist')),PopupMenuItem(value:'remove',child:Text('Remove from library'))])]))),
    const SizedBox(height: 18), _sectionTitle('Recently played', 'Your listening history'),
    if (recent.isEmpty) const Text('Tracks you play will appear here.') else ...recent.take(8).map((track) => _TrackTile(track: track, onPlay: () => _play(recent, recent.indexOf(track)), onFavorite: () => _favorite(track), onShare: () => _share(track))),
  ]);

  Widget _favoritesTab() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Your favourites', '${favorites.length} saved tracks'),
    if (favorites.isEmpty) _emptyPanel(Icons.favorite_border_rounded, 'Keep the songs you love', 'Tap the heart on any track to save it here.')
    else ...favorites.asMap().entries.map((e) => _TrackTile(track: e.value, onPlay: () => _play(favorites, e.key), onFavorite: () => _favorite(e.value), onShare: () => _share(e.value))),
  ]);

  Widget _playlistsTab() => ListView(padding: const EdgeInsets.all(16), children: [
    Row(children: [Expanded(child: _sectionTitle('Made for your moments', '${playlists.length} playlists')), FilledButton.icon(onPressed: _createPlaylist, icon: const Icon(Icons.add), label: const Text('New playlist'))]),
    if (playlists.isEmpty) _emptyPanel(Icons.queue_music_rounded, 'Create your first playlist', 'Build collections for workouts, quiet evenings, road trips and everything between.')
    else ...playlists.map((row) => Card(child: ListTile(leading: Container(width:48,height:48,decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),gradient:const LinearGradient(colors:[AppTokens.brand,AppTokens.brandDeep])),child:const Icon(Icons.queue_music_rounded,color:Colors.white)), title: Text(row['name'] as String? ?? 'Playlist', style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${(row['tracks'] as List? ?? []).length} tracks'), onTap: () => _openPlaylist(row), trailing: PopupMenuButton<String>(onSelected: (v) async { if (v == 'delete') { await library.deletePlaylist(row['id'] as String); await _load(); } }, itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete playlist'))])))),
  ]);

  Future<void> _createPlaylist() async {
    final name = TextEditingController();
    final result = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('New playlist'), content: TextField(controller: name, autofocus: true, maxLength: 60, decoration: const InputDecoration(hintText: 'e.g. Sunday reset')), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create'))]));
    if (!mounted) { name.dispose(); return; }
    if (result == true) { try { await library.createPlaylist(name.text); await _load(); } catch (e) { if (mounted) _message(e.toString()); } }
    name.dispose();
  }

  Future<void> _choosePlaylist(MusicTrack track) async {
    final rows = await library.playlists();
    if (!mounted) return;
    if (rows.isEmpty) { _message('Create a playlist first.'); return; }
    final id = await showModalBottomSheet<String>(context: context, builder: (context) => SafeArea(child: ListView(shrinkWrap: true, children: [const ListTile(title: Text('Add to playlist', style: TextStyle(fontWeight: FontWeight.bold))), ...rows.map((e) => ListTile(title: Text(e['name'] as String), onTap: () => Navigator.pop(context, e['id'] as String)))])));
    if (!mounted) return;
    if (id != null) { await library.addToPlaylist(id, track); if (mounted) _message('Added to playlist.'); await _load(); }
  }

  Future<void> _openPlaylist(Map<String,dynamic> row) async {
    final tracks = (row['tracks'] as List<dynamic>? ?? []).whereType<Map<String,dynamic>>().map(MusicTrack.fromJson).toList();
    if (tracks.isEmpty) { _message('This playlist is empty. Add tracks from your library.'); return; }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PlaylistPage(name: row['name'] as String, tracks: tracks, onPlay: (queue,index) => _play(queue,index), onRemove: (track) async { await library.removeFromPlaylist(row['id'] as String, track.id); await _load(); })));
  }

  Widget _sectionTitle(String title, String subtitle) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)), Text(subtitle, style: Theme.of(context).textTheme.bodySmall)]));
  Widget _emptyPanel(IconData icon, String title, String detail) => Container(margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(26), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(24)), child: Column(children: [Icon(icon, size: 42, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 12), Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), const SizedBox(height: 6), Text(detail, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)]));
}

class _MusicWelcomeCard extends StatelessWidget {
  const _MusicWelcomeCard({required this.onOpenPlayer, required this.onImport});
  final VoidCallback onOpenPlayer, onImport;
  @override Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 14, 16, 10), padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF174F4B), Color(0xFF1C7770), Color(0xFF263C54)]), boxShadow: [BoxShadow(color: AppTokens.brand.withValues(alpha: .2), blurRadius: 22, offset: const Offset(0, 9))]),
    child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('YOUR SOUND. YOUR SPACE.', style: TextStyle(color: Colors.white70, fontSize: 10, letterSpacing: 1.5, fontWeight: FontWeight.w800)), const SizedBox(height: 8), const Text('Make room for\ngood music.', style: TextStyle(color: Colors.white, fontSize: 24, height: 1.1, fontWeight: FontWeight.w900)), const SizedBox(height: 14), Wrap(spacing: 8, children: [FilledButton.tonal(onPressed: onOpenPlayer, child: const Text('Now playing')), OutlinedButton(onPressed: onImport, style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)), child: const Text('Add music'))])])), const SizedBox(width: 8), const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 76)]),
  );
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({required this.track, required this.onPlay, required this.onFavorite, required this.onShare, this.trailing});
  final MusicTrack track; final VoidCallback onPlay, onFavorite, onShare; final Widget? trailing;
  @override Widget build(BuildContext context) => Card(margin: const EdgeInsets.only(bottom: 8), child: ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    leading: ClipRRect(borderRadius: BorderRadius.circular(11), child: musicArtwork(context, track.artworkUrl, size: 48)),
    title: Text(track.title, maxLines:1, overflow:TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text([
      track.artist,
      if (track.album.isNotEmpty) track.album,
      if (track.year != null) track.year.toString(),
      track.isAppleCatalog ? 'Apple catalogue' : track.isLocal ? 'Offline' : 'Online',
    ].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
    onTap: onPlay,
    trailing: trailing ?? SizedBox(width: 142, child: Row(mainAxisAlignment:MainAxisAlignment.end, children:[IconButton(tooltip:'Favourite',onPressed:onFavorite,icon:const Icon(Icons.favorite_border_rounded,size:20)),IconButton(tooltip:'Share',onPressed:onShare,icon:const Icon(Icons.ios_share_rounded,size:19)),IconButton(tooltip:track.isAppleCatalog?'Open Apple Music / iTunes':'Play',onPressed:onPlay,icon:Icon(track.isAppleCatalog?Icons.open_in_new_rounded:Icons.play_circle_fill_rounded,size:27))])),
  ));
}

class MusicNowPlayingGate extends StatefulWidget {
  const MusicNowPlayingGate({super.key});

  @override
  State<MusicNowPlayingGate> createState() => _MusicNowPlayingGateState();
}

class _MusicNowPlayingGateState extends State<MusicNowPlayingGate> {
  late Future<MusicAudioHandler> _initialization;

  @override
  void initState() {
    super.initState();
    _initialization = MusicAudioHandler.ensureInitialized();
  }

  void _retry() {
    setState(() {
      _initialization = MusicAudioHandler.ensureInitialized();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MusicAudioHandler>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Now playing')),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Music could not be initialized.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _retry,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }

        if (!snapshot.hasData) {
          return Scaffold(
            appBar: AppBar(title: const Text('Now playing')),
            body: const Center(
              child: CircularProgressIndicator(),
            ),
          );
        }

        return const MusicNowPlayingPage();
      },
    );
  }
}

class MusicNowPlayingPage extends StatefulWidget { const MusicNowPlayingPage({super.key}); @override State<MusicNowPlayingPage> createState()=>_MusicNowPlayingPageState(); }
class _MusicNowPlayingPageState extends State<MusicNowPlayingPage> {
  final library = MusicLibraryRepository();
  MusicAudioHandler get handler => MusicAudioHandler.instance!;
  bool favorite = false;
  StreamSubscription? _mediaSubscription;
  @override void initState(){super.initState(); _syncFavorite(); _mediaSubscription=handler.mediaItem.listen((_)=>_syncFavorite());}
  @override void dispose(){_mediaSubscription?.cancel();super.dispose();}
  Future<void> _syncFavorite() async { final track=handler.currentTrack; if(track!=null){final value=await library.isFavorite(track.id);if(mounted)setState(()=>favorite=value);} }
  String _time(Duration d) => '${d.inMinutes.remainder(60).toString().padLeft(2,'0')}:${d.inSeconds.remainder(60).toString().padLeft(2,'0')}';
  @override Widget build(BuildContext context) => CallbackShortcuts(bindings: <ShortcutActivator, VoidCallback>{
    const SingleActivator(LogicalKeyboardKey.space): () { final h=MusicAudioHandler.instance!; if(h.player.playing){h.pause();}else{h.play();} },
    const SingleActivator(LogicalKeyboardKey.arrowRight): () => MusicAudioHandler.instance!.skipToNext(),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () => MusicAudioHandler.instance!.skipToPrevious(),
    const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () { final h=MusicAudioHandler.instance!; if(h.player.playing){h.pause();}else{h.play();} },
    const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () => MusicAudioHandler.instance!.skipToNext(),
    const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () => MusicAudioHandler.instance!.skipToPrevious(),
  }, child: Focus(autofocus: true, child: Scaffold(
    appBar: AppBar(title: const Text('Now playing'), actions:[IconButton(tooltip:'Queue',onPressed:_showQueue,icon:const Icon(Icons.queue_music_rounded)),IconButton(tooltip:'Equalizer',onPressed:_showEqualizer,icon:const Icon(Icons.tune_rounded))]),
    body: StreamBuilder(stream:handler.mediaItem, initialData:null, builder:(context,snapshot){
      final item=snapshot.data; final track=handler.currentTrack;
      if(item==null||track==null)return const Center(child:Text('Choose a track to start listening.'));
      return LayoutBuilder(builder:(context,box){final compact=box.maxHeight<700;final artSize=(box.maxWidth-72).clamp(190.0,380.0).toDouble();
        return SingleChildScrollView(padding:const EdgeInsets.fromLTRB(24,16,24,28),child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),child:Column(children:[
          Container(width:artSize,height:artSize,decoration:BoxDecoration(borderRadius:BorderRadius.circular(30),boxShadow:[BoxShadow(color:AppTokens.brand.withValues(alpha:.24),blurRadius:30,offset:const Offset(0,16))]),child:ClipRRect(borderRadius:BorderRadius.circular(30),child:musicArtwork(context, track.artworkUrl, size: artSize, iconSize: 100))),
          SizedBox(height:compact?24:34),Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(item.title,style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w900),maxLines:2,overflow:TextOverflow.ellipsis),Text(item.artist??'Unknown artist',style:Theme.of(context).textTheme.titleMedium?.copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant)),if(track.album.isNotEmpty||track.genre!=null||track.year!=null)Text([if(track.album.isNotEmpty)track.album,if(track.year!=null)track.year.toString(),if(track.genre!=null)track.genre!].join(' · '),style:Theme.of(context).textTheme.bodySmall?.copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant))])),IconButton(onPressed:()async{await library.toggleFavorite(track);setState(()=>favorite=!favorite);},icon:Icon(favorite?Icons.favorite:Icons.favorite_border_rounded,color:favorite?Colors.red: null,size:28))]),
          const SizedBox(height:18),StreamBuilder<Duration>(stream:handler.player.positionStream,initialData:handler.player.position,builder:(context,pos){final duration=handler.player.duration??track.duration??Duration.zero;final max=duration.inMilliseconds.toDouble().clamp(1,double.infinity).toDouble();final value=pos.data!.inMilliseconds.toDouble().clamp(0,max).toDouble();return Column(children:[Slider(value:value,max:max,onChanged:(v)=>handler.player.seek(Duration(milliseconds:v.round()))),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(_time(pos.data!),style:Theme.of(context).textTheme.bodySmall),Text(_time(duration),style:Theme.of(context).textTheme.bodySmall)])]);}),
          const SizedBox(height:8),Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[StreamBuilder<bool>(stream:handler.player.shuffleModeEnabledStream,initialData:handler.player.shuffleModeEnabled,builder:(context,shuffle)=>IconButton(tooltip:'Shuffle',onPressed:handler.toggleShuffle,icon:Icon(Icons.shuffle_rounded,color:shuffle.data==true?Theme.of(context).colorScheme.primary:null))),IconButton(tooltip:'Previous',onPressed:handler.skipToPrevious,icon:const Icon(Icons.skip_previous_rounded,size:36)),StreamBuilder(stream:handler.playbackState,initialData:handler.playbackState.value,builder:(context,state)=>FilledButton(onPressed:state.data?.playing==true?handler.pause:handler.play,style:FilledButton.styleFrom(shape:const CircleBorder(),padding:const EdgeInsets.all(20)),child:Icon(state.data?.playing==true?Icons.pause_rounded:Icons.play_arrow_rounded,size:36))),IconButton(tooltip:'Next',onPressed:handler.skipToNext,icon:const Icon(Icons.skip_next_rounded,size:36)),StreamBuilder<LoopMode>(stream:handler.player.loopModeStream,initialData:handler.player.loopMode,builder:(context,loop)=>IconButton(tooltip:'Repeat',onPressed:handler.toggleRepeat,icon:Icon(loop.data==LoopMode.one?Icons.repeat_one_rounded:Icons.repeat_rounded,color:loop.data==LoopMode.off?null:Theme.of(context).colorScheme.primary)))]),
          const SizedBox(height:14),Wrap(spacing:10,runSpacing:8,alignment:WrapAlignment.center,children:[ActionChip(avatar:const Icon(Icons.queue_music_rounded),label:const Text('Queue'),onPressed:_showQueue),ActionChip(avatar:const Icon(Icons.playlist_add_rounded),label:const Text('Add to playlist'),onPressed:()=>_choosePlaylist(track)),ActionChip(avatar:const Icon(Icons.ios_share_rounded),label:const Text('Share'),onPressed:()=>_showMusicShareSheet(context,track)),if(track.storeUrl!=null)ActionChip(avatar:const Icon(Icons.open_in_new_rounded),label:const Text('Open Apple'),onPressed:()=>launchUrl(Uri.parse(track.storeUrl!),mode:LaunchMode.externalApplication))]),
        ]))));
      });
    }),
  )));
  Future<void> _showQueue() async { if(!mounted)return; showModalBottomSheet(context:context,isScrollControlled:true,builder:(context)=>StatefulBuilder(builder:(context,setSheet)=>SafeArea(child:SizedBox(height:MediaQuery.sizeOf(context).height*.68,child:Column(children:[const ListTile(title:Text('Up next',style:TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('Tap to play · drag to reorder')) ,Expanded(child:ReorderableListView.builder(itemCount:handler.tracks.length,onReorder:(a,b)async{await handler.moveQueueItem(a,b);setSheet((){});},itemBuilder:(context,i){final track=handler.tracks[i];return ListTile(key:ValueKey(track.id),leading:const Icon(Icons.drag_handle_rounded),title:Text(track.title),subtitle:Text(track.artist),onTap:(){handler.skipToQueueItem(i);Navigator.pop(context);},trailing:IconButton(tooltip:'Remove from queue',onPressed:()async{await handler.removeQueueItemAt(i);setSheet((){});},icon:const Icon(Icons.close_rounded)));} ))]))))); }
  Future<void> _choosePlaylist(MusicTrack track) async { final rows=await library.playlists(); if(!mounted)return; if(rows.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Create a playlist from Connectly Music first.')));return;} final id=await showModalBottomSheet<String>(context:context,builder:(context)=>SafeArea(child:ListView(shrinkWrap:true,children:[const ListTile(title:Text('Add to playlist')), ...rows.map((e)=>ListTile(title:Text(e['name'] as String),onTap:()=>Navigator.pop(context,e['id'] as String)))])));if(id!=null)await library.addToPlaylist(id,track); }
  Future<void> _showEqualizer() async {
    if(kIsWeb||defaultTargetPlatform!=TargetPlatform.android){showModalBottomSheet(context:context,builder:(context)=>const SafeArea(child:Padding(padding:EdgeInsets.all(24),child:Text('The native multi-band equalizer is currently available on Android. On iOS, macOS and Windows, audio is played without Connectly DSP equalizer controls.'))));return;}
    try { final params=await handler.equalizer.parameters; if(!mounted)return; showModalBottomSheet(context:context,isScrollControlled:true,builder:(context)=>StatefulBuilder(builder:(context,setSheet)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(20,16,20,28),child:Column(mainAxisSize:MainAxisSize.min,children:[Row(children:[Expanded(child:Text('Audio equalizer',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800))),Switch(value:handler.equalizer.enabled,onChanged:(v)async{await handler.equalizer.setEnabled(v);setSheet((){});})]),const Text('Adjust the frequency bands for your device.'),const SizedBox(height:12),SizedBox(height:220,child:Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:params.bands.map((band)=>Expanded(child:Column(children:[Expanded(child:RotatedBox(quarterTurns:3,child:Slider(min:params.minDecibels,max:params.maxDecibels,value:band.gain.clamp(params.minDecibels,params.maxDecibels).toDouble(),onChanged:(v)=>band.setGain(v)))),Text('${(band.centerFrequency/1000).toStringAsFixed(band.centerFrequency>=1000?1:0)}${band.centerFrequency>=1000?'k':''}',style:const TextStyle(fontSize:10))]))).toList())),TextButton(onPressed:()async{for(final band in params.bands){await band.setGain(0);}setSheet((){});},child:const Text('Reset flat'))]))))); } catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Equalizer unavailable: $e')));}
  }
}

class _PlaylistPage extends StatefulWidget {
  const _PlaylistPage({required this.name,required this.tracks,required this.onPlay,required this.onRemove});
  final String name; final List<MusicTrack> tracks; final void Function(List<MusicTrack>,int) onPlay; final ValueChanged<MusicTrack> onRemove;
  @override State<_PlaylistPage> createState()=>_PlaylistPageState();
}
class _PlaylistPageState extends State<_PlaylistPage> {
  late List<MusicTrack> tracks=List<MusicTrack>.from(widget.tracks);
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.name)),body:ListView(padding:const EdgeInsets.all(12),children:[FilledButton.icon(onPressed:tracks.isEmpty?null:()=>widget.onPlay(tracks,0),icon:const Icon(Icons.play_arrow_rounded),label:const Text('Play all')),const SizedBox(height:12),...tracks.asMap().entries.map((e)=>ListTile(leading:Text('${e.key+1}'),title:Text(e.value.title),subtitle:Text(e.value.artist),onTap:()=>widget.onPlay(tracks,e.key),trailing:IconButton(onPressed:() {widget.onRemove(e.value);setState(()=>tracks.removeWhere((t)=>t.id==e.value.id));},icon:const Icon(Icons.remove_circle_outline_rounded))))]));
}
