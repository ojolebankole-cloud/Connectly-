import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/call_repository.dart';
import '../data/call_platform_service.dart';
import '../data/call_network_config.dart';
import '../domain/call_rules.dart';

final callRepositoryProvider = Provider<CallRepository>((ref) =>
  CallRepository(Supabase.instance.client));


class CallNotificationOverlay extends ConsumerStatefulWidget {
  const CallNotificationOverlay({super.key,required this.child,required this.router});
  final Widget child; final GoRouter router;
  @override ConsumerState<CallNotificationOverlay> createState()=>_CallNotificationOverlayState();
}
class _CallNotificationOverlayState extends ConsumerState<CallNotificationOverlay> {
  RealtimeChannel? channel;
  StreamSubscription<AuthState>? authSub;
  StreamSubscription<CallEvent?>? callKitSub;
  StreamSubscription<Map<String,dynamic>>? messageTapSub;
  final Set<String> handledMessageNotifications = <String>{};
  String? activeDialog;
  final Set<String> handledNativeActions = <String>{};
  final Set<String> shownNativeCalls = <String>{};
  bool checking=false;
  @override void initState(){
    super.initState();
    _listen();
    callKitSub = FlutterCallkitIncoming.onEvent.listen(_handleCallKitEvent);
    messageTapSub = CallPlatformService.messageNotificationTaps.stream.listen(_openMessageNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pendingMessage = await CallPlatformService.instance.takePendingMessageNotification();
      if (pendingMessage != null && mounted) _openMessageNotification(pendingMessage);
      final pending = await CallPlatformService.instance.takePendingAcceptedCall();
      if (pending != null && mounted && handledNativeActions.add('accept:$pending')) {
        widget.router.go('/call/$pending');
      }
    });
    authSub=Supabase.instance.client.auth.onAuthStateChange.listen((event){
      if(event.event==AuthChangeEvent.signedIn){unawaited(CallPlatformService.instance.initialize(Supabase.instance.client));_listen();}
      else if(event.event==AuthChangeEvent.signedOut){
        if(channel!=null)Supabase.instance.client.removeChannel(channel!);
        channel=null;
        unawaited(CallPlatformService.instance.dispose());
      }
    });
  }

  void _openMessageNotification(Map<String,dynamic> data) {
    if (!mounted || data['type'] != 'connectly_message') return;
    final id = (data['notification_id'] ?? data['message_id'] ?? '').toString();
    if (id.isNotEmpty && !handledMessageNotifications.add(id)) return;
    final scope = data['scope_type']?.toString();
    if (scope == 'direct') {
      final conversationId = data['conversation_id']?.toString();
      if (conversationId != null && conversationId.isNotEmpty) widget.router.push('/chat/$conversationId');
    } else if (scope == 'group') {
      final groupId = data['group_id']?.toString();
      if (groupId != null && groupId.isNotEmpty) widget.router.push('/group/$groupId');
    } else if (scope == 'community') {
      final communityId = data['community_id']?.toString();
      final channelId = data['channel_id']?.toString();
      if (communityId != null && communityId.isNotEmpty) {
        final suffix = channelId == null || channelId.isEmpty ? '' : '?channel=$channelId';
        widget.router.push('/community/$communityId$suffix');
      }
    }
  }

  Future<void> _handleCallKitEvent(CallEvent? event) async {
    if(event==null || !mounted) return;
    String id = '';
    if(event is CallEventActionCallAccept) {
      id=event.callKitParams.id;
      if(handledNativeActions.add('accept:$id')) widget.router.go('/call/$id');
    } else if(event is CallEventActionCallDecline) {
      id=event.callKitParams.id;
      if(handledNativeActions.add('decline:$id')) {
        try { await ref.read(callRepositoryProvider).decline(id); } catch (_) {}
        await FlutterCallkitIncoming.endCall(id);
      }
    } else if(event is CallEventActionCallTimeout) {
      id=event.id;
      if(handledNativeActions.add('timeout:$id')) {
        try { await ref.read(callRepositoryProvider).markMissedIfRinging(id); } catch (_) {}
      }
    } else if(event is CallEventActionCallEnded) {
      id=event.callKitParams.id;
      if(handledNativeActions.add('ended:$id')) {
        try { await ref.read(callRepositoryProvider).leave(id); } catch (_) {}
        widget.router.go('/calls');
      }
    } else if(event is CallEventActionDidUpdateDevicePushTokenVoip) {
      await CallPlatformService.instance.registerVoipTokenIfAvailable();
    }
  }
  void _listen(){
    final user=Supabase.instance.client.auth.currentUser;if(user==null)return;
    channel=Supabase.instance.client.channel('incoming-call-alerts:${user.id}',opts:const RealtimeChannelConfig(private:true))
      ..onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',table:'call_participants',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'user_id',value:user.id),callback:(_)=>_check())
      ..subscribe((status,error){if(status==RealtimeSubscribeStatus.subscribed)_check();});
  }
  Future<void> _check() async {
    if(checking||!mounted)return;checking=true;
    try{
      final path=widget.router.routeInformationProvider.value.uri.path;
      if(path.startsWith('/call/'))return;
      final calls=await ref.read(callRepositoryProvider).incoming();
      if(calls.isEmpty||!mounted)return;
      final c=Map<String,dynamic>.from(calls.first['call_sessions'] as Map);
      final id=c['id'] as String;if(activeDialog==id)return;activeDialog=id;
      if(defaultTargetPlatform==TargetPlatform.android || defaultTargetPlatform==TargetPlatform.iOS) {
        if (!shownNativeCalls.add(id)) return;
        await CallPlatformService.instance.showIncomingFromPush({
          'callId': id,
          'callerName': (c['profiles'] as Map?)?['display_name'] ??
              (c['profiles'] as Map?)?['username'] ?? 'Connectly contact',
          'callType': c['call_type'],
        });
      } else {
        await showDialog<void>(context:context,barrierDismissible:false,builder:(dialogContext)=>AlertDialog(
          icon:Icon(c['call_type']=='video'?Icons.video_call:Icons.call,color:Theme.of(dialogContext).colorScheme.primary,size:38),
          title:Text(c['call_type']=='video'?'Incoming video call':'Incoming voice call'),
          content:const Text('Someone is calling you on Connectly.'),
          actions:[
            TextButton(onPressed:()async{Navigator.pop(dialogContext);await ref.read(callRepositoryProvider).decline(id);activeDialog=null;},child:const Text('Decline')),
            FilledButton.icon(onPressed:(){Navigator.pop(dialogContext);activeDialog=null;context.push('/call/$id');},icon:const Icon(Icons.call),label:const Text('Answer')),
          ],
        ));
      }
      activeDialog=null;
    }catch(_){}finally{checking=false;}
  }
  @override void dispose(){
    authSub?.cancel();
    callKitSub?.cancel();
    messageTapSub?.cancel();
    if(channel!=null)Supabase.instance.client.removeChannel(channel!);
    super.dispose();
  }
  @override Widget build(BuildContext context)=>widget.child;
}

class CallsHomePage extends ConsumerStatefulWidget {
  const CallsHomePage({super.key});
  @override ConsumerState<CallsHomePage> createState()=>_CallsHomePageState();
}
class _CallsHomePageState extends ConsumerState<CallsHomePage> {
  List<Map<String,dynamic>> incoming=[],history=[]; bool loading=true; RealtimeChannel? channel;
  CallRepository get repo=>ref.read(callRepositoryProvider);
  @override void initState(){super.initState();load();final uid=Supabase.instance.client.auth.currentUser!.id;
    channel=Supabase.instance.client.channel('my-calls:$uid',opts:const RealtimeChannelConfig(private:true))
      ..onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'call_participants',filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'user_id',value:uid),callback:(_)=>load())
      ..subscribe();
  }
  @override void dispose(){if(channel!=null)Supabase.instance.client.removeChannel(channel!);super.dispose();}
  Future<void> load() async {try{final a=await repo.incoming(),h=await repo.history();if(mounted)setState((){incoming=a;history=h;loading=false;});}catch(_){if(mounted)setState(()=>loading=false);}}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Calls'),actions:[
      IconButton(
        tooltip:'Call notification permissions',
        onPressed:() async {
          try { await FlutterCallkitIncoming.requestNotificationPermission({
            'title':'Connectly call alerts',
            'rationaleMessagePermission':'Allow notifications to receive incoming calls.',
            'postNotificationMessageRequired':'Enable Connectly notifications in Settings.',
          }); } catch (_) {}
          if(defaultTargetPlatform==TargetPlatform.android) {
            try {
              if(!await FlutterCallkitIncoming.canUseFullScreenIntent()) {
                await FlutterCallkitIncoming.requestFullIntentPermission();
              }
            } catch (_) {}
          }
        },
        icon:const Icon(Icons.notifications_active_outlined),
      ),
      IconButton(onPressed:load,icon:const Icon(Icons.refresh)),
    ]),
    body:loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),children:[
      if(incoming.isNotEmpty)...[
        Text('INCOMING CALLS',style:Theme.of(context).textTheme.labelLarge),
        const SizedBox(height:8),
        ...incoming.map((r){final c=Map<String,dynamic>.from(r['call_sessions'] as Map);return Card(child:ListTile(leading:CircleAvatar(child:Icon(c['call_type']=='video'?Icons.videocam:Icons.call)),title:Text(c['call_type']=='video'?'Incoming video call':'Incoming voice call'),subtitle:Text((c['profiles'] as Map?)?['display_name']??(c['profiles'] as Map?)?['username']??'Connectly member'),trailing:FilledButton(onPressed:()=>context.push('/call/${c['id']}'),child:const Text('Answer'))));}),
        const SizedBox(height:20),
      ],
      Text('RECENT CALLS',style:Theme.of(context).textTheme.labelLarge),
      const SizedBox(height:8),
      if(history.isEmpty)const Padding(padding:EdgeInsets.all(28),child:Center(child:Text('Your call history will appear here.'))),
      ...history.map((r){final c=Map<String,dynamic>.from(r['call_sessions'] as Map);final state=r['state'];final outgoing=c['initiator_id']==Supabase.instance.client.auth.currentUser?.id;return ListTile(
        leading:CircleAvatar(child:Icon(c['call_type']=='video'?Icons.videocam_outlined:Icons.call_outlined)),
        title:Text('${outgoing?'Outgoing':'Incoming'} ${c['call_type']=='video'?'video':'voice'} call'),
        subtitle:Text('${c['status']} • ${c['created_at'].toString().replaceFirst('T',' ').substring(0,16)}'),
        trailing:Icon(state=='declined'||state=='missed'||c['status']=='missed'?Icons.call_missed_outgoing:Icons.call_made),
      );}),
    ])),
  );
}

class CallPage extends ConsumerStatefulWidget {
  const CallPage({super.key,required this.callId});
  final String callId;
  @override ConsumerState<CallPage> createState()=>_CallPageState();
}
class _CallPageState extends ConsumerState<CallPage> with WidgetsBindingObserver {
  final Map<String,RTCPeerConnection> peers={};
  final Set<String> creatingPeers={};
  final Map<String,RTCVideoRenderer> renderers={};
  final Map<String,MediaStream> remoteStreams={};
  final Map<String,List<RTCIceCandidate>> pendingIce={};
  final Set<String> handledSignals={};
  final Set<String> processingSignals={};
  MediaStream? localStream; RTCVideoRenderer? localRenderer;
  List<Map<String,dynamic>> members=[];
  Map<String,dynamic>? call;
  List<Map<String,dynamic>> iceServers = CallNetworkConfig.fallbackIceServers;
  final Map<String, Timer> reconnectTimers = <String, Timer>{};
  final Map<String, int> reconnectAttempts = <String, int>{};
  String adaptiveTier = '';
  Timer? heartbeatTimer;
  Timer? turnRefreshTimer;
  DateTime? lastTurnRefreshAt;
  bool nativeCallConnected = false;
  RealtimeChannel? signalsChannel,participantsChannel,callChannel;
  bool loading=true,muted=false,cameraOff=false,speakerOn=false,ended=false,connecting=true;
  String quality='Checking network…'; Timer? qualityTimer,ringTimeoutTimer;
  String get uid=>Supabase.instance.client.auth.currentUser!.id;
  CallRepository get repo=>ref.read(callRepositoryProvider);

  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_boot();}
  Future<void> _boot() async {
    try {
      call=await repo.call(widget.callId);
      members=await repo.participants(widget.callId);
      iceServers=await repo.iceServers(widget.callId);
      lastTurnRefreshAt=DateTime.now();
      if (call!['initiator_id'] == uid) {
        final peer = members.firstWhere((m)=>m['user_id']!=uid,orElse:()=>{});
        final profile = peer['profiles'] is Map ? peer['profiles'] as Map : <String,dynamic>{};
        final peerName = (profile['display_name'] ?? profile['username'] ?? 'Connectly contact').toString();
        try {
          await FlutterCallkitIncoming.startCall(CallKitParams(
            id: widget.callId,
            nameCaller: peerName,
            appName: 'Connectly',
            handle: 'Connectly call',
            type: call!['call_type']=='video'?1:0,
            extra: <String,dynamic>{'callId':widget.callId},
            callingNotification: const NotificationParams(
              showNotification: true,
              isShowCallback: true,
              subtitle: 'Calling…',
              callbackText: 'Hang up',
            ),
            android: const AndroidParams(isCustomNotification: true),
            ios: const IOSParams(handleType:'generic',supportsVideo:true),
          ));
        } catch (_) {}
      }
      await CallPlatformService.instance.registerVoipTokenIfAvailable();
      if(const {'ended','declined','missed'}.contains(call!['status'])){if(mounted)context.pop();return;}
      if(call!['call_type']=='video'){localRenderer=RTCVideoRenderer();await localRenderer!.initialize();}
      if(defaultTargetPlatform==TargetPlatform.iOS){await Helper.ensureAudioSession();}
      localStream=await navigator.mediaDevices.getUserMedia({
        'audio':{'echoCancellation':true,'noiseSuppression':true,'autoGainControl':true},
        'video':call!['call_type']=='video'?{'facingMode':'user','width':{'ideal':1280},'height':{'ideal':720},'frameRate':{'ideal':24,'max':30}}:false,
      });
      if(localRenderer!=null)localRenderer!.srcObject=localStream;
      final latestBeforeAnswer=await repo.call(widget.callId);
      if(const {'ended','declined','missed'}.contains(latestBeforeAnswer['status'])){ended=true;await _disposeMedia();if(mounted)context.pop();return;}
      final me=members.firstWhere((m)=>m['user_id']==uid,orElse:()=>{});
      if(me.isEmpty || me['state']!='joined') await repo.answer(widget.callId);
      _subscribe();
      final latestCall=await repo.call(widget.callId);
      if(const {'ended','declined','missed'}.contains(latestCall['status'])){await _finishRemote();return;}
      await _processPendingSignals();
      await _syncPeers();
      qualityTimer=Timer.periodic(const Duration(seconds:5),(_)=>_measureQuality());
      heartbeatTimer=Timer.periodic(const Duration(seconds:20),(_) async {
        try { await repo.heartbeat(widget.callId); } catch (_) {}
        try { await repo.markMissedIfRinging(widget.callId); } catch (_) {}
      });
      _scheduleTurnRefresh();
      if(call!['initiator_id']==uid&&call!['status']=='ringing'){ringTimeoutTimer=Timer(const Duration(seconds:45),() async {try{await repo.markMissedIfRinging(widget.callId);}catch(_){}});}
      if(mounted)setState(()=>loading=false);
    } catch(e) {
      try {
        final me=members.firstWhere((m)=>m['user_id']==uid,orElse:()=>{});
        if(me.isNotEmpty){if(me['state']=='ringing'){await repo.decline(widget.callId);}else{await repo.leave(widget.callId);}}
      } catch(_){}
      try { await FlutterCallkitIncoming.endCall(widget.callId); } catch (_) {}
      await _disposeMedia();
      if(mounted){setState(()=>loading=false);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not start call: $e')));}
    }
  }

  void _subscribe(){
    final client=Supabase.instance.client;
    signalsChannel=client.channel('call-signals:${widget.callId}',opts:const RealtimeChannelConfig(private:true))
      ..onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',table:'call_signals',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'call_id',value:widget.callId),callback:(p){final n=p.newRecord;if(n['target_id']==uid)_handleSignal(Map<String,dynamic>.from(n));})
      ..subscribe((status,error){if(status==RealtimeSubscribeStatus.subscribed)_processPendingSignals();});
    participantsChannel=client.channel('call-members:${widget.callId}',opts:const RealtimeChannelConfig(private:true))
      ..onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'call_participants',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'call_id',value:widget.callId),callback:(_)=>_syncPeers())
      ..subscribe();
    callChannel=client.channel('call-state:${widget.callId}',opts:const RealtimeChannelConfig(private:true))
      ..onPostgresChanges(event:PostgresChangeEvent.update,schema:'public',table:'call_sessions',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'id',value:widget.callId),callback:(p){if(p.newRecord['status']=='ended'||p.newRecord['status']=='declined'||p.newRecord['status']=='missed')_finishRemote();})
      ..subscribe();
  }

  Future<void> _syncPeers() async {
    if(ended || localStream==null)return;
    try{
      members=await repo.participants(widget.callId);
      final joined=members.where((m)=>m['user_id']!=uid && m['state']=='joined').toList();
      final joinedIds=joined.map((m)=>m['user_id'] as String).toSet();
      for(final stale in peers.keys.where((id)=>!joinedIds.contains(id)).toList()){await peers.remove(stale)?.close();final r=renderers.remove(stale);if(r!=null){r.srcObject=null;await r.dispose();}remoteStreams.remove(stale);}
      for(final m in joined){final peer=m['user_id'] as String;if(!peers.containsKey(peer))await _createPeer(peer,offer:uid.compareTo(peer)<0);}
      if(mounted)setState(()=>connecting=joined.isEmpty || remoteStreams.isEmpty);
    }catch(_){}
  }

  Future<void> _createPeer(String peerId,{required bool offer}) async {
    if(creatingPeers.contains(peerId)){
      while(creatingPeers.contains(peerId)&&!ended){await Future<void>.delayed(const Duration(milliseconds:20));}
    }
    if(peers.containsKey(peerId)||localStream==null||ended)return;
    creatingPeers.add(peerId);
    RTCPeerConnection? created;
    try {
      final pc=await createPeerConnection({
        'iceServers': iceServers,
        'iceTransportPolicy': 'all',
        'bundlePolicy': 'max-bundle',
        'rtcpMuxPolicy': 'require',
        'iceCandidatePoolSize': 2,
        'sdpSemantics':'unified-plan',
      });
      created=pc;peers[peerId]=pc;
      for(final track in localStream!.getTracks()){await pc.addTrack(track,localStream!);}
      pc.onIceCandidate=(candidate){if(candidate.candidate!=null){repo.sendSignal(callId:widget.callId,targetId:peerId,kind:'ice',payload:{
        'candidate':candidate.candidate,'sdpMid':candidate.sdpMid,'sdpMLineIndex':candidate.sdpMLineIndex,
      }).catchError((_){ });}};
      pc.onTrack=(event) async {
        if(event.streams.isNotEmpty){
          remoteStreams[peerId]=event.streams.first;
          if(!renderers.containsKey(peerId)){final renderer=RTCVideoRenderer();await renderer.initialize();renderer.srcObject=event.streams.first;renderers[peerId]=renderer;}
          if(mounted)setState(()=>connecting=false);
        }
      };
      pc.onConnectionState=(state){
        if(state==RTCPeerConnectionState.RTCPeerConnectionStateConnected){
          reconnectAttempts.remove(peerId);
          reconnectTimers.remove(peerId)?.cancel();
          if(!nativeCallConnected){
            nativeCallConnected=true;
            FlutterCallkitIncoming.setCallConnected(widget.callId).catchError((_){});
          }
        }
        if(mounted)setState(()=>quality=state==RTCPeerConnectionState.RTCPeerConnectionStateConnected
            ?'Connected':state.toString().replaceAll('RTCPeerConnectionState',''));
      };
      pc.onIceConnectionState=(state){
        if(state==RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
            state==RTCIceConnectionState.RTCIceConnectionStateFailed){
          if(mounted)setState(()=>quality=state==RTCIceConnectionState.RTCIceConnectionStateFailed
              ?'Connection lost — restoring media':'Reconnecting…');
          _scheduleRecovery(peerId, pc, immediate: state==RTCIceConnectionState.RTCIceConnectionStateFailed);
        } else if(state==RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state==RTCIceConnectionState.RTCIceConnectionStateCompleted){
          reconnectTimers.remove(peerId)?.cancel();
          reconnectAttempts.remove(peerId);
        }
      };
      if(offer){
        final desc=await pc.createOffer({'offerToReceiveAudio':true,'offerToReceiveVideo':call!['call_type']=='video'});
        await pc.setLocalDescription(desc);
        await repo.sendSignal(callId:widget.callId,targetId:peerId,kind:'offer',payload:{'sdp':desc.sdp,'type':desc.type});
      }
    } catch (_) {
      final failed=created;if(failed!=null){peers.remove(peerId);await failed.close();}
      rethrow;
    } finally {
      creatingPeers.remove(peerId);
    }
  }

  bool _containsTurnRelay(List<Map<String,dynamic>> servers) => servers.any((server) {
    final urls = server['urls'];
    if (urls is String) return urls.startsWith('turn:') || urls.startsWith('turns:');
    if (urls is List) {
      return urls.whereType<String>().any((url)=>url.startsWith('turn:') || url.startsWith('turns:'));
    }
    return false;
  });

  bool get _hasTurnRelay => _containsTurnRelay(iceServers);

  void _scheduleTurnRefresh() {
    turnRefreshTimer?.cancel();
    if (ended || !_hasTurnRelay) return;
    turnRefreshTimer = Timer(const Duration(hours: 5), _refreshTurnCredentials);
  }

  Future<void> _refreshTurnCredentials() async {
    if (ended || !_hasTurnRelay) return;
    try {
      final refreshed = await repo.iceServers(widget.callId);
      final refreshedHasTurn = refreshed.any((server) {
        final urls = server['urls'];
        if (urls is String) return urls.startsWith('turn:') || urls.startsWith('turns:');
        if (urls is List) return urls.whereType<String>().any((url)=>url.startsWith('turn:') || url.startsWith('turns:'));
        return false;
      });
      if (!refreshedHasTurn) {
        // Keep the currently working relay configuration and retry shortly;
        // a transient backend outage must not downgrade a live call to STUN.
        turnRefreshTimer?.cancel();
        if (!ended) turnRefreshTimer = Timer(const Duration(minutes: 2), _refreshTurnCredentials);
        return;
      }
      iceServers = refreshed;
      lastTurnRefreshAt = DateTime.now();
      for (final entry in peers.entries.toList()) {
        final pc = entry.value;
        await pc.setConfiguration({
          'iceServers': iceServers,
          'iceTransportPolicy': 'all',
          'bundlePolicy': 'max-bundle',
          'rtcpMuxPolicy': 'require',
          'iceCandidatePoolSize': 2,
          'sdpSemantics': 'unified-plan',
        });
        await pc.restartIce();
        final offer = await pc.createOffer({'iceRestart': true});
        await pc.setLocalDescription(offer);
        await repo.sendSignal(
          callId: widget.callId,
          targetId: entry.key,
          kind: 'renegotiate',
          payload: {'sdp': offer.sdp, 'type': offer.type},
        );
      }
      _scheduleTurnRefresh();
    } catch (_) {
      // A transient credential-service failure should not terminate an
      // otherwise healthy media session. Retry after a short delay.
      turnRefreshTimer?.cancel();
      if (!ended) turnRefreshTimer = Timer(const Duration(minutes: 2), _refreshTurnCredentials);
    }
  }

  void _scheduleRecovery(String peerId, RTCPeerConnection pc, {bool immediate=false}) {
    if (ended || !identical(peers[peerId], pc)) return;
    if (reconnectTimers.containsKey(peerId)) return;
    final attempt = reconnectAttempts[peerId] ?? 0;
    if (attempt >= 4) {
      if (mounted) setState(()=>quality='Unable to reconnect — check your network');
      return;
    }
    final delay = immediate ? Duration.zero : Duration(seconds: [3, 6, 12, 20][attempt]);
    reconnectTimers[peerId] = Timer(delay, () async {
      reconnectTimers.remove(peerId);
      await _restartPeer(peerId, pc);
    });
  }

  Future<void> _restartPeer(String peerId, RTCPeerConnection pc) async {
    if (ended || !identical(peers[peerId], pc)) return;
    final attempt = reconnectAttempts[peerId] ?? 0;
    reconnectAttempts[peerId] = attempt + 1;
    try {
      // Refresh expiring relay credentials before every ICE restart.
      final refreshedIceServers = await repo.iceServers(widget.callId);
      if (_containsTurnRelay(refreshedIceServers)) {
        iceServers = refreshedIceServers;
        lastTurnRefreshAt = DateTime.now();
        _scheduleTurnRefresh();
      } else if (_hasTurnRelay) {
        iceServers = [...iceServers, ...refreshedIceServers];
        turnRefreshTimer?.cancel();
        turnRefreshTimer = Timer(const Duration(minutes: 2), _refreshTurnCredentials);
      } else {
        iceServers = refreshedIceServers;
      }
      await pc.setConfiguration({
        'iceServers': iceServers,
        'iceTransportPolicy': 'all',
        'bundlePolicy': 'max-bundle',
        'rtcpMuxPolicy': 'require',
        'iceCandidatePoolSize': 2,
        'sdpSemantics': 'unified-plan',
      });
      await pc.restartIce();
      final offer = await pc.createOffer({'iceRestart': true});
      await pc.setLocalDescription(offer);
      await repo.sendSignal(
        callId: widget.callId,
        targetId: peerId,
        kind: 'renegotiate',
        payload: {'sdp': offer.sdp, 'type': offer.type},
      );
      Timer(const Duration(seconds: 12), () async {
        if (ended || !identical(peers[peerId], pc)) return;
        final state = await pc.getIceConnectionState();
        if (state != RTCIceConnectionState.RTCIceConnectionStateConnected &&
            state != RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _scheduleRecovery(peerId, pc);
        }
      });
    } catch (_) {
      if (mounted) setState(()=>quality='Reconnection attempt ${attempt + 1} failed');
      if (attempt + 1 < 4) _scheduleRecovery(peerId, pc);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !ended) {
      _resumeCallRecovery();
    }
  }

  Future<void> _resumeCallRecovery() async {
    try {
      final latest = await repo.call(widget.callId);
      if (const {'ended','declined','missed'}.contains(latest['status'])) {
        await _finishRemote();
        return;
      }
      await repo.heartbeat(widget.callId);
      if (_hasTurnRelay && lastTurnRefreshAt != null &&
          DateTime.now().difference(lastTurnRefreshAt!) > const Duration(hours: 4)) {
        await _refreshTurnCredentials();
      }
      for (final entry in peers.entries) {
        final state = await entry.value.getIceConnectionState();
        if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
            state == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
          reconnectAttempts[entry.key] = 0;
          _scheduleRecovery(entry.key, entry.value, immediate: true);
        }
      }
      await _processPendingSignals();
    } catch (_) {}
  }

  Future<void> _applyAdaptiveVideoProfile(String tier, int bitrate, int fps, double scale) async {
    if (tier == adaptiveTier || ended) return;
    adaptiveTier = tier;
    for (final pc in peers.values) {
      try {
        final senders = await pc.getSenders();
        for (final sender in senders) {
          if (sender.track?.kind != 'video') continue;
          final parameters = sender.parameters;
          final encodings =
              parameters.encodings ?? <RTCRtpEncoding>[];
          if (encodings.isEmpty) continue;
          for (final encoding in encodings) {
            encoding.maxBitrate = bitrate;
            encoding.maxFramerate = fps;
            encoding.scaleResolutionDownBy = scale;
          }
          await sender.setParameters(parameters);
        }
      } catch (_) {
        // Some device codecs reject live parameter updates. Continue the call.
      }
    }
  }

  Future<void> _processPendingSignals() async {
    final rows=await repo.pendingSignals(widget.callId);
    for(final row in rows){await _handleSignal(row);}
  }

  Future<void> _handleSignal(Map<String,dynamic> row) async {
    final id=row['id'] as String;
    if(handledSignals.contains(id)||!processingSignals.add(id))return;
    final peer=row['sender_id'] as String;final kind=row['signal_type'] as String;
    try{
      if(!peers.containsKey(peer))await _createPeer(peer,offer:false);
      final pc=peers[peer];if(pc==null)return;
      final payload=Map<String,dynamic>.from(row['payload'] as Map);
      if(kind=='offer'||kind=='renegotiate'){
        final signalingState = await pc.getSignalingState();
        if (signalingState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          // Deterministic glare handling: the lower user id is impolite and
          // keeps its offer; the higher user id rolls back and accepts it.
          if (uid.compareTo(peer) < 0) {
            await repo.consumeSignal(id);
            handledSignals.add(id);
            return;
          }
          await pc.setLocalDescription(RTCSessionDescription(null, 'rollback'));
        }
        await pc.setRemoteDescription(RTCSessionDescription(payload['sdp'] as String,payload['type'] as String));
        for(final c in pendingIce.remove(peer)??<RTCIceCandidate>[]){await pc.addCandidate(c);}
        final answer=await pc.createAnswer({'offerToReceiveAudio':true,'offerToReceiveVideo':call!['call_type']=='video'});
        await pc.setLocalDescription(answer);
        await repo.sendSignal(callId:widget.callId,targetId:peer,kind:'answer',payload:{'sdp':answer.sdp,'type':answer.type});
      }else if(kind=='answer'){
        await pc.setRemoteDescription(RTCSessionDescription(payload['sdp'] as String,payload['type'] as String));
        for(final c in pendingIce.remove(peer)??<RTCIceCandidate>[]){await pc.addCandidate(c);}
      }else if(kind=='ice'){
        final c=RTCIceCandidate(payload['candidate'] as String,payload['sdpMid'] as String?,payload['sdpMLineIndex'] as int?);
        if(await pc.getRemoteDescription()!=null){await pc.addCandidate(c);}else{(pendingIce[peer]??=[]).add(c);}
      }
      await repo.consumeSignal(id);
      handledSignals.add(id);
    }catch(_){}finally{processingSignals.remove(id);}
  }

  Future<void> _measureQuality() async {
    if(peers.isEmpty) return;
    try {
      var rtt = 0;
      var lost = 0;
      var received = 0;
      var remoteFractionLoss = 0.0;
      var outgoing = 0;
      for (final pc in peers.values) {
        final stats = await pc.getStats();
        for (final report in stats) {
          final values = report.values;
          final type = report.type;
          if (type == 'candidate-pair' && values['state'] == 'succeeded') {
            if (values['currentRoundTripTime'] is num) {
              final sampleMs = ((values['currentRoundTripTime'] as num) * 1000).round();
              if (sampleMs > rtt) rtt = sampleMs;
            }
            if (values['availableOutgoingBitrate'] is num) {
              final sampleBitrate = (values['availableOutgoingBitrate'] as num).round();
              if (outgoing == 0 || sampleBitrate < outgoing) outgoing = sampleBitrate;
            }
          }
          if (type == 'inbound-rtp') {
            if (values['packetsLost'] is num) lost += (values['packetsLost'] as num).round();
            if (values['packetsReceived'] is num) received += (values['packetsReceived'] as num).round();
          }
          if (type == 'remote-inbound-rtp' && values['fractionLost'] is num) {
            final sample = (values['fractionLost'] as num).toDouble();
            if (sample > remoteFractionLoss) remoteFractionLoss = sample;
          }
        }
      }
      final localLoss = (lost + received) == 0 ? 0 : (lost * 100 / (lost + received)).round();
      final loss = localLoss > (remoteFractionLoss * 100).round() ? localLoss : (remoteFractionLoss * 100).round();
      final tier = CallRules.adaptiveVideoTier(
        roundTripMs: rtt,
        packetLossPercent: loss,
        availableOutgoingBitrate: outgoing,
      );
      if (call?['call_type'] == 'video') {
        if (tier == 'poor') {
          await _applyAdaptiveVideoProfile('poor', 220000, 12, 2.5);
        } else if (tier == 'balanced') {
          await _applyAdaptiveVideoProfile('balanced', 550000, 18, 1.6);
        } else {
          await _applyAdaptiveVideoProfile('good', 1200000, 24, 1.0);
        }
      }
      if (mounted) {
        setState(()=>quality=CallRules.qualityLabel(roundTripMs:rtt,packetLossPercent:loss,availableOutgoingBitrate:outgoing));
      }
    } catch (_) {}
  }

  Future<void> _finishRemote() async {
    if(ended)return;
    ended=true;
    try { await FlutterCallkitIncoming.endCall(widget.callId); } catch (_) {}
    await _disposeMedia();
    if(mounted)context.pop();
  }
  Future<void> _end() async {
    if(ended)return;ended=true;
    try{await repo.leave(widget.callId);}catch(_){}
    try{await FlutterCallkitIncoming.endCall(widget.callId);}catch(_){}
    await _disposeMedia();if(mounted)context.pop();
  }
  Future<void> _disposeMedia() async {
    qualityTimer?.cancel();
    ringTimeoutTimer?.cancel();
    heartbeatTimer?.cancel();
    turnRefreshTimer?.cancel();
    for(final timer in reconnectTimers.values){timer.cancel();}
    reconnectTimers.clear();
    for(final pc in peers.values){await pc.close();await pc.dispose();}
    peers.clear();
    for(final r in renderers.values){r.srcObject=null;await r.dispose();}
    renderers.clear();remoteStreams.clear();
    localRenderer?.srcObject=null;await localRenderer?.dispose();localRenderer=null;
    for(final t in localStream?.getTracks()??<MediaStreamTrack>[]){t.stop();}
    await localStream?.dispose();localStream=null;
    for(final c in [signalsChannel,participantsChannel,callChannel]){if(c!=null)await Supabase.instance.client.removeChannel(c);}
  }

  void _toggleMute(){muted=!muted;for(final t in localStream?.getAudioTracks()??<MediaStreamTrack>[]){t.enabled=!muted;}setState((){});}
  void _toggleCamera(){cameraOff=!cameraOff;for(final t in localStream?.getVideoTracks()??<MediaStreamTrack>[]){t.enabled=!cameraOff;}setState((){});}
  Future<void> _toggleSpeaker() async {speakerOn=!speakerOn;try{await Helper.setSpeakerphoneOn(speakerOn);}catch(_){}if(mounted)setState((){});}
  Future<void> _switchCamera() async {final tracks=localStream?.getVideoTracks()??[];if(tracks.isNotEmpty)await Helper.switchCamera(tracks.first);}

  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    if(!ended){
      ended=true;
      // Best-effort lifecycle closure. The server heartbeat expiry handles
      // process death and abrupt network loss on the next participant check.
      repo.leave(widget.callId).catchError((_){});
      FlutterCallkitIncoming.endCall(widget.callId).catchError((_){});
      _disposeMedia();
    }
    super.dispose();
  }
  @override Widget build(BuildContext context){
    final video=call?['call_type']=='video';
    return Scaffold(
      backgroundColor:const Color(0xFF10131D),
      appBar:AppBar(backgroundColor:const Color(0xFF10131D),foregroundColor:Colors.white,title:Text(video?'Connectly video call':'Connectly voice call'),actions:[IconButton(onPressed:()=>context.push('/calls'),icon:const Icon(Icons.history))]),
      body:loading?const Center(child:CircularProgressIndicator()):SafeArea(child:Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Text(quality,style:const TextStyle(color:Colors.white70))),
        Expanded(child:video? _videoGrid():_voiceStage()),
        Padding(padding:const EdgeInsets.fromLTRB(20,16,20,28),child:Wrap(alignment:WrapAlignment.center,spacing:18,runSpacing:14,children:[
          _control(muted?Icons.mic_off:Icons.mic,muted?'Unmute':'Mute',_toggleMute,active:muted),
          if(video)_control(cameraOff?Icons.videocam_off:Icons.videocam,cameraOff?'Camera on':'Camera off',_toggleCamera,active:cameraOff),
          if(defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.iOS)_control(speakerOn?Icons.volume_up:Icons.hearing,speakerOn?'Speaker':'Earpiece',_toggleSpeaker,active:speakerOn),
          if(video)_control(Icons.cameraswitch,'Flip',_switchCamera),
          _control(Icons.call_end,'End',_end,danger:true),
        ])),
      ])),
    );
  }
  Widget _control(IconData icon,String label,VoidCallback onTap,{bool active=false,bool danger=false})=>SizedBox(width:70,child:Column(mainAxisSize:MainAxisSize.min,children:[
    Material(color:danger?Colors.red:active?Colors.white24:Colors.white12,shape:const CircleBorder(),child:IconButton(onPressed:onTap,icon:Icon(icon,color:Colors.white,size:25))),
    const SizedBox(height:5),Text(label,style:const TextStyle(color:Colors.white70,fontSize:11)),
  ]));
  Widget _voiceStage(){
    final others=members.where((m)=>m['user_id']!=uid&&m['state']=='joined').toList();
    return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
      CircleAvatar(radius:58,backgroundColor:Colors.white12,child:Icon(Icons.person,size:56,color:Colors.white.withOpacity(.85))),
      const SizedBox(height:20),Text(others.isEmpty?'Calling…':others.map((m)=>((m['profiles'] as Map?)?['display_name']??(m['profiles'] as Map?)?['username']??'Connectly member')).join(', '),style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w600)),
      const SizedBox(height:8),Text('${others.length+1} participant${others.length==0?'':'s'}',style:const TextStyle(color:Colors.white60)),
      if(connecting)const Padding(padding:EdgeInsets.all(20),child:Text('Waiting for the other person to join',style:TextStyle(color:Colors.white54))),
    ]));
  }
  Widget _videoGrid(){
    final tiles=<Widget>[];
    if(localRenderer!=null)tiles.add(_videoTile(localRenderer!,'You'));
    for(final e in renderers.entries){final m=members.firstWhere((x)=>x['user_id']==e.key,orElse:()=>{});final p=m['profiles'] is Map ? m['profiles'] as Map : <String,dynamic>{};tiles.add(_videoTile(e.value,p['display_name']?.toString()??'Connectly member'));}
    if(tiles.length==1)tiles.add(const Center(child:Text('Waiting for others…',style:TextStyle(color:Colors.white70))));
    return GridView.count(crossAxisCount:tiles.length<=2?1:2,childAspectRatio:tiles.length<=2?1.2:.85,padding:const EdgeInsets.all(12),children:tiles);
  }
  Widget _videoTile(RTCVideoRenderer renderer,String label)=>ClipRRect(borderRadius:BorderRadius.circular(22),child:Stack(fit:StackFit.expand,children:[
    RTCVideoView(renderer,objectFit:RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
    Positioned(left:12,bottom:12,child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:Colors.black54,borderRadius:BorderRadius.circular(20)),child:Text(label,style:const TextStyle(color:Colors.white)))),
  ]));
}
