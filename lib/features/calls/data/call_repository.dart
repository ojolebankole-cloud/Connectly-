import 'package:supabase_flutter/supabase_flutter.dart';
import 'call_network_config.dart';

class CallRepository {
  CallRepository(this.client);
  final SupabaseClient client;
  String get uid => client.auth.currentUser!.id;

  Future<String> startCall({required String scopeType, required String scopeId, required String callType}) async {
    if (!const {'voice','video'}.contains(callType) || !const {'conversation','group'}.contains(scopeType)) {
      throw ArgumentError('Unsupported call type or destination.');
    }
    final id=await client.rpc('start_connectly_call',params:{
      'p_scope_type':scopeType,'p_scope_id':scopeId,'p_call_type':callType,
    });
    final callId = id as String;
    // The server validates the caller and fans out only to invited participants.
    // Failure to deliver a push must never prevent an otherwise valid call.
    try {
      await client.functions.invoke(
        'connectly-send-call-alert',
        body: {'call_id': callId},
      );
    } catch (_) {}
    return callId;
  }

  Future<List<Map<String,dynamic>>> participants(String callId) async =>
      (await client.from('call_participants').select('call_id,user_id,role,state,joined_at,profiles!call_participants_user_id_fkey(id,username,display_name,avatar_path)')
        .eq('call_id',callId)).cast<Map<String,dynamic>>();

  Future<Map<String,dynamic>> call(String callId) async =>
      (await client.from('call_sessions').select().eq('id',callId).single()).cast<String,dynamic>();

  Future<List<Map<String, dynamic>>> iceServers(String callId) =>
      CallNetworkConfig(client).loadIceServersOrFallback(callId);

  Future<void> heartbeat(String callId) async {
    await client.rpc('heartbeat_connectly_call', params: {'p_call_id': callId});
  }

  Future<void> reapStaleCalls() async {
    final active = await client.from('call_participants')
        .select('call_id').eq('user_id', uid).eq('state', 'joined');
    for (final row in active) {
      try {
        await client.rpc('expire_stale_call', params: {'p_call_id': row['call_id']});
      } catch (_) {}
    }
  }

  Future<void> answer(String callId) async {
    final session = await call(callId);
    if (const {'ended','declined','missed'}.contains(session['status'])) {
      throw StateError('This call has already ended.');
    }
    final row = await client.from('call_participants').select('state')
        .eq('call_id',callId).eq('user_id',uid).maybeSingle();
    final state = row?['state'];
    final now = DateTime.now().toUtc().toIso8601String();
    if (state == 'ringing') {
      await client.from('call_participants').update({
        'state':'joined','joined_at':now,'last_seen_at':now,
      }).eq('call_id',callId).eq('user_id',uid).eq('state','ringing');
    } else if (state == 'joined') {
      // A native CallKit/Telecom action may have already accepted the call.
      await client.from('call_participants').update({'last_seen_at':now})
          .eq('call_id',callId).eq('user_id',uid).eq('state','joined');
    } else {
      throw StateError('This call is no longer available to answer.');
    }
    await client.from('call_sessions').update({'status':'active'})
        .eq('id',callId).eq('status','ringing');
  }

  Future<void> decline(String callId) async {
    await client.from('call_participants').update({'state':'declined'})
        .eq('call_id',callId).eq('user_id',uid).eq('state','ringing');
    await _endIfNoJoined(callId);
  }

  Future<void> leave(String callId) async {
    await client.from('call_participants').update({'state':'left'})
        .eq('call_id',callId).eq('user_id',uid).inFilter('state',['joined','ringing']);
    await _endIfNoJoined(callId);
  }

  Future<void> _endIfNoJoined(String callId) async {
    final c = await client.from('call_sessions').select('initiator_id,status').eq('id',callId).single();
    final rows = await client.from('call_participants').select('user_id,state').eq('call_id',callId);
    final otherLive = rows.any((r)=>r['user_id']!=c['initiator_id'] && (r['state']=='joined'||r['state']=='ringing'));
    final hostLeft = c['initiator_id']==uid && rows.any((r)=>r['user_id']==uid && r['state']=='left');
    if (hostLeft) {
      await client.from('call_sessions').update({'status':'ended','ended_at':DateTime.now().toUtc().toIso8601String()})
          .eq('id',callId).inFilter('status',['ringing','active']);
    } else if (!otherLive && const {'ringing','active'}.contains(c['status'])) {
      final wasDeclined = rows.any((r)=>r['state']=='declined');
      final nextStatus = c['status']=='ringing' && wasDeclined ? 'declined' : 'ended';
      await client.from('call_sessions').update({'status':nextStatus,'ended_at':DateTime.now().toUtc().toIso8601String()})
          .eq('id',callId).eq('status',c['status']);
    }
  }

  Future<void> sendSignal({required String callId, required String targetId, required String kind, required Map<String,dynamic> payload}) async {
    await client.from('call_signals').insert({
      'call_id':callId,'sender_id':uid,'target_id':targetId,'signal_type':kind,'payload':payload,
    });
  }

  Future<List<Map<String,dynamic>>> pendingSignals(String callId) async =>
      (await client.from('call_signals').select('id,sender_id,target_id,signal_type,payload,created_at')
        .eq('call_id',callId).eq('target_id',uid).order('created_at')).cast<Map<String,dynamic>>();

  Future<void> consumeSignal(String id) async {
    await client.from('call_signals').delete().eq('id',id).eq('target_id',uid);
  }

  Future<List<Map<String,dynamic>>> incoming() async {
    await reapStaleCalls();
    final rows = (await client.from('call_participants')
      .select('call_id,state,call_sessions!inner(id,initiator_id,scope_type,scope_id,call_type,status,created_at,profiles!call_sessions_initiator_id_fkey(display_name,username,avatar_path))')
      .eq('user_id',uid).eq('state','ringing').inFilter('call_sessions.status',['ringing','active'])
      .order('created_at',referencedTable:'call_sessions',ascending:false).limit(30)).cast<Map<String,dynamic>>();
    final now=DateTime.now().toUtc();
    final active=<Map<String,dynamic>>[];
    for(final row in rows){
      final c=Map<String,dynamic>.from(row['call_sessions'] as Map);
      final created=DateTime.tryParse(c['created_at']?.toString()??'')?.toUtc();
      if(c['status']=='ringing'&&created!=null&&now.difference(created)>const Duration(seconds:45)){
        await client.rpc('expire_stale_call',params:{'p_call_id':c['id']});
        final latest=await client.from('call_sessions').select('status').eq('id',c['id']).maybeSingle();
        if(latest!=null&&const {'ringing','active'}.contains(latest['status']))active.add(row);
      }else{active.add(row);}
    }
    return active;
  }

  Future<void> markMissedIfRinging(String callId) async {
    await client.rpc('expire_stale_call',params:{'p_call_id':callId});
  }

  Future<List<Map<String,dynamic>>> history() async {
    final rows = await client.from('call_participants')
      .select('call_id,state,joined_at,call_sessions!inner(id,initiator_id,scope_type,scope_id,call_type,status,created_at,ended_at,profiles!call_sessions_initiator_id_fkey(display_name,username,avatar_path))')
      .eq('user_id',uid).neq('state','ringing')
      .order('created_at',referencedTable:'call_sessions',ascending:false).limit(100);
    return rows.cast<Map<String,dynamic>>();
  }
}
