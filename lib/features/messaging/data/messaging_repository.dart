import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../media/data/media_repository.dart';

class MessagingRepository {
  MessagingRepository(this.client);
  final SupabaseClient client;
  String get uid => client.auth.currentUser!.id;

  Future<String> openDirect(String otherId) async {
    final result = await client.rpc('open_direct_conversation',params:{'p_other':otherId});
    return result as String;
  }

  Future<List<Map<String,dynamic>>> conversations({bool archived=false}) async {
    final memberships = await client.from('conversation_members')
      .select('conversation_id,last_read_at,conversations(id,user_a,user_b,last_message_at,updated_at)')
      .eq('user_id',uid).order('last_read_at',ascending:false);
    if (memberships.isEmpty) return [];
    final ids = memberships.map((e)=>e['conversation_id'] as String).toList();
    final settings = await client.from('conversation_user_settings').select().eq('user_id',uid).inFilter('conversation_id',ids);
    final settingMap = {for(final s in settings) s['conversation_id'] as String:s};
    final rows = <Map<String,dynamic>>[];
    for(final m in memberships) {
      final c = Map<String,dynamic>.from(m['conversations'] as Map);
      final s = settingMap[m['conversation_id']] ?? {};
      if ((s['archived_at'] != null) != archived) continue;
      final other = c['user_a']==uid ? c['user_b'] : c['user_a'];
      final profile = await client.from('profiles').select('id,username,display_name,avatar_path,is_verified').eq('id',other).maybeSingle();
      final safeLast = await client.from('messages')
          .select('id,body,message_type,story_reply,story_context,sticker_id,file_name,sender_id,created_at,deleted_at')
          .eq('conversation_id',c['id'])
          .order('created_at',ascending:false)
          .limit(1)
          .maybeSingle();
      final unread = await unreadCount(c['id'] as String);
      rows.add({...c,'other_profile':profile,'last_message':safeLast,'unread_count':unread,'settings':s});
    }
    rows.sort((a,b) {
      final ap=(a['settings'] as Map)['pinned_at']; final bp=(b['settings'] as Map)['pinned_at'];
      if(ap!=null && bp==null) return -1; if(ap==null && bp!=null) return 1;
      return (b['last_message_at']??b['updated_at']).toString().compareTo((a['last_message_at']??a['updated_at']).toString());
    });
    return rows;
  }

  static const int messagePageSize = 60;

  Future<List<Map<String,dynamic>>> messages(
    String conversationId, {
    int limit = messagePageSize,
    String? beforeCreatedAt,
    String? beforeId,
  }) async {
    var query = client.from('messages')
      .select('id,conversation_id,sender_id,body,message_type,story_reply,story_context,sticker_id,media_path,file_name,mime_type,file_size,reply_to_id,forwarded_from_id,edited_at,deleted_at,created_at,profiles!messages_sender_id_fkey(id,username,display_name,avatar_path),message_reactions(user_id,reaction),message_receipts(user_id,delivered_at,read_at)')
      .eq('conversation_id', conversationId);
    if (beforeCreatedAt != null && beforeId != null) {
      query = query.or('created_at.lt.$beforeCreatedAt,and(created_at.eq.$beforeCreatedAt,id.lt.$beforeId)');
    }
    final rows = await query
      .order('created_at', ascending: false)
      .order('id', ascending: false)
      .limit(limit);
    return rows.cast<Map<String,dynamic>>().reversed.toList();
  }

  Future<int> unreadCount(String conversationId) async {
    final value = await client.rpc(
      'connectly_unread_message_count',
      params: {'p_conversation_id': conversationId},
    );
    return (value as num?)?.toInt() ?? 0;
  }

  String newClientNonce() => const Uuid().v4();

  Future<void> send(String conversationId,String body,{String? replyTo,String? stickerId,String? nonce,String? mediaPath,String? fileName,String? mimeType,int? fileSize,String? mediaKind}) async {
    final clientNonce = nonce ?? newClientNonce();
    await client.from('messages').upsert({
      'conversation_id':conversationId,'sender_id':uid,'client_nonce':clientNonce,
      'body':body.trim(),'reply_to_id':replyTo,
      'message_type':stickerId!=null?'sticker':(mediaKind??'text'),
      'sticker_id':stickerId,'media_path':mediaPath,'file_name':fileName,
      'mime_type':mimeType,'file_size':fileSize,
    }, onConflict:'sender_id,client_nonce', ignoreDuplicates:true);
  }
  Future<void> edit(String id,String body) async {
    final row = await client.from('messages').select('conversation_id').eq('id', id).single();
    await client.from('messages').update({'body':body.trim(),'edited_at':DateTime.now().toUtc().toIso8601String(),'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',id).eq('sender_id',uid);
  }
  Future<void> delete(String id) async => client.from('messages').update({'deleted_at':DateTime.now().toUtc().toIso8601String()}).eq('id',id).eq('sender_id',uid);
  Future<void> react(String id,String emoji) async {
    final existing=await client.from('message_reactions').select('reaction').eq('message_id',id).eq('user_id',uid).maybeSingle();
    if(existing?['reaction']==emoji) { await client.from('message_reactions').delete().eq('message_id',id).eq('user_id',uid); }
    else { await client.from('message_reactions').upsert({'message_id':id,'user_id':uid,'reaction':emoji}); }
  }
  Future<void> forward(String id,String targetConversation) async {
    final sourceConversation = await client.from('messages').select('conversation_id').eq('id', id).single();
    final source=await client.from('messages').select('body,message_type,sticker_id,media_path,file_name,mime_type,file_size').eq('id',id).single();
    var mediaPath=source['media_path'] as String?;
    var fileName=source['file_name'] as String?;
    var mimeType=source['mime_type'] as String?;
    var fileSize=source['file_size'] as int?;
    if(mediaPath!=null){
      final bytes=await client.storage.from(MediaRepository.bucket).download(mediaPath);
      final copied=await MediaRepository(client).upload(scopeType:'conversation',scopeId:targetConversation,filename:fileName??'attachment',bytes:bytes,mimeType:mimeType,compress:false);
      mediaPath=copied['storage_path'] as String; fileName=copied['file_name'] as String; mimeType=copied['mime_type'] as String; fileSize=copied['file_size'] as int;
    }
    await client.from('messages').insert({'conversation_id':targetConversation,'sender_id':uid,'body':source['body'],'message_type':source['message_type'],'sticker_id':source['sticker_id'],'media_path':mediaPath,'file_name':fileName,'mime_type':mimeType,'file_size':fileSize,'forwarded_from_id':id});
  }
  Future<void> markDelivered(List<Map<String,dynamic>> items) async {
    final ids=items.where((m)=>m['sender_id']!=uid).map((m)=>m['id'] as String).toList();
    if(ids.isEmpty) return;
    await client.from('message_receipts').update({'delivered_at':DateTime.now().toUtc().toIso8601String()}).eq('user_id',uid).inFilter('message_id',ids).isFilter('delivered_at',null);
  }
  Future<void> markRead(String conversationId,List<Map<String,dynamic>> items) async {
    final readAt=DateTime.now().toUtc().toIso8601String();
    await client.from('conversation_members').update({'last_read_at':readAt}).eq('conversation_id',conversationId).eq('user_id',uid);
    final preference=await client.from('privacy_settings').select('read_receipts_enabled').eq('user_id',uid).maybeSingle();
    if(preference?['read_receipts_enabled'] == false) return;
    final ids=items.where((m)=>m['sender_id']!=uid).map((m)=>m['id'] as String).toList();
    if(ids.isNotEmpty) {
      final now=DateTime.now().toUtc().toIso8601String();
      await client.from('message_receipts').update({'delivered_at':now,'read_at':now}).eq('user_id',uid).inFilter('message_id',ids).isFilter('read_at',null);
    }
  }
  Future<List<Map<String,dynamic>>> search(String conversationId,String term) async {
    final rows=await client.from('messages').select('id,body,sender_id,created_at,deleted_at').eq('conversation_id',conversationId).ilike('body','%${term.replaceAll('%','')}%').order('created_at',ascending:false).limit(50);
    return rows.cast<Map<String,dynamic>>();
  }
  Future<Map<String,dynamic>> notificationPreferences() async {
    final row = await client.from('connectly_notification_preferences')
      .select('enabled,direct_messages,group_messages,community_messages,mentions_only')
      .eq('user_id',uid).maybeSingle();
    return row ?? <String,dynamic>{
      'enabled':true,'direct_messages':true,'group_messages':true,
      'community_messages':true,'mentions_only':false,
    };
  }

  Future<void> saveNotificationPreferences({
    required bool enabled,
    required bool directMessages,
    required bool groupMessages,
    required bool communityMessages,
    required bool mentionsOnly,
  }) async {
    await client.from('connectly_notification_preferences').upsert({
      'user_id':uid,'enabled':enabled,'direct_messages':directMessages,
      'group_messages':groupMessages,'community_messages':communityMessages,
      'mentions_only':mentionsOnly,'updated_at':DateTime.now().toUtc().toIso8601String(),
    },onConflict:'user_id');
  }

  Future<List<Map<String,dynamic>>> stickers() async => (await client.from('stickers').select().eq('active',true).order('sort_order')).cast<Map<String,dynamic>>();
  Future<void> setSetting(String conversationId,String key,bool enabled) async {
    await client.from('conversation_user_settings').upsert({'conversation_id':conversationId,'user_id':uid,key:enabled?DateTime.now().toUtc().toIso8601String():null},onConflict:'conversation_id,user_id');
  }
  static const FlutterSecureStorage _secureQueueStorage = FlutterSecureStorage();
  String get _offlineQueueKey => 'connectly.pending.messages.$uid';
  String get _legacyOfflineQueueKey => 'connectly.pending.messages.$uid';

  Future<List<Map<String, String>>> _readOfflineQueue() async {
    final raw = await _secureQueueStorage.read(key: _offlineQueueKey);
    if (raw != null && raw.isNotEmpty) {
      return (jsonDecode(raw) as List<dynamic>)
          .map((item) => Map<String, String>.from(item as Map))
          .toList();
    }
    // One-time migration from the old plaintext SharedPreferences queue.
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getStringList(_legacyOfflineQueueKey) ?? <String>[];
    final migrated = <Map<String, String>>[];
    for (final item in legacy) {
      final parts = item.split('\u001f');
      if (parts.length >= 2 && parts.first.isNotEmpty) {
        migrated.add(<String, String>{
          'conversation_id': parts.first,
          'body': parts.sublist(1).join('\u001f'),
        });
      }
    }
    if (migrated.isNotEmpty) {
      await _secureQueueStorage.write(key: _offlineQueueKey, value: jsonEncode(migrated));
    }
    if (legacy.isNotEmpty) await prefs.remove(_legacyOfflineQueueKey);
    return migrated;
  }

  Future<void> queueOffline(String conversationId,String body,{String? nonce,String? replyTo}) async {
    final list = await _readOfflineQueue();
    final stableNonce = nonce ?? newClientNonce();
    if (list.any((item) => item['nonce'] == stableNonce)) return;
    list.add(<String, String>{
      'conversation_id': conversationId,
      'body': body,
      'nonce': stableNonce,
      if (replyTo != null) 'reply_to_id': replyTo,
    });
    await _secureQueueStorage.write(key: _offlineQueueKey, value: jsonEncode(list));
  }

  Future<void> flushOffline() async {
    final list = await _readOfflineQueue();
    if (list.isEmpty) return;
    for (final item in list) { item.putIfAbsent('nonce', newClientNonce); }
    await _secureQueueStorage.write(key: _offlineQueueKey, value: jsonEncode(list));
    final remaining = <Map<String, String>>[];
    for (final item in list) {
      try {
        await send(item['conversation_id']!, item['body']!, nonce:item['nonce'], replyTo:item['reply_to_id']);
      } catch (_) {
        remaining.add(item);
      }
    }
    if (remaining.isEmpty) {
      await _secureQueueStorage.delete(key: _offlineQueueKey);
    } else {
      await _secureQueueStorage.write(key: _offlineQueueKey, value: jsonEncode(remaining));
    }
  }
}
