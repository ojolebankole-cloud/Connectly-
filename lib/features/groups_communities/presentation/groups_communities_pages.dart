import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';

import '../../../design_system/layout/connectly_scaffold.dart';
import '../data/groups_communities_repository.dart';
import '../domain/groups_communities_providers.dart';
import '../../media/domain/media_providers.dart';
import '../../media/domain/media_rules.dart';
import '../../media/presentation/media_attachment_preview.dart';
import '../../calls/presentation/call_pages.dart';
import '../../security/presentation/privacy_security_pages.dart';
import '../domain/groups_communities_rules.dart';

class GroupHubPage extends ConsumerStatefulWidget {
  const GroupHubPage({super.key});
  @override
  ConsumerState<GroupHubPage> createState() => _GroupHubPageState();
}

class _GroupHubPageState extends ConsumerState<GroupHubPage> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> groups = [];
  List<Map<String, dynamic>> invitations = [];
  GroupsCommunitiesRepository get repo => ref.read(groupsCommunitiesRepositoryProvider);

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final result = await Future.wait([repo.groups(), repo.groups(invitations: true)]);
      groups = result[0]; invitations = result[1]; error = null;
    } catch (e) { error = e.toString(); }
    if (mounted) setState(() => loading = false);
  }

  Future<void> create() async {
    final name = TextEditingController();
    final description = TextEditingController();
    final invites = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Create a group'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, maxLength: 80, decoration: const InputDecoration(labelText: 'Group name')),
        TextField(controller: description, maxLines: 2, maxLength: 500, decoration: const InputDecoration(labelText: 'Description (optional)')),
        TextField(controller: invites, decoration: const InputDecoration(labelText: 'Invite usernames', hintText: 'e.g. ada, sam, @musa'), helperText: 'Separate usernames with commas. Invitations are private until accepted.'),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create group'))],
    ));
    if (ok != true || name.text.trim().length < 2) return;
    try {
      final id = await repo.createGroup(name.text, description.text, invites.text.split(',').where((e) => e.trim().isNotEmpty).toList());
      if (!mounted) return;
      await load();
      context.push('/group/$id');
    } catch (e) { _toast(context, 'Could not create group: $e'); }
  }

  @override
  Widget build(BuildContext context) => ConnectlyScaffold(
    title: 'Group chats', selectedIndex: 3,
    onDestinationSelected: (i) { if (i == 0) context.go('/home'); if (i == 1) context.go('/moments'); if (i == 2) context.go('/messages'); if (i == 3) context.go('/communities'); if (i == 4) context.go('/profile'); },
    actions: [IconButton(tooltip: 'Refresh', onPressed: load, icon: const Icon(Icons.refresh))],
    floatingActionButton: FloatingActionButton.extended(onPressed: create, icon: const Icon(Icons.group_add), label: const Text('New group')),
    body: loading ? const Center(child: CircularProgressIndicator()) : error != null
      ? _ErrorState(message: error!, onRetry: load)
      : RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
          if (invitations.isNotEmpty) ...[
            _SectionHeading(title: 'Invitations', subtitle: '${invitations.length} waiting for you'),
            ...invitations.map((row) {
              final g = (row['chat_groups'] as Map<String, dynamic>?) ?? <String, dynamic>{};
              return Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.mail_outline)), title: Text(g['name'] ?? 'Group invitation'), subtitle: Text(g['description'] ?? 'You have been invited to join this group.'), trailing: FilledButton(onPressed: () async { try { await repo.acceptGroupInvite(g['id']); await load(); } catch (e) { _toast(context, '$e'); } }, child: const Text('Join'))));
            }),
          ],
          _SectionHeading(title: 'Your groups', subtitle: '${groups.length} group conversations'),
          if (groups.isEmpty) const _EmptyState(icon: Icons.groups_2_outlined, title: 'No group chats yet', detail: 'Create a group and bring your people together.'),
          ...groups.map((row) {
            final g = (row['chat_groups'] as Map<String, dynamic>?) ?? <String, dynamic>{};
            return Card(child: ListTile(
              leading: CircleAvatar(child: Text((g['name'] ?? 'G').toString().substring(0, 1).toUpperCase())),
              title: Text(g['name'] ?? 'Group'),
              subtitle: Text(g['description']?.toString().isNotEmpty == true ? g['description'] : 'Group conversation'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/group/${g['id']}'),
            ));
          }),
        ])),
  );
}

class GroupChatPage extends ConsumerStatefulWidget {
  const GroupChatPage({super.key, required this.groupId});
  final String groupId;
  @override
  ConsumerState<GroupChatPage> createState() => _GroupChatPageState();
}

class _GroupChatPageState extends ConsumerState<GroupChatPage> with WidgetsBindingObserver {
  final input = TextEditingController();
  final scroll = ScrollController();
  Map<String, dynamic>? group;
  List<Map<String, dynamic>> messages = [];
  List<Map<String, dynamic>> members = [];
  bool loading = true, sending = false, uploading = false, recording = false, _loadingOlder = false, _hasMore = true; String? replyId, replyText; AudioRecorder? voiceRecorder; double uploadProgress = 0;
  RealtimeChannel? channel;
  GroupsCommunitiesRepository get repo => ref.read(groupsCommunitiesRepositoryProvider);

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); scroll.addListener(_onScroll); load(); connect(); }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    input.dispose(); scroll.dispose(); voiceRecorder?.dispose();
    if (channel != null) Supabase.instance.client.removeChannel(channel!);
    super.dispose();
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) unawaited(refreshLatest()); }

  Future<void> load() async {
    try {
      group = await repo.group(widget.groupId);
      messages = await repo.groupMessages(widget.groupId);
      _hasMore = messages.length == GroupsCommunitiesRepository.messagePageSize;
      members = await repo.groupMembers(widget.groupId);
    } catch (e) { if (mounted && group == null) _toast(context, '$e'); }
    if (mounted) {
      setState(() => loading = false);
      WidgetsBinding.instance.addPostFrameCallback((_) { if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent); });
    }
  }

  void _onScroll() {
    if (scroll.hasClients && scroll.position.pixels <= 120 && !_loadingOlder && _hasMore) {
      unawaited(loadOlder());
    }
  }

  Future<void> loadOlder() async {
    if (_loadingOlder || !_hasMore || messages.isEmpty) return;
    final oldExtent = scroll.hasClients ? scroll.position.maxScrollExtent : 0.0;
    final oldOffset = scroll.hasClients ? scroll.offset : 0.0;
    _loadingOlder = true;
    if (mounted) setState(() {});
    final before = messages.first;
    try {
      final older = await repo.groupMessages(widget.groupId,
        beforeCreatedAt: before['created_at'] as String, beforeId: before['id'] as String);
      if (older.isEmpty) { _hasMore = false; }
      else {
        final ids = messages.map((m) => m['id']).toSet();
        final unique = older.where((m) => !ids.contains(m['id'])).toList();
        messages = [...unique, ...messages];
        _hasMore = older.length == GroupsCommunitiesRepository.messagePageSize;
        if (mounted) setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (scroll.hasClients) {
            final delta = scroll.position.maxScrollExtent - oldExtent;
            scroll.jumpTo((oldOffset + delta).clamp(0.0, scroll.position.maxScrollExtent));
          }
        });
      }
    } catch (_) {}
    _loadingOlder = false;
    if (mounted) setState(() {});
  }

  Future<void> refreshLatest() async {
    final stickToBottom = scroll.hasClients && scroll.position.maxScrollExtent - scroll.offset < 120;
    try {
      final fresh = await repo.groupMessages(widget.groupId);
      final byId = <String, Map<String,dynamic>>{
        for (final m in messages) m['id'] as String: m,
        for (final m in fresh) m['id'] as String: m,
      };
      final merged = byId.values.toList()
        ..sort((a,b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
      if (mounted) {
        setState(() => messages = merged);
        if (stickToBottom) WidgetsBinding.instance.addPostFrameCallback((_) { if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent); });
      }
    } catch (_) {}
  }

  void connect() {
    channel = Supabase.instance.client.channel('group:${widget.groupId}', opts: const RealtimeChannelConfig(private: true));
    channel!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'chat_group_messages',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'group_id', value: widget.groupId),
      callback: (_) => refreshLatest());
    channel!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'chat_group_members',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'group_id', value: widget.groupId),
      callback: (_) => load());
    channel!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'chat_group_message_reactions',
      callback: (_) => refreshLatest());
    channel!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'chat_groups',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: widget.groupId),
      callback: (_) => load());
    channel!.subscribe();
  }

  bool get isAdmin => members.any((m) => m['user_id'] == Supabase.instance.client.auth.currentUser?.id && (m['role'] == 'owner' || m['role'] == 'admin') && m['status'] == 'active');

  Future<void> send() async {
    final body = input.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    try { await repo.sendGroupMessage(widget.groupId, body, replyTo: replyId); input.clear(); replyId = null; replyText = null; await refreshLatest(); }
    catch (e) { _toast(context, 'Message was not sent: $e'); }
    if (mounted) setState(() => sending = false);
  }

  Future<void> attach() async {
    if (group?['media_enabled'] != true) { _toast(context, 'Group media is disabled by an administrator.'); return; }
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, withData: true, allowedExtensions: [...MediaRules.imageExtensions,...MediaRules.videoExtensions,...MediaRules.audioExtensions,...MediaRules.documentExtensions]);
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.single;
    if (f.bytes == null) { _toast(context, 'This file could not be read on this device.'); return; }
    setState(() { uploading = true; uploadProgress = 0; });
    try {
      final asset = await ref.read(mediaRepositoryProvider).upload(scopeType: 'group', scopeId: widget.groupId, filename: f.name, bytes: f.bytes!, onProgress: (p) { if (mounted) setState(() => uploadProgress = p.fraction); });
      try { await repo.sendGroupMessage(widget.groupId, '', mediaPath: asset['storage_path'] as String, messageType: asset['media_kind'] as String, fileName: asset['file_name'] as String, mimeType: asset['mime_type'] as String, fileSize: asset['file_size'] as int, replyTo: replyId); } catch (_) { await ref.read(mediaRepositoryProvider).deleteAsset(asset); rethrow; }
      replyId = null; replyText = null; await refreshLatest();
    } catch (e) { _toast(context, 'Upload failed: $e'); }
    finally { if (mounted) setState(() => uploading = false); }
  }

  Future<void> toggleGroupVoiceNote() async {
    if (group?['media_enabled'] != true) { _toast(context, 'Group media is disabled by an administrator.'); return; }
    if (!recording) {
      final recorder=AudioRecorder();
      if (!await recorder.hasPermission()) { await recorder.dispose(); _toast(context,'Microphone permission is required.'); return; }
      final dir=await getTemporaryDirectory();
      final path='${dir.path}/connectly_group_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      try {
        await recorder.start(const RecordConfig(encoder:AudioEncoder.aacLc,bitRate:96000,sampleRate:44100,numChannels:1,autoGain:true,echoCancel:true,noiseSuppress:true),path:path);
        voiceRecorder=recorder;if(mounted)setState(()=>recording=true);
      } catch(e) { await recorder.dispose();_toast(context,'Could not record voice note: $e'); }
    } else {
      final recorder=voiceRecorder;voiceRecorder=null;if(recorder==null)return;
      try {
        final path=await recorder.stop();await recorder.dispose();if(mounted)setState(()=>recording=false);if(path==null)return;
        final file=File(path);final bytes=await file.readAsBytes();if(bytes.isEmpty)return;
        if(mounted)setState(()=>uploading=true);
        final asset=await ref.read(mediaRepositoryProvider).upload(scopeType:'group',scopeId:widget.groupId,filename:'voice-note.m4a',bytes:bytes,mimeType:'audio/mp4',compress:false,onProgress:(p){if(mounted)setState(()=>uploadProgress=p.fraction);});
        try {
          await repo.sendGroupMessage(widget.groupId,'',messageType:'voice_note',mediaPath:asset['storage_path'] as String,fileName:asset['file_name'] as String,mimeType:asset['mime_type'] as String,fileSize:asset['file_size'] as int,replyTo:replyId);
        } catch(_) { await ref.read(mediaRepositoryProvider).deleteAsset(asset);rethrow; }
        replyId=null;replyText=null;await file.delete();await refreshLatest();
      } catch(e) { _toast(context,'Voice note failed: $e'); }
      finally { if(mounted)setState(()=>uploading=false); }
    }
  }

  Future<void> openMembers() async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (ctx) => SafeArea(
      child: Padding(padding: const EdgeInsets.all(16), child: SizedBox(height: MediaQuery.sizeOf(ctx).height * .68, child: Column(children: [
        Row(children: [Expanded(child: Text('Members · ${members.where((m) => m['status'] == 'active').length}', style: Theme.of(ctx).textTheme.titleLarge)), if (isAdmin || group?['members_can_add'] == true) IconButton(onPressed: () { Navigator.pop(ctx); inviteMember(); }, icon: const Icon(Icons.person_add_alt_1))]),
        Expanded(child: ListView(children: members.where((m) => m['status'] == 'active').map((m) {
          final p = (m['profiles'] as Map<String, dynamic>?) ?? <String, dynamic>{};
          return ListTile(leading: const CircleAvatar(child: Icon(Icons.person)), title: Text(p['display_name'] ?? p['username'] ?? 'Member'), subtitle: Text('@${p['username'] ?? ''} · ${m['role']}'), trailing: isAdmin && m['role'] != 'owner' ? PopupMenuButton<String>(onSelected: (v) async { if (v == 'remove') await repo.removeGroupMember(widget.groupId, m['user_id']); else await repo.setGroupRole(widget.groupId, m['user_id'], v); await load(); if (mounted) Navigator.pop(ctx); }, itemBuilder: (_) => const [PopupMenuItem(value: 'admin', child: Text('Make admin')), PopupMenuItem(value: 'member', child: Text('Make member')), PopupMenuItem(value: 'remove', child: Text('Remove member'))]) : null);
        }).toList())),
      ]))),
    ));
  }

  Future<void> inviteMember() async {
    final username = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Invite a member'), content: TextField(controller: username, decoration: const InputDecoration(labelText: 'Connectly username', prefixText: '@')), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Invite'))]));
    if (ok == true) { try { await repo.inviteGroupMember(widget.groupId, username.text); _toast(context, 'Invitation sent.'); await load(); } catch (e) { _toast(context, '$e'); } }
  }

  Future<void> settings() async {
    if (!isAdmin || group == null) return;
    var send = group!['members_can_send'] == true;
    var add = group!['members_can_add'] == true;
    var media = group!['media_enabled'] == true;
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
      title: const Text('Group permissions'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SwitchListTile(value: send, onChanged: (v) => setLocal(() => send = v), title: const Text('Members can send messages')),
        SwitchListTile(value: add, onChanged: (v) => setLocal(() => add = v), title: const Text('Members can invite others')),
        SwitchListTile(value: media, onChanged: (v) => setLocal(() => media = v), title: const Text('Allow group media')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () async { await repo.updateGroup(widget.groupId, membersCanSend: send, membersCanAdd: add, mediaEnabled: media); if (ctx.mounted) Navigator.pop(ctx); await load(); }, child: const Text('Save'))],
    )));
  }

  Future<void> messageMenu(Map<String, dynamic> m) async {
    final action = await showModalBottomSheet<String>(context: context, builder: (ctx) => Wrap(children: [
      ListTile(leading: const Icon(Icons.reply), title: const Text('Reply'), onTap: () => Navigator.pop(ctx, 'reply')),
      ListTile(leading: const Icon(Icons.add_reaction_outlined), title: const Text('React'), onTap: () => Navigator.pop(ctx, 'react')),
      if (m['sender_id'] == Supabase.instance.client.auth.currentUser?.id || isAdmin)
        ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete message'), onTap: () => Navigator.pop(ctx, 'delete')),
      if (m['sender_id'] != Supabase.instance.client.auth.currentUser?.id)
        ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Report message'), onTap: () => Navigator.pop(ctx, 'report')),
    ]));
    if (action == 'reply') { if (mounted) setState(() { replyId = m['id'] as String; replyText = (m['body'] ?? 'Attachment').toString(); }); }
    else if (action == 'react') {
      final emoji = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => Wrap(children: ['❤️','😂','😮','😢','👏','🔥','👍','👎'].map((e) => IconButton(
          onPressed: () => Navigator.pop(ctx, e),
          icon: Text(e, style: const TextStyle(fontSize: 26)),
        )).toList()),
      );
      if (emoji != null) { await repo.reactToGroupMessage(m['id'], emoji); await refreshLatest(); }
    } else if (action == 'delete') {
      try { await Supabase.instance.client.from('chat_group_messages').update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq('id', m['id']); await refreshLatest(); } catch (e) { _toast(context, '$e'); }
    } else if (action == 'report') {
      showContentReportDialog(context, contentType: 'group_message', contentId: m['id'] as String, reportedUserId: m['sender_id'] as String?);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = group ?? {};
    return Scaffold(
      appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(g['name'] ?? 'Group chat'), Text('${members.where((m) => m['status'] == 'active').length} members', style: Theme.of(context).textTheme.labelSmall)]), actions: [
        IconButton(tooltip: 'Voice call', onPressed: () async { try { final id=await ref.read(callRepositoryProvider).startCall(scopeType:'group',scopeId:widget.groupId,callType:'voice'); if(mounted)context.push('/call/$id'); } catch(e) { _toast(context,'Could not start call: $e'); } }, icon: const Icon(Icons.call_outlined)),
        IconButton(tooltip: 'Video call', onPressed: () async { try { final id=await ref.read(callRepositoryProvider).startCall(scopeType:'group',scopeId:widget.groupId,callType:'video'); if(mounted)context.push('/call/$id'); } catch(e) { _toast(context,'Could not start call: $e'); } }, icon: const Icon(Icons.videocam_outlined)),
        IconButton(tooltip: 'Members', onPressed: openMembers, icon: const Icon(Icons.people_alt_outlined)),
        IconButton(tooltip: 'Media library', onPressed: () => context.push('/media'), icon: const Icon(Icons.photo_library_outlined)),
        if (isAdmin) IconButton(tooltip: 'Permissions', onPressed: settings, icon: const Icon(Icons.tune)),
        PopupMenuButton<String>(onSelected: (value) async {
          try {
            if (value == 'leave') { await repo.leaveGroup(widget.groupId); if (mounted) context.pop(); }
            if (value == 'delete') { await repo.deleteGroup(widget.groupId); if (mounted) context.pop(); }
          } catch (e) { _toast(context, '$e'); }
        }, itemBuilder: (_) => [
          if (g['owner_id'] != Supabase.instance.client.auth.currentUser?.id) const PopupMenuItem(value: 'leave', child: Text('Leave group')),
          if (g['owner_id'] == Supabase.instance.client.auth.currentUser?.id) const PopupMenuItem(value: 'delete', child: Text('Delete group')),
        ]),
      ]),
      body: loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
        if ((g['description'] ?? '').toString().isNotEmpty) Container(width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), color: Theme.of(context).colorScheme.surfaceContainerLow, child: Text(g['description'])),
        Expanded(child: messages.isEmpty ? const _EmptyState(icon: Icons.forum_outlined, title: 'Start the conversation', detail: 'Send the first message to your group.') : ListView.builder(controller: scroll, padding: const EdgeInsets.all(12), itemCount: messages.length + (_loadingOlder ? 1 : 0), itemBuilder: (ctx, i) {
          if (_loadingOlder && i == 0) return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()));
          final m = messages[i - (_loadingOlder ? 1 : 0)]; final own = m['sender_id'] == Supabase.instance.client.auth.currentUser?.id; final profile = (m['profiles'] as Map<String, dynamic>?) ?? <String, dynamic>{};
          final reactions = (m['chat_group_message_reactions'] as List? ?? []);
          return Align(alignment: own ? Alignment.centerRight : Alignment.centerLeft, child: GestureDetector(onLongPress: () => messageMenu(m), child: Container(
            constraints: const BoxConstraints(maxWidth: 340), margin: const EdgeInsets.symmetric(vertical: 4), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: own ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!own) Text(profile['display_name'] ?? profile['username'] ?? 'Member', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
              if (m['reply_to_id'] != null) const Text('↪ Reply', style: TextStyle(fontSize: 11)),
              Text(m['deleted_at'] != null ? 'Message removed' : m['message_type']=='voice_note' ? 'Voice note' : m['body'] ?? '', style: TextStyle(fontStyle: m['deleted_at'] != null ? FontStyle.italic : FontStyle.normal)),
              if (m['media_path'] != null) FutureBuilder<String>(future: ref.read(mediaRepositoryProvider).signedUrl(m['media_path']), builder: (ctx, snap) {
                if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator());
                return MediaAttachmentPreview(url:snap.data!,kind:m['message_type']=='voice_note'?'audio':m['message_type'] as String,fileName:m['file_name']??'Attachment',fileSize:m['file_size'] as int? ?? 0);
              }),
              if (reactions.isNotEmpty) Wrap(children: reactions.map((r) => Padding(padding: const EdgeInsets.only(right: 4), child: Text(r['reaction'] as String))).toList()),
              Text((m['created_at'] ?? '').toString().toString().replaceFirst('T', ' ').substring(0, (m['created_at'] ?? '').toString().length >= 16 ? 16 : (m['created_at'] ?? '').toString().length), style: Theme.of(context).textTheme.labelSmall),
            ]),
          )));
        })),
        if (replyText != null) ListTile(dense: true, title: Text('Replying to: $replyText', maxLines: 1, overflow: TextOverflow.ellipsis), trailing: IconButton(onPressed: () => setState(() { replyId = null; replyText = null; }), icon: const Icon(Icons.close))),
        if (uploading) Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: LinearProgressIndicator(value: uploadProgress)),
        if (g['members_can_send'] == true || isAdmin) Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 12), child: Row(children: [
          IconButton(onPressed: uploading ? null : attach, icon: const Icon(Icons.attach_file)),
          IconButton(tooltip: recording ? 'Stop and send voice note' : 'Record voice note', onPressed: uploading || sending ? null : toggleGroupVoiceNote, icon: Icon(recording ? Icons.stop_circle : Icons.mic, color: recording ? Colors.red : null)),
          Expanded(child: TextField(controller: input, minLines: 1, maxLines: 5, decoration: InputDecoration(hintText: recording ? 'Recording voice note…' : 'Message the group…', filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none)))),
          IconButton(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded)),
        ])) else const Padding(padding: EdgeInsets.all(16), child: Text('Only group admins can send messages right now.')),
      ]),
    );
  }
}

class CommunitiesPage extends ConsumerStatefulWidget {
  const CommunitiesPage({super.key});
  @override
  ConsumerState<CommunitiesPage> createState() => _CommunitiesPageState();
}

class _CommunitiesPageState extends ConsumerState<CommunitiesPage> {
  bool mine = false, showInvites = false, loading = true;
  String query = '';
  final search = TextEditingController();
  Timer? debounce;
  List<Map<String, dynamic>> rows = [], invitations = [];
  GroupsCommunitiesRepository get repo => ref.read(groupsCommunitiesRepositoryProvider);
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() { search.dispose(); debounce?.cancel(); super.dispose(); }

  Future<void> load() async {
    setState(() => loading = true);
    try { if (showInvites) { invitations = await repo.communityInvitations(); rows = []; } else { rows = await repo.communities(mine: mine, query: query); } }
    catch (e) { if (mounted) _toast(context, '$e'); }
    if (mounted) setState(() => loading = false);
  }

  Future<void> create() async {
    final name = TextEditingController(); final description = TextEditingController();
    var privacy = 'public'; var discoverable = true; var approval = false;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
      title: const Text('Create a community'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, maxLength: 80, autofocus: true, decoration: const InputDecoration(labelText: 'Community name')),
        TextField(controller: description, maxLength: 1000, maxLines: 3, decoration: const InputDecoration(labelText: 'What is this community about?')),
        const SizedBox(height: 8),
        SegmentedButton<String>(segments: const [ButtonSegment(value: 'public', label: Text('Public'), icon: Icon(Icons.public)), ButtonSegment(value: 'private', label: Text('Private'), icon: Icon(Icons.lock_outline))], selected: {privacy}, onSelectionChanged: (s) => setLocal(() { privacy = s.first; if (privacy == 'private') discoverable = false; })),
        if (privacy == 'public') SwitchListTile(value: discoverable, onChanged: (v) => setLocal(() => discoverable = v), title: const Text('Show in discovery')),
        SwitchListTile(value: approval, onChanged: (v) => setLocal(() => approval = v), title: const Text('Approve new members')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create'))],
    )));
    if (ok != true || name.text.trim().length < 2) return;
    try {
      final id = await repo.createCommunity(name: name.text, description: description.text, privacy: privacy, discoverable: discoverable, joinApproval: approval);
      await load(); if (mounted) context.push('/community/$id');
    } catch (e) { _toast(context, 'Could not create community: $e'); }
  }

  @override
  Widget build(BuildContext context) => ConnectlyScaffold(
    title: 'Communities', selectedIndex: 3,
    onDestinationSelected: (i) { if (i == 0) context.go('/home'); if (i == 1) context.go('/moments'); if (i == 2) context.go('/messages'); if (i == 3) context.go('/communities'); if (i == 4) context.go('/profile'); },
    actions: [
      IconButton(tooltip: 'Group chats', onPressed: () => context.push('/groups'), icon: const Icon(Icons.forum_outlined)),
      IconButton(tooltip: 'Create community', onPressed: create, icon: const Icon(Icons.add_circle_outline)),
    ],
    body: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 6), child: TextField(controller: search, onChanged: (v) { debounce?.cancel(); debounce = Timer(const Duration(milliseconds: 300), () { query = v; if (!mine && !showInvites) load(); }); }, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Discover communities', border: OutlineInputBorder(borderRadius: BorderRadius.circular(18))))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: [
        ChoiceChip(label: const Text('Discover'), selected: !mine && !showInvites, onSelected: (_) { setState(() { mine = false; showInvites = false; }); load(); }),
        const SizedBox(width: 8), ChoiceChip(label: const Text('My communities'), selected: mine && !showInvites, onSelected: (_) { setState(() { mine = true; showInvites = false; }); load(); }),
        const SizedBox(width: 8), ChoiceChip(label: Text('Invitations${invitations.isNotEmpty ? ' · ${invitations.length}' : ''}'), selected: showInvites, onSelected: (_) { setState(() { mine = false; showInvites = true; }); load(); }),
      ])),
      Expanded(child: loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: load, child: showInvites
        ? (invitations.isEmpty
            ? ListView(children: const [SizedBox(height: 90), _EmptyState(icon: Icons.mail_outline, title: 'No invitations', detail: 'Community invitations will appear here.')])
            : ListView.builder(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), itemCount: invitations.length, itemBuilder: (ctx, i) {
                final row = invitations[i]; final c = (row['communities'] as Map<String, dynamic>?) ?? <String, dynamic>{};
                return Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.mail_outline)), title: Text(c['name'] ?? 'Community'), subtitle: Text('Invitation · ${c['privacy'] ?? 'private'} community'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/community/${c['id']}')));
              }))
        : (rows.isEmpty
            ? ListView(children: [const SizedBox(height: 90), _EmptyState(icon: Icons.diversity_3_outlined, title: mine ? 'No communities joined' : 'No communities found', detail: mine ? 'Explore communities or create one of your own.' : 'Try another search or create a new community.')])
            : ListView.builder(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), itemCount: rows.length, itemBuilder: (ctx, i) {
                final row = rows[i]; final c = mine ? (row['communities'] as Map<String, dynamic>?) ?? <String, dynamic>{} : row;
                return Card(clipBehavior: Clip.antiAlias, child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: CircleAvatar(radius: 26, child: Text((c['name'] ?? 'C').toString().substring(0, 1).toUpperCase())),
                  title: Text(c['name'] ?? 'Community'), subtitle: Text(c['description']?.toString().isNotEmpty == true ? c['description'] : '${c['privacy'] == 'private' ? 'Private' : 'Public'} community'),
                  trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/community/${c['id']}'),
                ));
              })))), 
    ]),
  );
}

class CommunityDetailPage extends ConsumerStatefulWidget {
  const CommunityDetailPage({super.key, required this.communityId, this.initialChannelId});
  final String communityId;
  final String? initialChannelId;
  @override
  ConsumerState<CommunityDetailPage> createState() => _CommunityDetailPageState();
}

class _CommunityDetailPageState extends ConsumerState<CommunityDetailPage> with WidgetsBindingObserver {
  Map<String, dynamic>? community, membership;
  List<Map<String, dynamic>> channels = [], members = [], messages = [];
  final ScrollController messageScroll = ScrollController();
  bool _loadingOlder = false, _hasMore = true;
  String? replyId, replyText;
  String? selectedChannel;
  bool loading = true, sending = false, uploading = false, recording = false; AudioRecorder? voiceRecorder; double uploadProgress = 0;
  final input = TextEditingController();
  RealtimeChannel? realtime;
  GroupsCommunitiesRepository get repo => ref.read(groupsCommunitiesRepositoryProvider);

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); messageScroll.addListener(_onMessageScroll); load(); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); input.dispose(); messageScroll.dispose(); voiceRecorder?.dispose(); if (realtime != null) Supabase.instance.client.removeChannel(realtime!); super.dispose(); }

  @override void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) unawaited(refreshLatest()); }

  Future<void> load() async {
    try {
      community = await repo.community(widget.communityId);
      membership = await repo.myCommunityMembership(widget.communityId);
      if (membership?['status'] == 'active') {
        if (realtime == null) connect();
        channels = await repo.channels(widget.communityId);
        members = await repo.communityMembers(widget.communityId);
        selectedChannel ??= channels.any((ch) => ch['id'] == widget.initialChannelId) ? widget.initialChannelId : (channels.isNotEmpty ? channels.first['id'] as String : null);
        if (selectedChannel != null) {
          messages = await repo.communityMessages(widget.communityId, selectedChannel!);
          _hasMore = messages.length == GroupsCommunitiesRepository.messagePageSize;
        }
      }
    } catch (e) { if (mounted && community == null) _toast(context, '$e'); }
    if (mounted) {
      setState(() => loading = false);
      WidgetsBinding.instance.addPostFrameCallback((_) { if (messageScroll.hasClients) messageScroll.jumpTo(messageScroll.position.maxScrollExtent); });
    }
  }

  void _onMessageScroll() {
    if (messageScroll.hasClients && messageScroll.position.pixels <= 120 && !_loadingOlder && _hasMore) {
      unawaited(loadOlder());
    }
  }

  Future<void> loadOlder() async {
    if (_loadingOlder || !_hasMore || messages.isEmpty || selectedChannel == null) return;
    final oldExtent = messageScroll.hasClients ? messageScroll.position.maxScrollExtent : 0.0;
    final oldOffset = messageScroll.hasClients ? messageScroll.offset : 0.0;
    _loadingOlder = true;
    if (mounted) setState(() {});
    final before = messages.first;
    try {
      final older = await repo.communityMessages(widget.communityId, selectedChannel!,
        beforeCreatedAt: before['created_at'] as String, beforeId: before['id'] as String);
      if (older.isEmpty) { _hasMore = false; }
      else {
        final ids = messages.map((m) => m['id']).toSet();
        final unique = older.where((m) => !ids.contains(m['id'])).toList();
        messages = [...unique, ...messages];
        _hasMore = older.length == GroupsCommunitiesRepository.messagePageSize;
        if (mounted) setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (messageScroll.hasClients) {
            final delta = messageScroll.position.maxScrollExtent - oldExtent;
            messageScroll.jumpTo((oldOffset + delta).clamp(0.0, messageScroll.position.maxScrollExtent));
          }
        });
      }
    } catch (_) {}
    _loadingOlder = false;
    if (mounted) setState(() {});
  }

  Future<void> refreshLatest() async {
    final stickToBottom = messageScroll.hasClients && messageScroll.position.maxScrollExtent - messageScroll.offset < 120;
    final channelId = selectedChannel;
    if (channelId == null) return;
    try {
      final fresh = await repo.communityMessages(widget.communityId, channelId);
      if (selectedChannel != channelId) return;
      final byId = <String, Map<String,dynamic>>{
        for (final m in messages) m['id'] as String: m,
        for (final m in fresh) m['id'] as String: m,
      };
      final merged = byId.values.toList()
        ..sort((a,b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
      if (mounted) {
        setState(() => messages = merged);
        if (stickToBottom) WidgetsBinding.instance.addPostFrameCallback((_) { if (messageScroll.hasClients) messageScroll.jumpTo(messageScroll.position.maxScrollExtent); });
      }
    } catch (_) {}
  }

  void connect() {
    realtime = Supabase.instance.client.channel('community:${widget.communityId}', opts: const RealtimeChannelConfig(private: true));
    realtime!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'community_messages',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'community_id', value: widget.communityId), callback: (_) => refreshLatest());
    realtime!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'community_members',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'community_id', value: widget.communityId), callback: (_) => load());
    realtime!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'community_channels',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'community_id', value: widget.communityId), callback: (_) => load());
    realtime!.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'communities',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: widget.communityId), callback: (_) => load());
    realtime!.subscribe();
  }

  bool get isModerator => ['owner','admin','moderator'].contains(membership?['role']) && membership?['status'] == 'active';
  bool get canCreateChannel => isModerator || (membership?['status'] == 'active' && community?['members_can_create_channels'] == true);
  bool get canPostSelectedChannel {
    if (selectedChannel == null) return false;
    final matching = channels.where((x) => x['id'] == selectedChannel).toList();
    if (matching.isEmpty) return false;
    return GroupsCommunitiesRules.canPost(
      activeMember: membership?['status'] == 'active',
      moderator: isModerator,
      membersCanPost: community?['members_can_post'] == true,
      channelType: matching.first['channel_type'] as String,
    );
  }

  Future<void> join() async {
    try { await repo.joinCommunity(community!); await load(); _toast(context, community!['join_approval'] == true ? 'Join request sent for approval.' : 'You joined the community.'); }
    catch (e) { _toast(context, 'Could not join: $e'); }
  }

  Future<void> selectChannel(String id) async {
    setState(() { selectedChannel = id; loading = true; messages = []; _hasMore = true; replyId = null; replyText = null; });
    try { messages = await repo.communityMessages(widget.communityId, id); _hasMore = messages.length == GroupsCommunitiesRepository.messagePageSize; }
    catch (e) { _toast(context, '$e'); }
    if (mounted) {
      setState(() => loading = false);
      WidgetsBinding.instance.addPostFrameCallback((_) { if (messageScroll.hasClients) messageScroll.jumpTo(messageScroll.position.maxScrollExtent); });
    }
  }

  Future<void> send() async {
    final body = input.text.trim(); if (body.isEmpty || selectedChannel == null || sending) return;
    setState(() => sending = true);
    try {
      final channel = channels.firstWhere((c) => c['id'] == selectedChannel);
      await repo.sendCommunityMessage(widget.communityId, selectedChannel!, body, messageType: channel['channel_type'] == 'announcement' ? 'announcement' : 'text', replyTo: replyId);
      input.clear(); replyId = null; replyText = null; await refreshLatest();
    } catch (e) { _toast(context, 'Message not sent: $e'); }
    if (mounted) setState(() => sending = false);
  }

  Future<void> attachCommunityMedia() async {
    if (community?['media_enabled'] != true || selectedChannel == null) { _toast(context, 'Community media is disabled or no channel is selected.'); return; }
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, withData: true, allowedExtensions: [...MediaRules.imageExtensions,...MediaRules.videoExtensions,...MediaRules.audioExtensions,...MediaRules.documentExtensions]);
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.single; if (f.bytes == null) return;
    setState(() { sending = true; uploading = true; uploadProgress = 0; });
    try {
      final asset = await ref.read(mediaRepositoryProvider).upload(scopeType: 'community', scopeId: widget.communityId, filename: f.name, bytes: f.bytes!, onProgress: (p) { if (mounted) setState(() => uploadProgress = p.fraction); });
      try { await repo.sendCommunityMessage(widget.communityId, selectedChannel!, '', messageType: asset['media_kind'] as String, mediaPath: asset['storage_path'] as String, fileName: asset['file_name'] as String, mimeType: asset['mime_type'] as String, fileSize: asset['file_size'] as int, replyTo: replyId); } catch (_) { await ref.read(mediaRepositoryProvider).deleteAsset(asset); rethrow; }
      replyId = null; replyText = null; await refreshLatest();
    } catch (e) { _toast(context, 'Upload failed: $e'); }
    finally { if (mounted) setState(() { sending = false; uploading = false; }); }
  }

  Future<void> toggleCommunityVoiceNote() async {
    if (community?['media_enabled'] != true || selectedChannel == null) {
      _toast(context, 'Community media is disabled or no channel is selected.');
      return;
    }
    if (!recording) {
      final recorder = AudioRecorder();
      if (!await recorder.hasPermission()) { await recorder.dispose(); _toast(context, 'Microphone permission is required.'); return; }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/connectly_community_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      try {
        await recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100, numChannels: 1, autoGain: true, echoCancel: true, noiseSuppress: true), path: path);
        voiceRecorder = recorder;
        if (mounted) setState(() => recording = true);
      } catch (e) { await recorder.dispose(); _toast(context, 'Could not record voice note: $e'); }
      return;
    }
    final recorder = voiceRecorder; voiceRecorder = null;
    if (recorder == null) return;
    try {
      final path = await recorder.stop(); await recorder.dispose();
      if (mounted) setState(() => recording = false);
      if (path == null) return;
      final file = File(path); final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      if (mounted) setState(() { uploading = true; sending = true; });
      final asset = await ref.read(mediaRepositoryProvider).upload(
        scopeType: 'community', scopeId: widget.communityId, filename: 'voice-note.m4a',
        bytes: bytes, mimeType: 'audio/mp4', compress: false,
        onProgress: (p) { if (mounted) setState(() => uploadProgress = p.fraction); },
      );
      try {
        await repo.sendCommunityMessage(widget.communityId, selectedChannel!, '',
          messageType: 'voice_note', mediaPath: asset['storage_path'] as String,
          fileName: asset['file_name'] as String, mimeType: asset['mime_type'] as String,
          fileSize: asset['file_size'] as int, replyTo: replyId);
      } catch (_) { await ref.read(mediaRepositoryProvider).deleteAsset(asset); rethrow; }
      replyId = null; replyText = null; await file.delete(); await refreshLatest();
    } catch (e) { _toast(context, 'Voice note failed: $e'); }
    finally { if (mounted) setState(() { uploading = false; sending = false; }); }
  }

  Future<void> createChannel() async {
    final name = TextEditingController(); final description = TextEditingController(); var type = 'chat';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
      title: const Text('Create a channel'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Channel name', prefixText: '#')),
        TextField(controller: description, decoration: const InputDecoration(labelText: 'Description')),
        const SizedBox(height: 10),
        SegmentedButton<String>(segments: const [ButtonSegment(value: 'chat', label: Text('Chat')), ButtonSegment(value: 'announcement', label: Text('Announcements'))], selected: {type}, onSelectionChanged: (v) => setLocal(() => type = v.first)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create'))],
    )));
    if (ok == true) { try { await repo.createChannel(widget.communityId, name.text, description.text, type); await load(); } catch (e) { _toast(context, '$e'); } }
  }

  Future<void> settings() async {
    final c = community!; var discoverable = c['discoverable'] == true; var approval = c['join_approval'] == true;
    var posting = c['members_can_post'] == true; var channelCreation = c['members_can_create_channels'] == true; var media = c['media_enabled'] == true;
    var privacy = c['privacy'] as String;
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
      title: const Text('Community settings'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        SegmentedButton<String>(segments: const [ButtonSegment(value: 'public', label: Text('Public')), ButtonSegment(value: 'private', label: Text('Private'))], selected: {privacy}, onSelectionChanged: (v) => setLocal(() { privacy = v.first; if (privacy == 'private') discoverable = false; })),
        SwitchListTile(value: discoverable, onChanged: privacy == 'public' ? (v) => setLocal(() => discoverable = v) : null, title: const Text('Discoverable')),
        SwitchListTile(value: approval, onChanged: (v) => setLocal(() => approval = v), title: const Text('Approve membership')),
        SwitchListTile(value: posting, onChanged: (v) => setLocal(() => posting = v), title: const Text('Members can post in chat channels')),
        SwitchListTile(value: channelCreation, onChanged: (v) => setLocal(() => channelCreation = v), title: const Text('Members can create channels')),
        SwitchListTile(value: media, onChanged: (v) => setLocal(() => media = v), title: const Text('Allow media')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () async { await repo.updateCommunitySettings(widget.communityId, discoverable: discoverable, joinApproval: approval, membersCanPost: posting, membersCanCreateChannels: channelCreation, mediaEnabled: media, privacy: privacy); if (ctx.mounted) Navigator.pop(ctx); await load(); }, child: const Text('Save'))],
    )));
  }

  Future<void> messageMenu(Map<String, dynamic> message) async {
    final action = await showModalBottomSheet<String>(context: context, builder: (ctx) => Wrap(children: [
      ListTile(leading: const Icon(Icons.reply), title: const Text('Reply'), onTap: () => Navigator.pop(ctx, 'reply')),
      ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Report message'), onTap: () => Navigator.pop(ctx, 'report')),
      if (isModerator) ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Remove message'), onTap: () => Navigator.pop(ctx, 'remove')),
    ]));
    if (action == 'reply') { if (mounted) setState(() { replyId = message['id'] as String; replyText = (message['body'] ?? 'Attachment').toString(); }); }
    else if (action == 'report') {
      final reason = await showDialog<String>(context: context, builder: (ctx) => SimpleDialog(title: const Text('Report reason'), children: ['spam','harassment','hate','violence','misinformation','other'].map((r) => SimpleDialogOption(onPressed: () => Navigator.pop(ctx, r), child: Text(r))).toList()));
      if (reason != null) { try { await repo.reportCommunityMessage(widget.communityId, message['id'], reason, ''); _toast(context, 'Report submitted to community moderators.'); } catch (e) { _toast(context, '$e'); } }
    } else if (action == 'remove') {
      try { await repo.moderateMessage(widget.communityId, message['id'], 'Removed by community moderation.'); await load(); } catch (e) { _toast(context, '$e'); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = community ?? {};
    final active = membership?['status'] == 'active';
    return Scaffold(
      appBar: AppBar(title: Text(c['name'] ?? 'Community'), actions: [if (active) IconButton(tooltip: 'Media library', onPressed: () => context.push('/media'), icon: const Icon(Icons.photo_library_outlined)),
        if (active) IconButton(tooltip: 'Members', onPressed: () => context.push('/community/${widget.communityId}/moderation'), icon: const Icon(Icons.people_alt_outlined)),
        if (isModerator) IconButton(tooltip: 'Settings', onPressed: settings, icon: const Icon(Icons.tune)),
        if (active) PopupMenuButton<String>(onSelected: (value) async {
          try {
            if (value == 'leave') { await repo.leaveCommunity(widget.communityId); if (mounted) context.pop(); }
            if (value == 'delete') { await repo.deleteCommunity(widget.communityId); if (mounted) context.pop(); }
          } catch (e) { _toast(context, '$e'); }
        }, itemBuilder: (_) => [
          if (c['owner_id'] != Supabase.instance.client.auth.currentUser?.id) const PopupMenuItem(value: 'leave', child: Text('Leave community')),
          if (c['owner_id'] == Supabase.instance.client.auth.currentUser?.id) const PopupMenuItem(value: 'delete', child: Text('Delete community')),
        ]),
      ]),
      body: loading ? const Center(child: CircularProgressIndicator()) : !active ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 34, child: Icon(c['privacy'] == 'private' ? Icons.lock_outline : Icons.diversity_3, size: 32)),
        const SizedBox(height: 16), Text(c['name'] ?? 'Community', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8), Text(c['description'] ?? '', textAlign: TextAlign.center),
        const SizedBox(height: 12), Text(c['privacy'] == 'private' ? 'This is a private community. You need an invitation from its moderators to join.' : (c['join_approval'] == true ? 'Your request will be reviewed by the community moderators.' : 'Join to participate in channels and announcements.')),
        const SizedBox(height: 16),
        if (membership?['status'] == 'pending') const Chip(label: Text('Request pending'))
        else if (membership?['status'] == 'invited') FilledButton.icon(onPressed: () async { try { await repo.acceptCommunityInvite(widget.communityId); await load(); } catch (e) { _toast(context, '$e'); } }, icon: const Icon(Icons.check), label: const Text('Accept invitation'))
        else if (c['privacy'] != 'private') FilledButton.icon(onPressed: join, icon: const Icon(Icons.group_add), label: const Text('Join community')),
      ]))) : Column(children: [
        if ((c['description'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Align(alignment: Alignment.centerLeft, child: Text(c['description']!, maxLines: 2, overflow: TextOverflow.ellipsis))),
        SizedBox(height: 52, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: channels.map((ch) => Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5), child: ChoiceChip(label: Text(ch['channel_type'] == 'announcement' ? '📢 ${ch['name']}' : '#${ch['name']}'), selected: selectedChannel == ch['id'], onSelected: (_) => selectChannel(ch['id'])))).toList())),
        if (canCreateChannel) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: createChannel, icon: const Icon(Icons.add), label: const Text('Add channel'))),
        Expanded(child: messages.isEmpty ? const _EmptyState(icon: Icons.forum_outlined, title: 'Nothing here yet', detail: 'Start the conversation in this channel.') : ListView.builder(controller: messageScroll, padding: const EdgeInsets.all(12), itemCount: messages.length + (_loadingOlder ? 1 : 0), itemBuilder: (ctx, i) {
          if (_loadingOlder && i == 0) return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()));
          final m = messages[i - (_loadingOlder ? 1 : 0)]; final p = (m['profiles'] as Map<String, dynamic>?) ?? <String, dynamic>{};
          return GestureDetector(onLongPress: () => messageMenu(m), child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(p['display_name'] ?? p['username'] ?? 'Member', style: const TextStyle(fontWeight: FontWeight.bold))), if (m['is_pinned'] == true) const Icon(Icons.push_pin, size: 15)]),
            if (m['reply_to_id'] != null) const Text('↪ Reply', style: TextStyle(fontSize: 11)),
            const SizedBox(height: 4), Text(m['deleted_at'] != null ? 'Message removed' : m['body'] ?? ''), if (m['media_path'] != null) FutureBuilder<String>(future: ref.read(mediaRepositoryProvider).signedUrl(m['media_path']), builder: (ctx,snap) { if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()); return MediaAttachmentPreview(url:snap.data!,kind:m['message_type']=='voice_note'?'audio':m['message_type'] as String,fileName:m['file_name']??'Attachment',fileSize:m['file_size'] as int? ?? 0); }),
            Text((m['created_at'] ?? '').toString(), style: Theme.of(context).textTheme.labelSmall),
          ]))));
        })),
        if (replyText != null) ListTile(dense: true, title: Text('Replying to: $replyText', maxLines: 1, overflow: TextOverflow.ellipsis), trailing: IconButton(onPressed: () => setState(() { replyId = null; replyText = null; }), icon: const Icon(Icons.close))),
        if (uploading) Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: LinearProgressIndicator(value: uploadProgress)),
        if (selectedChannel != null && canPostSelectedChannel) Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 12), child: Row(children: [
          IconButton(onPressed: sending ? null : attachCommunityMedia, icon: const Icon(Icons.attach_file)),
          IconButton(tooltip: recording ? 'Stop and send voice note' : 'Record voice note', onPressed: sending ? null : toggleCommunityVoiceNote, icon: Icon(recording ? Icons.stop_circle : Icons.mic, color: recording ? Colors.red : null)),
          Expanded(child: TextField(controller: input, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: recording ? 'Recording voice note…' : channels.firstWhere((x) => x['id'] == selectedChannel)['channel_type'] == 'announcement' ? 'Post an announcement…' : 'Message this channel…', filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none)))),
          IconButton(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded)),
        ])) else if (selectedChannel != null) const Padding(padding: EdgeInsets.all(14), child: Text('Only community moderators can post in this channel.')),
      ]),
    );
  }
}

class CommunityModerationPage extends ConsumerStatefulWidget {
  const CommunityModerationPage({super.key, required this.communityId});
  final String communityId;
  @override
  ConsumerState<CommunityModerationPage> createState() => _CommunityModerationPageState();
}

class _CommunityModerationPageState extends ConsumerState<CommunityModerationPage> {
  List<Map<String, dynamic>> members = [], reports = [];
  Map<String, dynamic>? myMembership;
  bool loading = true;
  GroupsCommunitiesRepository get repo => ref.read(groupsCommunitiesRepositoryProvider);
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    setState(() => loading = true);
    try {
      members = await repo.communityMembers(widget.communityId);
      myMembership = await repo.myCommunityMembership(widget.communityId);
      if (['owner','admin','moderator'].contains(myMembership?['role']) && myMembership?['status'] == 'active') {
        reports = await repo.reports(widget.communityId);
      } else { reports = []; }
    }
    catch (e) { if (mounted) _toast(context, '$e'); }
    if (mounted) setState(() => loading = false);
  }

  Future<void> invite() async {
    if (!['owner','admin','moderator'].contains(myMembership?['role'])) return;
    final username = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Invite to community'),
      content: TextField(controller: username, decoration: const InputDecoration(labelText: 'Connectly username', prefixText: '@')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Invite'))],
    ));
    if (ok == true) {
      try { await repo.inviteCommunityMember(widget.communityId, username.text); _toast(context, 'Member invited.'); await load(); }
      catch (e) { _toast(context, '$e'); }
    }
  }

  bool get isModerator => ['owner','admin','moderator'].contains(myMembership?['role']) && myMembership?['status'] == 'active';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Community members & moderation'), actions: [
      if (isModerator) IconButton(onPressed: invite, tooltip: 'Invite member', icon: const Icon(Icons.person_add_alt_1)),
      IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
    ]),
    body: loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.all(12), children: [
      _SectionHeading(title: 'Members', subtitle: '${members.where((m) => m['status'] == 'active').length} active'),
      ...members.map((m) {
        final p = (m['profiles'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        return ListTile(leading: const CircleAvatar(child: Icon(Icons.person)), title: Text(p['display_name'] ?? p['username'] ?? 'Member'), subtitle: Text('${m['role']} · ${m['status']}'),
          trailing: m['role'] == 'owner' || !isModerator ? const Icon(Icons.person_outline) : PopupMenuButton<String>(onSelected: (v) async {
            try {
              if (v == 'approve') await repo.updateCommunityMember(widget.communityId, m['user_id'], status: 'active');
              if (v == 'ban') { await repo.updateCommunityMember(widget.communityId, m['user_id'], status: 'banned'); await repo.createModerationAction(widget.communityId, targetUserId: m['user_id'], action: 'ban_member', reason: 'Community rules'); }
              if (v == 'unban') { await repo.updateCommunityMember(widget.communityId, m['user_id'], status: 'active'); await repo.createModerationAction(widget.communityId, targetUserId: m['user_id'], action: 'unban_member'); }
              if (v == 'moderator') await repo.updateCommunityMember(widget.communityId, m['user_id'], role: 'moderator');
              if (v == 'member') await repo.updateCommunityMember(widget.communityId, m['user_id'], role: 'member');
              await load();
            } catch (e) { _toast(context, '$e'); }
          }, itemBuilder: (_) => [
            if (m['status'] == 'pending') const PopupMenuItem(value: 'approve', child: Text('Approve join request')),
            if (m['status'] == 'active') const PopupMenuItem(value: 'ban', child: Text('Ban member')),
            if (m['status'] == 'banned') const PopupMenuItem(value: 'unban', child: Text('Unban member')),
            if (m['status'] == 'active') const PopupMenuItem(value: 'moderator', child: Text('Make moderator')),
            if (m['status'] == 'active') const PopupMenuItem(value: 'member', child: Text('Make regular member')),
          ]));
      }),
      const Divider(height: 32),
      _SectionHeading(title: 'Open reports', subtitle: '${reports.length} awaiting review'),
      if (reports.isEmpty) const Text('No open reports.'),
      ...reports.map((r) => Card(child: ListTile(title: Text('Reported for ${r['reason']}'), subtitle: Text(r['details']?.toString().isNotEmpty == true ? r['details'] : 'Message ID: ${r['message_id'] ?? '—'}'), trailing: PopupMenuButton<String>(onSelected: (v) async { await repo.resolveReport(r['id'], v); await load(); }, itemBuilder: (_) => const [PopupMenuItem(value: 'reviewed', child: Text('Mark reviewed')), PopupMenuItem(value: 'actioned', child: Text('Action taken')), PopupMenuItem(value: 'dismissed', child: Text('Dismiss'))])))),
    ])),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 8), child: Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)), Text(subtitle, style: Theme.of(context).textTheme.labelMedium)]));
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.title, required this.detail});
  final IconData icon; final String title, detail;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 12), Text(title, style: Theme.of(context).textTheme.titleMedium), const SizedBox(height: 6), Text(detail, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium)]));
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message; final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(message, textAlign: TextAlign.center), const SizedBox(height: 12), FilledButton(onPressed: onRetry, child: const Text('Try again'))])));
}

void _toast(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}
