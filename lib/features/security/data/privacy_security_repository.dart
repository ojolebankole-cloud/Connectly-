import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../journal/data/journal_repository.dart';

class PrivacySecurityRepository {
  PrivacySecurityRepository(this.client);
  final SupabaseClient client;
  String get uid {
    final value = client.auth.currentUser?.id;
    if (value == null) throw AuthException('Sign in to manage privacy and security.');
    return value;
  }

  Future<Map<String, dynamic>> loadPrivacySettings() async {
    final existing = await client.from('privacy_settings').select().eq('user_id', uid).maybeSingle();
    if (existing != null) return Map<String, dynamic>.from(existing);
    try {
      await client.from('privacy_settings').insert({'user_id': uid});
    } on PostgrestException catch (error) {
      if (error.code != '23505') rethrow;
    }
    final created = await client.from('privacy_settings').select().eq('user_id', uid).single();
    return Map<String, dynamic>.from(created);
  }

  Future<void> savePrivacySettings(Map<String, dynamic> values) async {
    const allowed = <String>{'show_activity_status','read_receipts_enabled','allow_messages_from','allow_mentions_from','allow_tagging_from'};
    final clean = <String, dynamic>{for (final entry in values.entries) if (allowed.contains(entry.key)) entry.key: entry.value};
    clean['user_id'] = uid;
    clean['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await client.from('privacy_settings').upsert(clean, onConflict: 'user_id');
  }

  Future<void> setPrivateProfile(bool value) async {
    await client.from('profiles').update({'is_private': value}).eq('id', uid);
  }

  Future<void> reportUser(String targetId, String reason, String details) async {
    if (targetId == uid) throw ArgumentError('You cannot report your own account.');
    await client.from('user_reports').insert({
      'reporter_id': uid,
      'reported_user_id': targetId,
      'reason': reason,
      'details': details.trim(),
    });
  }

  Future<void> reportContent({
    required String contentType,
    required String contentId,
    String? reportedUserId,
    required String reason,
    String details = '',
    String evidenceText = '',
  }) async {
    await client.from('content_reports').insert({
      'reporter_id': uid,
      'content_type': contentType,
      'content_id': contentId,
      'reported_user_id': reportedUserId,
      'reason': reason,
      'details': details.trim(),
      'evidence_text': evidenceText.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> myReports() async {
    final results = await Future.wait<dynamic>([
      client.from('user_reports').select('id,reported_user_id,reason,details,status,created_at').eq('reporter_id', uid).order('created_at', ascending: false).limit(100),
      client.from('content_reports').select('id,content_type,content_id,reason,details,status,created_at').eq('reporter_id', uid).order('created_at', ascending: false).limit(100),
    ]);
    final rows = <Map<String, dynamic>>[];
    for (final row in (results[0] as List)) { rows.add({...Map<String,dynamic>.from(row), 'report_type': 'user'}); }
    for (final row in (results[1] as List)) { rows.add({...Map<String,dynamic>.from(row), 'report_type': 'content'}); }
    rows.sort((a,b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    return rows;
  }

  Future<List<Map<String, dynamic>>> moderationQueue() async {
    final isModerator = await client.rpc('connectly_is_platform_moderator');
    if (isModerator != true) throw StateError('Platform moderator access is required.');
    final results = await Future.wait<dynamic>([
      client.from('user_reports').select('id,reported_user_id,reason,details,status,created_at').inFilter('status', ['open','in_review','reviewed']).order('created_at').limit(100),
      client.from('content_reports').select('id,content_type,content_id,reported_user_id,reason,details,evidence_text,status,created_at').inFilter('status', ['open','in_review','reviewed']).order('created_at').limit(100),
      client.from('moment_reports').select('id,moment_id,reason,details,status,created_at').inFilter('status', ['open','in_review','reviewed']).order('created_at').limit(100),
      client.from('community_reports').select('id,community_id,message_id,reported_user_id,reason,details,status,created_at').inFilter('status', ['open','in_review','reviewed']).order('created_at').limit(100),
    ]);
    final rows = <Map<String, dynamic>>[];
    for (final row in (results[0] as List)) { rows.add({...Map<String,dynamic>.from(row), 'report_type':'user'}); }
    for (final row in (results[1] as List)) { rows.add({...Map<String,dynamic>.from(row), 'report_type':'content'}); }
    for (final row in (results[2] as List)) { rows.add({...Map<String,dynamic>.from(row), 'report_type':'moment','content_type':'moment','content_id':row['moment_id']}); }
    for (final row in (results[3] as List)) { rows.add({...Map<String,dynamic>.from(row), 'report_type':'community','content_type':'community_message','content_id':row['message_id']}); }
    rows.sort((a,b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()));
    return rows;
  }

  Future<void> moderate({required String reportType, required String reportId, required String action, String reason = '', int suspendHours = 24}) async {
    final response = await client.functions.invoke('connectly-moderation-action', body: {
      'reportType': reportType, 'reportId': reportId, 'action': action,
      'reason': reason, 'suspendHours': suspendHours,
    });
    if (response.status < 200 || response.status >= 300) {
      final data = response.data;
      throw StateError(data is Map ? (data['error']?.toString() ?? 'Moderation action failed.') : 'Moderation action failed.');
    }
  }

  Future<List<Map<String, dynamic>>> myModerationActions() async {
    final rows = await client.rpc('connectly_my_moderation_actions');
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<void> submitAppeal(String actionId, String reason) async {
    await client.rpc('connectly_submit_moderation_appeal', params: {
      'p_moderation_action_id': actionId, 'p_reason': reason.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> appealsQueue() async {
    final allowed = await client.rpc('connectly_is_appeals_reviewer');
    if (allowed != true) throw StateError('Appeals reviewer access is required.');
    final rows = await client.from('moderation_appeals').select(
      'id,moderation_action_id,appellant_id,reason,status,reviewer_id,claimed_at,created_at,moderation_actions!moderation_appeals_moderation_action_id_fkey(action,reason,report_type,created_at)'
    ).inFilter('status', ['pending','in_review']).order('created_at').limit(100);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> claimAppeal(String appealId) async {
    await client.rpc('connectly_claim_moderation_appeal', params: {'p_appeal_id': appealId});
  }

  Future<void> reviewAppeal({required String appealId, required String decision, required String reason}) async {
    final response = await client.functions.invoke('connectly-review-appeal', body: {
      'appealId': appealId, 'decision': decision, 'reason': reason,
    });
    if (response.status < 200 || response.status >= 300) {
      final data = response.data;
      throw StateError(data is Map ? (data['error']?.toString() ?? 'Appeal review failed.') : 'Appeal review failed.');
    }
  }

  Future<void> provisionModerator({required String username, required String role}) async {
    await client.rpc('connectly_provision_moderator_by_username', params: {
      'p_username': username.trim(), 'p_role': role,
    });
  }

  Future<void> claimPlatformOwner(String token) async {
    await client.rpc('connectly_claim_platform_owner', params: {'p_bootstrap_token': token.trim()});
  }

  Future<List<Map<String,dynamic>>> platformModerators() async {
    final rows = await client.rpc('connectly_list_platform_moderators');
    return (rows as List).cast<Map<String,dynamic>>();
  }

  Future<void> revokeModerator(String username) async {
    await client.rpc('connectly_revoke_moderator_by_username', params: {'p_username': username.trim()});
  }

  Future<Map<String, dynamic>> accountRestriction() async {
    final row = await client.rpc('connectly_get_account_restriction');
    return Map<String, dynamic>.from(row as Map);
  }


  Future<void> exportMyData() async {
    final dynamic payload = await client.rpc('connectly_export_my_data');
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/connectly-data-export-${DateTime.now().toUtc().millisecondsSinceEpoch}.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload), flush: true);
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: 'Connectly account data export'));
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> requestExport() async {
    await client.from('account_data_requests').insert({'user_id': uid, 'request_type': 'export'});
  }

  Future<void> requestDeletion() async {
    await client.from('account_data_requests').insert({'user_id': uid, 'request_type': 'deletion'});
  }

  Future<List<Map<String, dynamic>>> myDataRequests() async {
    final rows = await client.from('account_data_requests').select('id,request_type,status,requested_at,completed_at,notes').eq('user_id', uid).order('requested_at', ascending: false).limit(30);
    return rows.cast<Map<String,dynamic>>();
  }

  Future<void> deleteAccount({required String confirmation}) async {
    final accountId = uid;
    final response = await client.functions.invoke('connectly-account-delete', body: {'confirmation': confirmation});
    if (response.status < 200 || response.status >= 300) {
      throw StateError('Account deletion was not completed. ${response.data ?? ''}');
    }
    // Never erase the only local copy before the server confirms deletion.
    // Once confirmed, remove the SQLCipher database, encrypted attachments,
    // decrypted temp cache and the per-account device-held keys.
    try {
      await JournalRepository(client: client).purgeLocalAccountData(accountId);
    } finally {
      try { await client.auth.signOut(); } catch (_) { /* The Auth user may already have been removed server-side. */ }
    }
  }
}
