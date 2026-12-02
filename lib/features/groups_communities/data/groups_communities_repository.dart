import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/groups_communities_rules.dart';

class GroupsCommunitiesRepository {
  GroupsCommunitiesRepository(this.client);
  final SupabaseClient client;
  String get uid => client.auth.currentUser!.id;

  Future<List<Map<String, dynamic>>> groups({bool invitations = false}) async {
    final rows = await client.from('chat_group_members')
        .select('group_id,role,status,chat_groups(id,name,description,avatar_path,owner_id,last_message_at,created_at,members_can_send,members_can_add,media_enabled)')
        .eq('user_id', uid)
        .eq('status', invitations ? 'invited' : 'active')
        .order('joined_at', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<String> createGroup(String name, String description, List<String> inviteUsernames) async {
    if (!GroupsCommunitiesRules.validGroupName(name)) throw ArgumentError('Group names must contain 2–80 characters.');
    final created = await client.from('chat_groups').insert({
      'owner_id': uid, 'name': name.trim(), 'description': description.trim(),
    }).select('id').single();
    final id = created['id'] as String;
    if (inviteUsernames.isNotEmpty) {
      final profiles = await client.from('profiles').select('id,username')
          .inFilter('username', inviteUsernames.map((e) => e.trim().replaceFirst('@', '').toLowerCase()).where((e) => e.isNotEmpty).toSet().toList());
      for (final p in profiles) {
        if (p['id'] != uid) {
          await client.from('chat_group_members').insert({
            'group_id': id, 'user_id': p['id'], 'role': 'member', 'status': 'invited', 'invited_by': uid,
          });
        }
      }
    }
    return id;
  }

  Future<Map<String, dynamic>> group(String id) async =>
      (await client.from('chat_groups').select().eq('id', id).single()).cast<String, dynamic>();

  Future<List<Map<String, dynamic>>> groupMembers(String id) async {
    final rows = await client.from('chat_group_members')
        .select('group_id,user_id,role,status,joined_at,profiles!chat_group_members_user_id_fkey(id,username,display_name,avatar_path)')
        .eq('group_id', id).order('joined_at');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> inviteGroupMember(String groupId, String username) async {
    final p = await client.from('profiles').select('id').eq('username', username.trim().replaceFirst('@', '').toLowerCase()).maybeSingle();
    if (p == null || p['id'] == uid) throw Exception('No matching Connectly member was found.');
    await client.from('chat_group_members').insert({
      'group_id': groupId, 'user_id': p['id'], 'role': 'member', 'status': 'invited', 'invited_by': uid,
    });
  }

  Future<void> acceptGroupInvite(String groupId) async {
    await client.from('chat_group_members').update({'status': 'active'})
        .eq('group_id', groupId).eq('user_id', uid).eq('status', 'invited');
  }

  Future<void> deleteGroup(String groupId) async { await client.from('chat_groups').delete().eq('id', groupId); }

  Future<void> leaveGroup(String groupId) async {
    await client.from('chat_group_members').delete().eq('group_id', groupId).eq('user_id', uid);
  }

  Future<void> removeGroupMember(String groupId, String userId) async {
    await client.from('chat_group_members').delete().eq('group_id', groupId).eq('user_id', userId);
  }

  Future<void> setGroupRole(String groupId, String userId, String role) async {
    await client.from('chat_group_members').update({'role': role}).eq('group_id', groupId).eq('user_id', userId);
  }

  Future<void> updateGroup(String groupId, {bool? membersCanSend, bool? membersCanAdd, bool? mediaEnabled, String? name, String? description}) async {
    final patch = <String, dynamic>{};
    if (membersCanSend != null) patch['members_can_send'] = membersCanSend;
    if (membersCanAdd != null) patch['members_can_add'] = membersCanAdd;
    if (mediaEnabled != null) patch['media_enabled'] = mediaEnabled;
    if (name != null) patch['name'] = name.trim();
    if (description != null) patch['description'] = description.trim();
    patch['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await client.from('chat_groups').update(patch).eq('id', groupId);
  }

  static const int messagePageSize = 60;

  Future<List<Map<String, dynamic>>> groupMessages(
    String groupId, {
    int limit = messagePageSize,
    String? beforeCreatedAt,
    String? beforeId,
  }) async {
    var query = client.from('chat_group_messages')
        .select('id,group_id,sender_id,body,message_type,media_path,file_name,mime_type,file_size,reply_to_id,edited_at,deleted_at,created_at,profiles!chat_group_messages_sender_id_fkey(id,username,display_name),chat_group_message_reactions(user_id,reaction)')
        .eq('group_id', groupId);
    if (beforeCreatedAt != null && beforeId != null) {
      query = query.or('created_at.lt.$beforeCreatedAt,and(created_at.eq.$beforeCreatedAt,id.lt.$beforeId)');
    }
    final rows = await query.order('created_at', ascending: false)
        .order('id', ascending: false).limit(limit);
    return rows.cast<Map<String, dynamic>>().reversed.toList();
  }

  Future<void> sendGroupMessage(String groupId, String body, {String? replyTo, String? mediaPath, String? fileName, String? mimeType, int? fileSize, String messageType = 'text'}) async {
    await client.from('chat_group_messages').insert({
      'group_id': groupId, 'sender_id': uid, 'body': body.trim(), 'reply_to_id': replyTo,
      'media_path': mediaPath, 'message_type': messageType, 'file_name':fileName, 'mime_type':mimeType, 'file_size':fileSize,
    });
  }

  Future<String> uploadGroupMedia(String groupId, String filename, Uint8List bytes, String mimeType) async {
    final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : 'bin';
    final path = '$groupId/$uid/${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(99999)}.$ext';
    await client.storage.from('group-media').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mimeType, upsert: false));
    return path;
  }

  Future<String> groupMediaUrl(String path) async {
    final groupId = path.split('/').first;
    if (groupId.isEmpty) throw ArgumentError('Invalid group media path.');
    final membership = await client.from('chat_group_members')
        .select('user_id')
        .eq('group_id', groupId)
        .eq('user_id', uid)
        .eq('status', 'active')
        .maybeSingle();
    if (membership == null) throw StateError('Only active group members can access group media.');
    return client.storage.from('group-media').createSignedUrl(path, 3600);
  }

  Future<void> reactToGroupMessage(String messageId, String reaction) async {
    final existing = await client.from('chat_group_message_reactions').select('reaction').eq('message_id', messageId).eq('user_id', uid).maybeSingle();
    if (existing?['reaction'] == reaction) {
      await client.from('chat_group_message_reactions').delete().eq('message_id', messageId).eq('user_id', uid);
    } else {
      await client.from('chat_group_message_reactions').upsert({'message_id': messageId, 'user_id': uid, 'reaction': reaction});
    }
  }

  Future<List<Map<String, dynamic>>> communities({required bool mine, String query = ''}) async {
    if (mine) {
      final rows = await client.from('community_members')
          .select('community_id,role,status,communities(id,name,slug,description,avatar_path,banner_path,privacy,owner_id,created_at)')
          .eq('user_id', uid).eq('status', 'active').order('joined_at', ascending: false);
      return rows.cast<Map<String, dynamic>>();
    }
    var request = client.from('communities').select('id,name,slug,description,avatar_path,banner_path,privacy,owner_id,created_at,join_approval');
    if (query.trim().isNotEmpty) request = request.ilike('name', '%${query.trim().replaceAll('%', '')}%');
    final rows = await request.eq('privacy', 'public').eq('discoverable', true).order('created_at', ascending: false).limit(60);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<String> createCommunity({
    required String name, required String description, required String privacy,
    required bool discoverable, required bool joinApproval,
  }) async {
    if (!GroupsCommunitiesRules.validCommunityName(name)) throw ArgumentError('Community names must contain 2–80 characters.');
    final slug = GroupsCommunitiesRules.communitySlug(name, Random().nextInt(9000) + 1000);
    final row = await client.from('communities').insert({
      'owner_id': uid, 'name': name.trim(), 'slug': slug, 'description': description.trim(),
      'privacy': privacy, 'discoverable': privacy == 'public' && discoverable,
      'join_approval': joinApproval,
    }).select('id').single();
    return row['id'] as String;
  }

  Future<Map<String, dynamic>> community(String id) async =>
      (await client.from('communities').select().eq('id', id).single()).cast<String, dynamic>();

  Future<Map<String, dynamic>?> myCommunityMembership(String id) async =>
      (await client.from('community_members').select('role,status').eq('community_id', id).eq('user_id', uid).maybeSingle())?.cast<String, dynamic>();

  Future<void> joinCommunity(Map<String, dynamic> community) async {
    final needsApproval = community['join_approval'] == true;
    await client.from('community_members').insert({
      'community_id': community['id'], 'user_id': uid, 'role': 'member',
      'status': needsApproval ? 'pending' : 'active',
    });
  }


  Future<List<Map<String, dynamic>>> communityInvitations() async {
    final rows = await client.from('community_members')
        .select('community_id,role,status,communities(id,name,slug,description,privacy,owner_id)')
        .eq('user_id', uid).eq('status', 'invited').order('joined_at', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> acceptCommunityInvite(String communityId) async {
    await client.from('community_members').update({'status': 'active'})
        .eq('community_id', communityId).eq('user_id', uid).eq('status', 'invited');
  }

  Future<void> deleteCommunity(String id) async { await client.from('communities').delete().eq('id', id); }

  Future<void> leaveCommunity(String id) async {
    await client.from('community_members').delete().eq('community_id', id).eq('user_id', uid);
  }

  Future<List<Map<String, dynamic>>> communityMembers(String id) async {
    final rows = await client.from('community_members')
        .select('community_id,user_id,role,status,joined_at,profiles!community_members_user_id_fkey(id,username,display_name,avatar_path)')
        .eq('community_id', id).order('joined_at');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> inviteCommunityMember(String communityId, String username) async {
    final p = await client.from('profiles').select('id').eq('username', username.trim().replaceFirst('@', '').toLowerCase()).maybeSingle();
    if (p == null || p['id'] == uid) throw Exception('No matching Connectly member was found.');
    await client.from('community_members').insert({
      'community_id': communityId, 'user_id': p['id'], 'role': 'member', 'status': 'invited', 'invited_by': uid,
    });
  }

  Future<void> updateCommunityMember(String communityId, String userId, {String? role, String? status}) async {
    final patch = <String, dynamic>{};
    if (role != null) patch['role'] = role;
    if (status != null) patch['status'] = status;
    await client.from('community_members').update(patch).eq('community_id', communityId).eq('user_id', userId);
  }

  Future<void> createModerationAction(String communityId, {String? targetUserId, String? messageId, required String action, String reason = ''}) async {
    await client.from('community_moderation_actions').insert({
      'community_id': communityId, 'moderator_id': uid, 'target_user_id': targetUserId,
      'message_id': messageId, 'action': action, 'reason': reason,
    });
  }

  Future<List<Map<String, dynamic>>> channels(String communityId) async {
    final rows = await client.from('community_channels').select().eq('community_id', communityId).order('position');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> createChannel(String communityId, String name, String description, String type) async {
    final normalizedName = GroupsCommunitiesRules.channelName(name);
    if (normalizedName.length < 2 || normalizedName.length > 40) throw ArgumentError('Channel names must contain 2–40 letters, numbers, dashes or underscores.');
    await client.from('community_channels').insert({
      'community_id': communityId, 'name': normalizedName,
      'description': description.trim(), 'channel_type': type, 'created_by': uid,
    });
  }

  Future<List<Map<String, dynamic>>> communityMessages(
    String communityId,
    String channelId, {
    int limit = messagePageSize,
    String? beforeCreatedAt,
    String? beforeId,
  }) async {
    var query = client.from('community_messages')
        .select('id,channel_id,community_id,sender_id,body,message_type,media_path,file_name,mime_type,file_size,reply_to_id,is_pinned,edited_at,deleted_at,created_at,profiles!community_messages_sender_id_fkey(id,username,display_name)')
        .eq('community_id', communityId).eq('channel_id', channelId);
    if (beforeCreatedAt != null && beforeId != null) {
      query = query.or('created_at.lt.$beforeCreatedAt,and(created_at.eq.$beforeCreatedAt,id.lt.$beforeId)');
    }
    final rows = await query.order('created_at', ascending: false)
        .order('id', ascending: false).limit(limit);
    return rows.cast<Map<String, dynamic>>().reversed.toList();
  }

  Future<void> sendCommunityMessage(
    String communityId,
    String channelId,
    String body, {
    String messageType = 'text',
    String? mediaPath,
    String? fileName,
    String? mimeType,
    int? fileSize,
    String? replyTo,
  }) async {
    await client.from('community_messages').insert({
      'community_id': communityId, 'channel_id': channelId, 'sender_id': uid,
      'body': body.trim(), 'message_type': messageType, 'media_path': mediaPath,
      'file_name': fileName, 'mime_type': mimeType, 'file_size': fileSize,
      'reply_to_id': replyTo,
    });
  }

  Future<void> reportCommunityMessage(String communityId, String messageId, String reason, String details) async {
    await client.from('community_reports').insert({
      'community_id': communityId, 'reporter_id': uid, 'message_id': messageId,
      'reason': reason, 'details': details,
    });
  }

  Future<List<Map<String, dynamic>>> reports(String communityId) async {
    final rows = await client.from('community_reports')
        .select('id,community_id,reporter_id,message_id,reported_user_id,reason,details,status,created_at')
        .eq('community_id', communityId).eq('status', 'open').order('created_at', ascending: true);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> resolveReport(String reportId, String status) async {
    await client.from('community_reports').update({'status': status}).eq('id', reportId);
  }

  Future<void> moderateMessage(String communityId, String messageId, String reason) async {
    await client.from('community_messages').update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq('id', messageId);
    await createModerationAction(communityId, messageId: messageId, action: 'remove_message', reason: reason);
  }

  Future<void> updateCommunitySettings(String id, {bool? discoverable, bool? joinApproval, bool? membersCanPost, bool? membersCanCreateChannels, bool? mediaEnabled, String? privacy}) async {
    final patch = <String, dynamic>{};
    if (discoverable != null) patch['discoverable'] = discoverable;
    if (joinApproval != null) patch['join_approval'] = joinApproval;
    if (membersCanPost != null) patch['members_can_post'] = membersCanPost;
    if (membersCanCreateChannels != null) patch['members_can_create_channels'] = membersCanCreateChannels;
    if (mediaEnabled != null) patch['media_enabled'] = mediaEnabled;
    if (privacy != null) patch['privacy'] = privacy;
    patch['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await client.from('communities').update(patch).eq('id', id);
  }
}
