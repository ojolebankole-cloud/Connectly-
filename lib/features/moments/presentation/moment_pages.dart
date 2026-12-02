import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../../design_system/components/connectly_avatar.dart';
import '../../../design_system/layout/connectly_scaffold.dart';
import '../../music/data/music_audio_handler.dart';
import '../../music/domain/music_track.dart';
import '../data/moment_repository.dart';
import '../domain/moment_providers.dart';
import '../domain/moment_rules.dart';

class MomentsPage extends ConsumerStatefulWidget { const MomentsPage({super.key}); @override ConsumerState<MomentsPage> createState()=>_MomentsPageState(); }
class _MomentsPageState extends ConsumerState<MomentsPage>{
 String mode='for_you'; final tagController=TextEditingController(); String? activeTag; final List<Map<String,dynamic>> items=[]; bool loading=true,more=true; String? error,cursor; final ScrollController scroll=ScrollController();
 @override void initState(){super.initState(); _load(reset:true); scroll.addListener(_scroll);}
 @override void dispose(){scroll.dispose();tagController.dispose();super.dispose();}
 void _scroll(){if(scroll.position.pixels>scroll.position.maxScrollExtent-500&&more&&!loading)_load();}
 Future<void> _load({bool reset=false}) async {if(loading&&!reset)return; setState(()=>loading=true); try{final rows=await ref.read(momentRepositoryProvider).getFeed(mode:mode,before:reset?null:cursor,hashtag:activeTag); if(!mounted)return; setState((){if(reset){items.clear();cursor=null;} if(rows.isNotEmpty){cursor=rows.map((e)=>e['created_at'] as String).reduce((a,b)=>a.compareTo(b)<=0?a:b);} items.addAll(rows);more=rows.length==12;error=null;});}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>loading=false);}}
 Future<void> _refresh() async {await _load(reset:true);}
 @override Widget build(BuildContext context)=>ConnectlyScaffold(title:'Moments',selectedIndex:1,onDestinationSelected:(i){if(i==0)context.go('/home');else if(i==2)context.go('/messages');else if(i==3)context.go('/communities');else if(i==4)context.go('/profile');},actions:[IconButton(tooltip:'Bookmarks',onPressed:()=>context.push('/moment-bookmarks'),icon:const Icon(Icons.bookmark_border))],floatingActionButton:FloatingActionButton.extended(onPressed:()=>context.push('/create-moment').then((_){_refresh();}),icon:const Icon(Icons.add),label:const Text('Create Moment')),body:Column(children:[Padding(padding:const EdgeInsets.fromLTRB(12,8,12,4),child:Row(children:[Expanded(child:TextField(controller:tagController,decoration:const InputDecoration(prefixIcon:Icon(Icons.tag),hintText:'Explore a hashtag',isDense:true,border:OutlineInputBorder()),onSubmitted:(v){setState(()=>activeTag=v.trim().replaceFirst('#','').toLowerCase().isEmpty?null:v.trim().replaceFirst('#','').toLowerCase());_load(reset:true);})),IconButton(onPressed:(){setState(()=>activeTag=tagController.text.trim().replaceFirst('#','').toLowerCase().isEmpty?null:tagController.text.trim().replaceFirst('#','').toLowerCase());_load(reset:true);},icon:const Icon(Icons.search))])),SingleChildScrollView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.fromLTRB(12,4,12,10),child:Row(children:[_tab('For you','for_you'),_tab('Following','following'),_tab('Trending','trending') ])),Expanded(child:RefreshIndicator(onRefresh:_refresh,child:items.isEmpty&&loading?const Center(child:CircularProgressIndicator()):error!=null?Center(child:Text('Moments unavailable\n$error',textAlign:TextAlign.center)):items.isEmpty?const Center(child:Text('No Moments yet. Be the first to create one!')):ListView.builder(controller:scroll,itemCount:items.length+(loading?1:0),itemBuilder:(c,i)=>i>=items.length?const Padding(padding:EdgeInsets.all(24),child:Center(child:CircularProgressIndicator())):MomentCard(moment:items[i],onChanged:_refresh))))]));
 Widget _tab(String label,String value)=>Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(label:Text(label),selected:mode==value,onSelected:(_){setState(()=>mode=value);_load(reset:true);}));
}

class MomentCreatePage extends ConsumerStatefulWidget{const MomentCreatePage({super.key, this.initialVideoPath}); final String? initialVideoPath;@override ConsumerState<MomentCreatePage> createState()=>_MomentCreatePageState();}
class _MomentCreatePageState extends ConsumerState<MomentCreatePage>{PlatformFile? file;final caption=TextEditingController();String visibility='public';bool busy=false;String? error;MusicTrack? soundtrack;
 @override void initState(){super.initState();unawaited(_loadInitialVideo());}
 Future<void> _loadInitialVideo()async{final path=widget.initialVideoPath;if(path==null)return;try{final source=File(path);if(!await source.exists())return;final size=await source.length();if(size>100*1024*1024){if(mounted)setState(()=>error='This exported video exceeds the 100 MB Moments upload limit.');return;}final bytes=await source.readAsBytes();if(!mounted)return;setState(()=>file=PlatformFile(name:path.split(Platform.pathSeparator).last,size:bytes.length,path:path,bytes:bytes));}catch(e){if(mounted)setState(()=>error='Could not load the exported video: $e');}}
 @override void dispose(){caption.dispose();super.dispose();}
 Future<void> pick()async{final r=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:[...MomentRules.photoTypes,...MomentRules.videoTypes],withData:true);if(r!=null&&r.files.isNotEmpty)setState(() { file=r.files.first; error=null; });}
 Future<void> publish()async{if(file==null){setState(()=>error='Choose a photo or video first.');return;}setState(()=>busy=true);try{await ref.read(momentRepositoryProvider).create(file:file!,caption:caption.text,visibility:visibility,soundtrack:soundtrack?.toMomentSoundtrack());if(mounted)context.pop();}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Create a Moment')),body:ListView(padding:const EdgeInsets.all(20),children:[InkWell(onTap:pick,borderRadius:BorderRadius.circular(24),child:Container(height:260,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(24)),child:Center(child:file==null?const Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.add_photo_alternate_outlined,size:54),SizedBox(height:12),Text('Choose photo or video'),Text('Up to 100 MB')]):Column(mainAxisSize:MainAxisSize.min,children:[Icon(MomentRules.videoTypes.contains(file!.extension?.toLowerCase())?Icons.videocam:Icons.image,size:54),const SizedBox(height:12),Padding(padding:const EdgeInsets.all(12),child:Text(file!.name,textAlign:TextAlign.center))])))),const SizedBox(height:18),TextField(controller:caption,maxLines:5,maxLength:2200,decoration:const InputDecoration(labelText:'Caption',hintText:'Tell your story… Add #hashtags and @mentions',border:OutlineInputBorder())),const SizedBox(height:12),Card(child:ListTile(onTap:()async{final before=MusicAudioHandler.instance?.currentTrack?.id;await context.push('/music');final current=MusicAudioHandler.instance?.currentTrack;if(mounted&&current!=null&&current.id!=before&&!current.isAppleCatalog)setState(()=>soundtrack=current);},leading:const Icon(Icons.music_note_rounded),title:Text(soundtrack?.title??'Add a soundtrack'),subtitle:Text(soundtrack?.artist??'Choose a track in Connectly Music (local references or licensed online streams)'),trailing:IconButton(tooltip:soundtrack==null?'Use current track':'Remove soundtrack',onPressed:(){if(soundtrack!=null){setState(()=>soundtrack=null);return;}final current=MusicAudioHandler.instance?.currentTrack;if(current==null||current.isAppleCatalog){setState(()=>error='Play a local track or an authorised online stream in Connectly Music before attaching it.');return;}setState(()=>soundtrack=current);},icon:Icon(soundtrack==null?Icons.add_circle_outline:Icons.close)))),DropdownButtonFormField<String>(value:visibility,decoration:const InputDecoration(labelText:'Audience'),items:const[DropdownMenuItem(value:'public',child:Text('Public')),DropdownMenuItem(value:'followers',child:Text('Followers only'))],onChanged:(v)=>setState(()=>visibility=v??'public')),const SizedBox(height:8),const Text('Hashtags and @mentions are extracted from your caption and linked to existing Connectly usernames. Local soundtrack references show title/artist only; only a publicly accessible, licensed HTTPS stream can play for viewers.'),if(error!=null)Padding(padding:const EdgeInsets.all(8),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),const SizedBox(height:18),FilledButton.icon(onPressed:busy?null:publish,icon:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.publish),label:Text(busy?'Publishing…':'Publish Moment'))]));}

class MomentCard extends ConsumerStatefulWidget {
  const MomentCard({super.key, required this.moment, this.onChanged});
  final Map<String, dynamic> moment;
  final VoidCallback? onChanged;
  @override
  ConsumerState<MomentCard> createState() => _MomentCardState();
}

class _MomentCardState extends ConsumerState<MomentCard> {
  String? url;
  bool loading = true;
  VideoPlayerController? video;
  bool get isVideo => widget.moment['media_type'] == 'video';

  @override
  void initState() { super.initState(); _init(); }
  Future<void> _init() async {
    try {
      final value = await ref.read(momentRepositoryProvider).signedUrl(widget.moment['storage_path'] as String);
      if (!mounted) return;
      setState(() => url = value);
      if (isVideo) {
        video = VideoPlayerController.networkUrl(Uri.parse(value));
        await video!.initialize();
      }
      if (mounted) setState(() => loading = false);
    } catch (_) { if (mounted) setState(() => loading = false); }
  }
  @override
  void dispose() { video?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final m = widget.moment;
    final profile = (m['profiles'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final liked = m['is_liked'] == true;
    final saved = m['is_saved'] == true;
    final name = profile['display_name'] as String? ?? profile['username'] as String? ?? 'Creator';
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          leading: ConnectlyAvatar(size: 42, initials: name),
          title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('@${profile['username'] ?? 'creator'} · ${_ago(m['created_at'] as String)}'),
          onTap: () => context.push('/profile/${m['creator_id']}'),
          trailing: PopupMenuButton<String>(
            onSelected: (v) { if (v == 'report') _report(); if (v == 'share') _share(); },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'share', child: Text('Copy share reference')),
              PopupMenuItem(value: 'report', child: Text('Report Moment')),
            ],
          ),
        ),
        GestureDetector(
          onTap: () => context.push('/moment-view', extra: m),
          child: AspectRatio(
            aspectRatio: 9 / 12,
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : url == null
                    ? const Center(child: Text('Media unavailable'))
                    : isVideo
                        ? (video?.value.isInitialized == true
                            ? Stack(alignment: Alignment.center, children: [VideoPlayer(video!), if (!video!.value.isPlaying) const Icon(Icons.play_circle_fill, size: 72, color: Colors.white)])
                            : const Center(child: Text('Video could not be played')))
                        : Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, size: 48))),
          ),
        ),
        if ((m['caption'] as String? ?? '').isNotEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(m['caption'] as String)),
        if (m['soundtrack'] is Map<String, dynamic>)
          Builder(builder: (context) { final sound=(m['soundtrack'] as Map).cast<String,dynamic>(); final stream=sound['stream_url'] as String?; final store=sound['store_url'] as String?; final track=stream==null?null:MusicTrack(id:'moment:${m['id']}',title:sound['title'] as String? ?? 'Soundtrack',artist:sound['artist'] as String? ?? 'Artist',uri:stream,source:'external_url'); return ListTile(dense:true,leading:const Icon(Icons.music_note_rounded),title:Text(sound['title'] as String? ?? 'Soundtrack',maxLines:1,overflow:TextOverflow.ellipsis),subtitle:Text(sound['artist'] as String? ?? 'Artist'),trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[if(track!=null)IconButton(tooltip:'Play licensed stream',onPressed:()=>MusicAudioHandler.instance?.playTracks([track]),icon:const Icon(Icons.play_circle_outline_rounded)),if(store!=null)IconButton(tooltip:'Open music listing',onPressed:()=>launchUrl(Uri.parse(store),mode:LaunchMode.externalApplication),icon:const Icon(Icons.open_in_new_rounded))])); }),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(children: [
            IconButton(
              onPressed: () async {
                await ref.read(momentRepositoryProvider).toggleLike(m['id'] as String, liked);
                setState(() { m['is_liked'] = !liked; m['like_count'] = ((m['like_count'] as int?) ?? 0) + (liked ? -1 : 1); });
              },
              icon: Icon(liked ? Icons.favorite : Icons.favorite_border, color: liked ? Colors.red : null),
            ),
            Text('${m['like_count'] ?? 0}'),
            IconButton(onPressed: _comments, icon: const Icon(Icons.mode_comment_outlined)),
            Text('${m['comment_count'] ?? 0}'),
            IconButton(onPressed: _share, icon: const Icon(Icons.share_outlined)),
            const Spacer(),
            IconButton(
              onPressed: () async {
                await ref.read(momentRepositoryProvider).toggleBookmark(m['id'] as String, saved);
                setState(() => m['is_saved'] = !saved);
              },
              icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
            ),
          ]),
        ),
      ]),
    );
  }

  Future<void> _comments() async {
    final controller = TextEditingController();
    final repo = ref.read(momentRepositoryProvider);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Comments', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
          SizedBox(height: 300, child: FutureBuilder<List<Map<String, dynamic>>>(
            future: repo.comments(widget.moment['id'] as String),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) return Center(child: Text('Comments unavailable: ${snapshot.error}'));
              final rows = snapshot.data ?? <Map<String, dynamic>>[];
              return ListView(children: [for (final row in rows) ListTile(title: Text((row['profiles'] as Map?)?['username']?.toString() ?? 'User'), subtitle: Text(row['body'] as String))]);
            },
          )),
          Padding(padding: const EdgeInsets.all(12), child: Row(children: [
            Expanded(child: TextField(controller: controller, decoration: const InputDecoration(hintText: 'Add a comment…'))),
            IconButton(onPressed: () async {
              try {
                await repo.comment(widget.moment['id'] as String, controller.text);
                controller.clear();
                if (ctx.mounted) Navigator.pop(ctx);
                widget.onChanged?.call();
              } catch (e) {
                if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
              }
            }, icon: const Icon(Icons.send)),
          ])),
        ])),
      ),
    );
    controller.dispose();
  }

  Future<void> _share() async {
    final id = widget.moment['id'] as String;
    await ref.read(momentRepositoryProvider).share(id);
    await Clipboard.setData(ClipboardData(text: 'Connectly Moment: $id'));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Moment reference copied.')));
  }

  Future<void> _report() async {
    String reason = 'spam';
    final details = TextEditingController();
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Report Moment'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(value: reason, items: const ['spam','nudity','violence','harassment','hate','misinformation','copyright','other'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => reason = v ?? 'spam'),
        TextField(controller: details, maxLength: 1000, decoration: const InputDecoration(hintText: 'Additional details (optional)')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () async {
          try {
            await ref.read(momentRepositoryProvider).report(widget.moment['id'] as String, reason, details.text, creatorId: widget.moment['creator_id'] as String?);
            if (ctx.mounted) Navigator.pop(ctx);
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report submitted. Thank you.')));
          } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
        }, child: const Text('Submit report')),
      ],
    ));
    details.dispose();
  }
}

class MomentBookmarksPage extends ConsumerWidget{const MomentBookmarksPage({super.key});@override Widget build(BuildContext context,WidgetRef ref)=>Scaffold(appBar:AppBar(title:const Text('Saved Moments')),body:FutureBuilder<List<Map<String,dynamic>>>(future:ref.read(momentRepositoryProvider).getBookmarks(),builder:(context,s)=>s.connectionState!=ConnectionState.done?const Center(child:CircularProgressIndicator()):s.hasError?Center(child:Text('Unable to load saved Moments: ${s.error}')):ListView(children:[for(final m in s.data??[])MomentCard(moment:m)])));}
String _ago(String raw){final d=DateTime.now().difference(DateTime.parse(raw).toLocal());if(d.inMinutes<1)return 'now';if(d.inHours<1)return '${d.inMinutes}m';if(d.inDays<1)return '${d.inHours}h';return '${d.inDays}d';}

class MomentViewerPage extends ConsumerStatefulWidget{const MomentViewerPage({super.key,required this.moment});final Map<String,dynamic> moment;@override ConsumerState<MomentViewerPage> createState()=>_MomentViewerPageState();}
class _MomentViewerPageState extends ConsumerState<MomentViewerPage>{String? url;VideoPlayerController? player;bool failed=false;
 @override void initState(){super.initState();_start();}
 Future<void> _start()async{try{url=await ref.read(momentRepositoryProvider).signedUrl(widget.moment['storage_path'] as String);if(widget.moment['media_type']=='video'){player=VideoPlayerController.networkUrl(Uri.parse(url!));await player!.initialize();await player!.setLooping(true);await player!.play();}if(mounted){setState((){});unawaited(ref.read(momentRepositoryProvider).recordView(widget.moment['id'] as String));}}catch(_){if(mounted)setState(()=>failed=true);}}
 @override void dispose(){player?.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(backgroundColor:Colors.black,body:Stack(fit:StackFit.expand,children:[if(url==null&&!failed)const Center(child:CircularProgressIndicator()),if(failed)const Center(child:Text('Moment could not be loaded',style:TextStyle(color:Colors.white))),if(url!=null&&widget.moment['media_type']=='photo')InteractiveViewer(child:Image.network(url!,fit:BoxFit.contain)),if(player?.value.isInitialized==true)GestureDetector(onTap:()=>setState(()=>player!.value.isPlaying?player!.pause():player!.play()),child:Center(child:AspectRatio(aspectRatio:player!.value.aspectRatio,child:VideoPlayer(player!)))),SafeArea(child:Align(alignment:Alignment.topLeft,child:IconButton(onPressed:()=>context.pop(),icon:const Icon(Icons.close,color:Colors.white,size:30)))),SafeArea(child:Align(alignment:Alignment.bottomLeft,child:Padding(padding:const EdgeInsets.fromLTRB(18,18,18,28),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text('@${(widget.moment['profiles'] as Map?)?['username']??'creator'}',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:17)),if((widget.moment['caption'] as String? ?? '').isNotEmpty)Text(widget.moment['caption'] as String,style:const TextStyle(color:Colors.white,fontSize:15)),if(player?.value.isInitialized==true)VideoProgressIndicator(player!,allowScrubbing:true,padding:const EdgeInsets.only(top:12))]))))]));}
