import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import '../../../design_system/layout/connectly_scaffold.dart';
import '../data/messaging_repository.dart';
import '../domain/messaging_providers.dart';
import '../../media/domain/media_providers.dart';
import '../../media/domain/media_rules.dart';
import '../../media/presentation/media_attachment_preview.dart';
import '../../security/presentation/privacy_security_pages.dart';
import '../../calls/presentation/call_pages.dart';

class ConversationsPage extends ConsumerStatefulWidget {
 const ConversationsPage({super.key});
 @override ConsumerState<ConversationsPage> createState()=>_ConversationsPageState();
}
class _ConversationsPageState extends ConsumerState<ConversationsPage> with WidgetsBindingObserver{
 bool archived=false,loading=true; String? error; List<Map<String,dynamic>> rows=[];
 final search=TextEditingController(); List<Map<String,dynamic>> people=[]; Timer? debounce;
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();unawaited(ref.read(messagingRepositoryProvider).flushOffline());}
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);search.dispose();debounce?.cancel();super.dispose();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed){unawaited(ref.read(messagingRepositoryProvider).flushOffline());unawaited(load());}}
 Future<void> load() async {setState(()=>loading=true);try{rows=await ref.read(messagingRepositoryProvider).conversations(archived:archived);error=null;}catch(e){error=e.toString();}if(mounted)setState(()=>loading=false);}
 Future<void> notificationSettings() async {
  final repo=ref.read(messagingRepositoryProvider);
  final values=await repo.notificationPreferences();
  var enabled=values['enabled']==true;
  var direct=values['direct_messages']==true;
  var groups=values['group_messages']==true;
  var communities=values['community_messages']==true;
  var mentionsOnly=values['mentions_only']==true;
  if(!mounted)return;
  await showDialog<void>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setLocal)=>AlertDialog(
   title:const Text('Message notifications'),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(value:enabled,onChanged:(v)=>setLocal(()=>enabled=v),title:const Text('All message notifications')),
    const Divider(),
    SwitchListTile(value:direct,onChanged:enabled?(v)=>setLocal(()=>direct=v):null,title:const Text('Direct messages')),
    SwitchListTile(value:groups,onChanged:enabled?(v)=>setLocal(()=>groups=v):null,title:const Text('Group messages')),
    SwitchListTile(value:communities,onChanged:enabled?(v)=>setLocal(()=>communities=v):null,title:const Text('Community messages')),
    SwitchListTile(value:mentionsOnly,onChanged:enabled?(v)=>setLocal(()=>mentionsOnly=v):null,title:const Text('Only mentions and replies'),subtitle:const Text('When enabled, ordinary messages are quiet.')),
   ])),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Cancel')),
    FilledButton(onPressed:()async{try{await repo.saveNotificationPreferences(enabled:enabled,directMessages:direct,groupMessages:groups,communityMessages:communities,mentionsOnly:mentionsOnly);if(dialogContext.mounted)Navigator.pop(dialogContext);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not save notification settings: $e')));}},child:const Text('Save')),
   ],
  )));
 }
 Future<void> find(String q) async {debounce?.cancel();if(q.trim().length<2){setState(()=>people=[]);return;}debounce=Timer(const Duration(milliseconds:350),()async{try{final me=Supabase.instance.client.auth.currentUser!.id;final result=await Supabase.instance.client.from('profiles').select('id,username,display_name,avatar_path,is_verified').or('username.ilike.%${q.trim()}%,display_name.ilike.%${q.trim()}%').neq('id',me).limit(12);if(mounted)setState(()=>people=result.cast<Map<String,dynamic>>());}catch(_){}});}
 Future<void> start(Map<String,dynamic> p) async {try{final id=await ref.read(messagingRepositoryProvider).openDirect(p['id'] as String);if(mounted)context.push('/chat/$id',extra:p);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}}
 @override Widget build(BuildContext context)=>ConnectlyScaffold(title:'Messages',selectedIndex:2,onDestinationSelected:(i){if(i==0)context.go('/home');if(i==1)context.go('/moments');if(i==3)context.go('/communities');if(i==4)context.go('/profile');},actions:[IconButton(tooltip:'Message notification settings',onPressed:notificationSettings,icon:const Icon(Icons.notifications_outlined)),IconButton(tooltip:'Call history',onPressed:()=>context.push('/calls'),icon:const Icon(Icons.call_outlined)),IconButton(tooltip:'Aircob AI',onPressed:()=>context.push('/aircob'),icon:const Icon(Icons.engineering_outlined)),IconButton(tooltip:'Group chats',onPressed:()=>context.push('/groups'),icon:const Icon(Icons.groups_outlined)),IconButton(onPressed:load,icon:const Icon(Icons.refresh))],body:Column(children:[
  Padding(padding:const EdgeInsets.all(14),child:TextField(controller:search,onChanged:find,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Find people to message',suffixIcon:IconButton(onPressed:(){search.clear();find('');},icon:const Icon(Icons.close)),border:OutlineInputBorder(borderRadius:BorderRadius.circular(18))))),
  if(people.isNotEmpty) ...people.map((p)=>ListTile(leading:const CircleAvatar(child:Icon(Icons.person)),title:Text(p['display_name']??p['username']??'Connectly member'),subtitle:Text('@${p['username']??''}'),onTap:()=>start(p))),
  Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:4),child:Row(children:[ChoiceChip(label:const Text('Chats'),selected:!archived,onSelected:(_){setState(()=>archived=false);load();}),const SizedBox(width:8),ChoiceChip(label:const Text('Archived'),selected:archived,onSelected:(_){setState(()=>archived=true);load();})])),
  Expanded(child:loading?const Center(child:CircularProgressIndicator()):error!=null?Center(child:Text(error!)):rows.isEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.forum_outlined,size:52,color:Theme.of(context).colorScheme.primary),const SizedBox(height:12),Text(archived?'No archived chats':'Your conversations will appear here'),const SizedBox(height:6),const Text('Search for someone above to start a private chat.')])):RefreshIndicator(onRefresh:load,child:ListView.builder(itemCount:rows.length,itemBuilder:(context,i){final r=rows[i],p=(r['other_profile']??{}) as Map;final last=(r['last_message']??{}) as Map;final settings=(r['settings']??{}) as Map;return ListTile(leading:CircleAvatar(child:Text((p['display_name']??'?').toString().substring(0,1).toUpperCase())),title:Row(children:[Expanded(child:Text(p['display_name']??'Connectly member',maxLines:1,overflow:TextOverflow.ellipsis)),if(settings['pinned_at']!=null)const Icon(Icons.push_pin,size:15)]),subtitle:Text(last['deleted_at']!=null?'Message deleted':last['message_type']=='sticker'?'Sticker':last['story_reply']==true?'↪ Story reply':last['message_type']=='voice_note'?'Voice note':(last['file_name']??(last['body']??'Start a conversation')),maxLines:1,overflow:TextOverflow.ellipsis),onTap:()=>context.push('/chat/${r['id']}',extra:p),onLongPress:()async{final repo=ref.read(messagingRepositoryProvider);await showModalBottomSheet(context:context,builder:(c)=>Wrap(children:[ListTile(leading:const Icon(Icons.push_pin),title:Text(settings['pinned_at']==null?'Pin chat':'Unpin chat'),onTap:(){Navigator.pop(c);repo.setSetting(r['id'],'pinned_at',settings['pinned_at']==null).then((_)=>load());}),ListTile(leading:const Icon(Icons.archive),title:Text(archived?'Unarchive':'Archive'),onTap:(){Navigator.pop(c);repo.setSetting(r['id'],'archived_at',!archived).then((_)=>load());})]));});})))
 ]));
}

class ChatPage extends ConsumerStatefulWidget {
 const ChatPage({super.key,required this.conversationId,this.profile});
 final String conversationId; final Map<String,dynamic>? profile;
 @override ConsumerState<ChatPage> createState()=>_ChatPageState();
}
class _ChatPageState extends ConsumerState<ChatPage> with WidgetsBindingObserver{
 final input=TextEditingController(),scroll=ScrollController(); List<Map<String,dynamic>> items=[],stickers=[]; bool loading=true,typing=false,peerOnline=false,uploading=false,recording=false,_loadingOlder=false,_hasMore=true; AudioRecorder? voiceRecorder; double uploadProgress=0; String? replyId,replyText,editingId; RealtimeChannel? channel; Timer? typingTimer,refreshTimer;
 MessagingRepository get repo=>ref.read(messagingRepositoryProvider);
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);scroll.addListener(_onScroll);load();unawaited(connect());repo.flushOffline().then((_)=>refreshLatest());}
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);input.dispose();scroll.dispose();typingTimer?.cancel();refreshTimer?.cancel();voiceRecorder?.dispose();if(channel!=null)Supabase.instance.client.removeChannel(channel!);super.dispose();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed){unawaited(repo.flushOffline());unawaited(refreshLatest());}}
 Future<void> load() async {
  try {
   final page=await repo.messages(widget.conversationId);
   items=page;_hasMore=page.length==MessagingRepository.messagePageSize;
   await repo.markDelivered(page);await repo.markRead(widget.conversationId,page);stickers=await repo.stickers();
  }catch(_){}
  if(mounted){setState(()=>loading=false);WidgetsBinding.instance.addPostFrameCallback((_) {if(scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);});}
 }
 void _onScroll(){if(scroll.hasClients&&scroll.position.pixels<=120&&!_loadingOlder&&_hasMore)unawaited(loadOlder());}
 Future<void> loadOlder() async {
  if(_loadingOlder||!_hasMore||items.isEmpty)return;
  final oldExtent=scroll.hasClients?scroll.position.maxScrollExtent:0.0;final oldOffset=scroll.hasClients?scroll.offset:0.0;
  _loadingOlder=true;if (mounted) setState(() {});
  final before=items.first;
  try{
   final older=await repo.messages(widget.conversationId,beforeCreatedAt:before['created_at'] as String,beforeId:before['id'] as String);
   if(older.isEmpty){_hasMore=false;}else{
    final ids=items.map((m)=>m['id']).toSet();final unique=older.where((m)=>!ids.contains(m['id'])).toList();
    items=[...unique,...items];_hasMore=older.length==MessagingRepository.messagePageSize;
    await repo.markDelivered(unique);if(mounted)setState((){});
    WidgetsBinding.instance.addPostFrameCallback((_) {if(scroll.hasClients){final delta=scroll.position.maxScrollExtent-oldExtent;scroll.jumpTo((oldOffset+delta).clamp(0.0,scroll.position.maxScrollExtent));}});
   }
  }catch(_){}
  _loadingOlder=false;if(mounted)setState((){});
 }
 Future<void> refreshLatest() async {
  final stickToBottom=scroll.hasClients && scroll.position.maxScrollExtent-scroll.offset<120;
  try{
   final fresh=await repo.messages(widget.conversationId);
   final byId=<String,Map<String,dynamic>>{for(final m in items)m['id'] as String:m,for(final m in fresh)m['id'] as String:m};
   final merged=byId.values.toList()..sort((a,b)=>(a['created_at'] as String).compareTo(b['created_at'] as String));
   if(mounted){
    setState(()=>items=merged);
    if(stickToBottom)WidgetsBinding.instance.addPostFrameCallback((_) {if(scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);});
   }
   await repo.markDelivered(fresh);await repo.markRead(widget.conversationId,fresh);
  }catch(_){}
 }
 Future<void> connect() async {final client=Supabase.instance.client;bool publishActivity=false;try{final preference=await client.from('privacy_settings').select('show_activity_status').eq('user_id',client.auth.currentUser!.id).maybeSingle();publishActivity=preference?['show_activity_status']==true;}catch(_){publishActivity=false;}channel=client.channel('dm:${widget.conversationId}',opts:const RealtimeChannelConfig(private:true));
 channel!.onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'messages',filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'conversation_id',value:widget.conversationId),callback:(payload)=>refreshLatest());
 channel!.onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'message_reactions',callback:(payload)=>refreshLatest());
 channel!.onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'message_receipts',callback:(payload)=>refreshLatest());
 channel!.onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'privacy_settings',filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'user_id',value:client.auth.currentUser!.id),callback:(payload) async { final enabled=payload.newRecord['show_activity_status']==true; publishActivity=enabled; if(enabled){await channel!.track({'user_id':client.auth.currentUser?.id,'online_at':DateTime.now().toUtc().toIso8601String()});}else{await channel!.untrack();} });
 channel!.onBroadcast(event:'typing',callback:(payload){final sender=payload['payload']?['user_id'];if(sender!=client.auth.currentUser?.id&&mounted){setState(()=>typing=true);typingTimer?.cancel();typingTimer=Timer(const Duration(seconds:3),()=>mounted?setState(()=>typing=false):null);}});
 channel!.onPresenceSync((_) { final peerId=widget.profile?['id']; final state=channel!.presenceState(); final online=peerId!=null && state.expand((client)=>client.presences).any((presence)=>presence.payload['user_id']==peerId); if(mounted)setState(()=>peerOnline=online); });
 channel!.subscribe((status,error) async { if(status==RealtimeSubscribeStatus.subscribed && publishActivity){ await channel!.track({'user_id':client.auth.currentUser?.id,'online_at':DateTime.now().toUtc().toIso8601String()}); } });}
 Future<void> send() async {
  final text=input.text.trim();if(text.isEmpty)return;
  final editing=editingId;final nonce=editing==null?repo.newClientNonce():null;
  try{
   if(editing!=null){await repo.edit(editing,text);}
   else{await repo.send(widget.conversationId,text,replyTo:replyId,nonce:nonce);}
   input.clear();replyId=null;replyText=null;editingId=null;await refreshLatest();
  }catch(e){
   final retryable=e is IOException || e is TimeoutException;
   if(editing==null && retryable){
    await repo.queueOffline(widget.conversationId,text,nonce:nonce,replyTo:replyId);
    input.clear();replyId=null;replyText=null;
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Message saved securely on this device and will retry when online.')));
   }else if(mounted){
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Message was not sent: $e')));
   }
  }
  if(mounted)setState((){});
 }

 Future<void> attachMedia() async { if(uploading)return; final picked=await FilePicker.platform.pickFiles(type:FileType.custom,withData:true,allowedExtensions:[...MediaRules.imageExtensions,...MediaRules.videoExtensions,...MediaRules.audioExtensions,...MediaRules.documentExtensions]); if(picked==null||picked.files.isEmpty)return; final f=picked.files.single; if(f.bytes==null){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('This file could not be read.')));return;} setState((){uploading=true;uploadProgress=0;}); try{final asset=await ref.read(mediaRepositoryProvider).upload(scopeType:'conversation',scopeId:widget.conversationId,filename:f.name,bytes:f.bytes!,onProgress:(p){if(mounted)setState(()=>uploadProgress=p.fraction);}); try { await repo.send(widget.conversationId,'',mediaPath:asset['storage_path'] as String,fileName:asset['file_name'] as String,mimeType:asset['mime_type'] as String,fileSize:asset['file_size'] as int,mediaKind:asset['media_kind'] as String); } catch (_) { await ref.read(mediaRepositoryProvider).deleteAsset(asset); rethrow; } await refreshLatest();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Upload failed: $e')));}finally{if(mounted)setState(()=>uploading=false);} }
 void typingEvent(){channel?.sendBroadcastMessage(event:'typing',payload:{'user_id':Supabase.instance.client.auth.currentUser?.id});}
 Future<void> menu(Map<String,dynamic> m) async {
  final own=m['sender_id']==Supabase.instance.client.auth.currentUser?.id;
  await showModalBottomSheet<void>(
    context:context,
    builder:(sheetContext)=>Wrap(children:[
      ListTile(leading:const Icon(Icons.reply),title:const Text('Reply'),onTap:(){
        Navigator.pop(sheetContext);
        setState(() { replyId=m['id']; replyText=m['body']; });
      }),
      ListTile(leading:const Icon(Icons.emoji_emotions_outlined),title:const Text('React'),onTap:() async {
        Navigator.pop(sheetContext);
        final emoji=await showModalBottomSheet<String>(
          context:context,
          builder:(ctx)=>Wrap(children:['❤️','😂','😮','😢','👏','🔥','👍','👎'].map((e)=>IconButton(
            onPressed:()=>Navigator.pop(ctx,e),
            icon:Text(e,style:const TextStyle(fontSize:26)),
          )).toList()),
        );
        if(emoji!=null){await repo.react(m['id'],emoji);await refreshLatest();}
      }),
      if(own) ListTile(leading:const Icon(Icons.edit),title:const Text('Edit'),onTap:(){
        Navigator.pop(sheetContext);
        setState(() { editingId=m['id']; input.text=m['body']; });
      }),
      if(own) ListTile(leading:const Icon(Icons.delete),title:const Text('Delete for everyone'),onTap:(){
        Navigator.pop(sheetContext);
        repo.delete(m['id']).then((_)=>refreshLatest());
      }),
      if(!own) ListTile(leading:const Icon(Icons.flag_outlined),title:const Text('Report message'),onTap:(){
        Navigator.pop(sheetContext);
        showContentReportDialog(context,contentType:'message',contentId:m['id'] as String,reportedUserId:m['sender_id'] as String?);
      }),
      ListTile(leading:const Icon(Icons.forward),title:const Text('Forward'),onTap:() async {
        Navigator.pop(sheetContext);
        final chats=await repo.conversations();
        if(!mounted)return;
        final target=await showModalBottomSheet<Map<String,dynamic>>(
          context:context,
          builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
            const ListTile(title:Text('Forward to…')),
            ...chats.where((x)=>x['id']!=widget.conversationId).map((x){
              final profile=(x['other_profile']??{}) as Map;
              return ListTile(title:Text(profile['display_name']??'Connectly member'),onTap:()=>Navigator.pop(ctx,x));
            }),
          ])),
        );
        if(target!=null){await repo.forward(m['id'],target['id']);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Message forwarded.')));}
      }),
    ]),
  );
 }
 @override Future<void> startCall(String type) async {try{final id=await ref.read(callRepositoryProvider).startCall(scopeType:'conversation',scopeId:widget.conversationId,callType:type);if(mounted)context.push('/call/$id');}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not start call: $e')));}}
 Future<void> toggleVoiceNote() async {
  if(!recording){
   final r=AudioRecorder();
   if(!await r.hasPermission()){await r.dispose();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Microphone permission is required.')));return;}
   final dir=await getTemporaryDirectory();final path='${dir.path}/connectly_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
   try{await r.start(const RecordConfig(encoder:AudioEncoder.aacLc,bitRate:96000,sampleRate:44100,numChannels:1,autoGain:true,echoCancel:true,noiseSuppress:true),path:path);voiceRecorder=r;if(mounted)setState(()=>recording=true);}catch(e){await r.dispose();if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not record voice note: $e')));}
  }else{
   final r=voiceRecorder;voiceRecorder=null;if(r==null)return;
   try{final path=await r.stop();await r.dispose();if(mounted)setState(()=>recording=false);if(path==null)return;
    final file=File(path);final bytes=await file.readAsBytes();if(bytes.isEmpty)return;
    setState(()=>uploading=true);
    final asset=await ref.read(mediaRepositoryProvider).upload(scopeType:'conversation',scopeId:widget.conversationId,filename:'voice-note.m4a',bytes:bytes,mimeType:'audio/mp4',compress:false,onProgress:(v){if(mounted)setState(()=>uploadProgress=v.fraction);});
    try{await repo.send(widget.conversationId,'',mediaPath:asset['storage_path'] as String,fileName:asset['file_name'] as String,mimeType:asset['mime_type'] as String,fileSize:asset['file_size'] as int,mediaKind:'voice_note');}
    catch(_){await ref.read(mediaRepositoryProvider).deleteAsset(asset);rethrow;}
    await file.delete();await refreshLatest();
   }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Voice note failed: $e')));}
   finally{if(mounted)setState(()=>uploading=false);}
  }
 }
 Widget build(BuildContext context){final p=widget.profile??{};return Scaffold(appBar:AppBar(title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(p['display_name']??'Private chat'),if(typing)const Text('typing…',style:TextStyle(fontSize:12)) else Text(peerOnline?'online':'offline',style:const TextStyle(fontSize:12))]),actions:[IconButton(tooltip:'Voice call',onPressed:()=>startCall('voice'),icon:const Icon(Icons.call_outlined)),IconButton(tooltip:'Video call',onPressed:()=>startCall('video'),icon:const Icon(Icons.videocam_outlined)),IconButton(tooltip:'Media library',onPressed:()=>context.push('/media'),icon:const Icon(Icons.photo_library_outlined)),IconButton(tooltip:'Ask Aircob about this chat',onPressed:()async{final approved=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Share this chat with Aircob?'),content:const Text('Aircob will receive the text of the messages currently loaded on this screen to help answer your question. Attachments and future messages are not included. This is a separate permission and nothing is shared unless you approve.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Share selected chat context'))]));if(approved==true&&mounted){final contextText=items.where((m)=>m['deleted_at']==null&&m['body']!=null&&m['body'].toString().trim().isNotEmpty).map((m)=>'${m['sender_id']==Supabase.instance.client.auth.currentUser?.id?'Me':'Other participant'}: ${m['body']}').join('\n');context.push('/aircob',extra:{'text':contextText,'conversationId':widget.conversationId,'consent':true});}},icon:const Icon(Icons.engineering_outlined)),IconButton(onPressed:()async{final q=await showDialog<String>(context:context,builder:(c){final ctl=TextEditingController();return AlertDialog(title:const Text('Search messages'),content:TextField(controller:ctl,decoration:const InputDecoration(hintText:'Search this conversation')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,ctl.text),child:const Text('Search'))]);});if(q!=null&&q.trim().isNotEmpty){final found=await repo.search(widget.conversationId,q);if(mounted)showDialog(context:context,builder:(c)=>AlertDialog(title:Text('${found.length} results'),content:SizedBox(width:360,child:ListView(shrinkWrap:true,children:found.map((m)=>ListTile(title:Text(m['body']??''),subtitle:Text(m['created_at'].toString()))).toList()))));}},icon:const Icon(Icons.search))]),body:Column(children:[
 Expanded(child:loading?const Center(child:CircularProgressIndicator()):ListView.builder(controller:scroll,padding:const EdgeInsets.all(12),itemCount:items.length+(_loadingOlder?1:0),itemBuilder:(c,i){if(_loadingOlder&&i==0)return const Padding(padding:EdgeInsets.all(12),child:Center(child:CircularProgressIndicator()));final m=items[i-(_loadingOlder?1:0)];final own=m['sender_id']==Supabase.instance.client.auth.currentUser?.id;final deleted=m['deleted_at']!=null;return Align(alignment:own?Alignment.centerRight:Alignment.centerLeft,child:GestureDetector(onLongPress:()=>menu(m),child:Container(margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.all(12),constraints:const BoxConstraints(maxWidth:330),decoration:BoxDecoration(color:own?Theme.of(context).colorScheme.primaryContainer:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(17)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(m['story_reply']==true)Container(margin:const EdgeInsets.only(bottom:7),padding:const EdgeInsets.all(9),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surface.withValues(alpha:.55),borderRadius:BorderRadius.circular(10),border:Border(left:BorderSide(color:Theme.of(context).colorScheme.primary,width:3))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Row(children:[Icon(Icons.auto_awesome_outlined,size:13),SizedBox(width:5),Text('STORY REPLY',style:TextStyle(fontSize:10,fontWeight:FontWeight.w800,letterSpacing:.7))]),if((m['story_context']??'').toString().trim().isNotEmpty)Text(m['story_context'].toString(),maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:12,color:Theme.of(context).colorScheme.onSurfaceVariant))])),if(m['reply_to_id']!=null)const Text('↪ Reply',style:TextStyle(fontSize:11)),Text(deleted?'This message was deleted':m['message_type']=='sticker'?'Sticker':m['message_type']=='voice_note'?'Voice note':m['body']??'',style:TextStyle(fontSize:16,fontStyle:deleted?FontStyle.italic:FontStyle.normal)),if(!deleted&&m['media_path']!=null) _DirectMediaAttachment(message:m),if(m['edited_at']!=null)const Text('edited',style:TextStyle(fontSize:10)),if((m['message_reactions'] as List? ?? []).isNotEmpty)Wrap(children:(m['message_reactions'] as List).map((r)=>Text(' ${r['reaction']} ')).toList()),if(own)Text(((m['message_receipts'] as List? ?? []).any((r)=>r['read_at']!=null))?'Seen':((m['message_receipts'] as List? ?? []).any((r)=>r['delivered_at']!=null))?'Delivered':'Sent',style:const TextStyle(fontSize:10))]))));})),
 if(replyText!=null||editingId!=null)ListTile(title:Text(editingId!=null?'Editing message':'Replying to: $replyText'),trailing:IconButton(onPressed:()=>setState((){replyId=null;replyText=null;editingId=null;input.clear();}),icon:const Icon(Icons.close))),
 if(uploading)Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:4),child:LinearProgressIndicator(value:uploadProgress)),Padding(padding:const EdgeInsets.fromLTRB(6,6,10,10),child:Row(children:[IconButton(tooltip:'Attach media or file',onPressed:uploading?null:attachMedia,icon:const Icon(Icons.attach_file)),IconButton(tooltip:recording?'Stop and send voice note':'Record voice note',onPressed:uploading?null:toggleVoiceNote,icon:Icon(recording?Icons.stop_circle:Icons.mic,color:recording?Colors.red:null)),IconButton(onPressed:()async{final chosen=await showModalBottomSheet<Map<String,dynamic>>(context:context,builder:(c)=>GridView.count(crossAxisCount:4,children:stickers.map((s)=>InkWell(onTap:()=>Navigator.pop(c,s),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Text(s['emoji'],style:const TextStyle(fontSize:32)),Text(s['label'],style:const TextStyle(fontSize:10))]))).toList()));if(chosen!=null){await repo.send(widget.conversationId,chosen['emoji'],stickerId:chosen['id']);await refreshLatest();}},icon:const Icon(Icons.emoji_emotions_outlined)),Expanded(child:TextField(controller:input,onChanged:(_)=>typingEvent(),minLines:1,maxLines:5,decoration:InputDecoration(hintText:recording?'Recording voice note…':'Message…',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide.none)))),IconButton(onPressed:send,icon:const Icon(Icons.send_rounded))]))
 ]));}
}

class _DirectMediaAttachment extends ConsumerWidget { const _DirectMediaAttachment({required this.message}); final Map<String,dynamic> message; @override Widget build(BuildContext context,WidgetRef ref){ final repo=ref.read(mediaRepositoryProvider); return FutureBuilder<String>(future:repo.signedUrl(message['media_path'] as String),builder:(context,snapshot){if(!snapshot.hasData)return const Padding(padding:EdgeInsets.all(8),child:SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2))); return MediaAttachmentPreview(url:snapshot.data!,kind:message['message_type']=='voice_note'?'audio':message['message_type'] as String,fileName:message['file_name']??'Attachment',fileSize:message['file_size'] as int? ?? 0);}); }}
