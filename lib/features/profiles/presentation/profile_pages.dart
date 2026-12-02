import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../design_system/components/connectly_avatar.dart';
import '../../../design_system/components/connectly_button.dart';
import '../../../design_system/components/connectly_card.dart';
import '../../../design_system/tokens/app_tokens.dart';
import '../data/profile_repository.dart';
import '../domain/profile_providers.dart';
import '../domain/profile_input_rules.dart';
import '../../security/presentation/privacy_security_pages.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, this.userId});
  final String? userId;
  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _busy = false;
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(profileByIdProvider);
      ref.invalidate(myProfileProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your changes have been saved.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_message(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object error) => error is PostgrestException ? error.message : error.toString();

  Future<void> _upload(ProfileRepository repository, String kind) async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false, withData: true);
    if (result == null || result.files.single.bytes == null) return;
    final PlatformFile file = result.files.single;
    await _run(() async {
      await repository.uploadProfileImage(bytes: file.bytes!, fileName: file.name, kind: kind);
    });
  }

  @override
  Widget build(BuildContext context) {
    final String? currentId = Supabase.instance.client.auth.currentUser?.id;
    final String id = widget.userId ?? currentId ?? '';
    final bool own = id == currentId;
    final profileAsync = ref.watch(profileByIdProvider(id));
    final ProfileRepository repository = ref.watch(profileRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(own ? 'My profile' : 'Profile'), actions: <Widget>[
        if (own) IconButton(tooltip: 'Follow requests', onPressed: () => context.push('/follow-requests'), icon: const Icon(Icons.person_add_alt_1_outlined)),
        if (own) IconButton(tooltip: 'Profile settings', onPressed: () => context.push('/profile-settings'), icon: const Icon(Icons.settings_outlined)),
      ]),
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace s) => Center(child: Text(_message(e))),
        data: (Map<String, dynamic>? profile) {
          if (profile == null) return const Center(child: Text('This profile is unavailable.'));
          final String name = profile['display_name'] as String? ?? 'Connectly member';
          final String? avatar = repository.publicImageUrl(profile['avatar_path'] as String?);
          final String? cover = repository.publicImageUrl(profile['cover_path'] as String?);
          final Future<int> followers = repository.count(id, followers: true);
          final Future<int> following = repository.count(id, followers: false);
          return ListView(padding: const EdgeInsets.only(bottom: 36), children: <Widget>[
            Stack(clipBehavior: Clip.none, children: <Widget>[
              GestureDetector(onTap: own ? () => _upload(repository, 'cover') : null, child: Container(height: 190, decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, image: cover == null ? null : DecorationImage(image: NetworkImage(cover), fit: BoxFit.cover)), child: own ? Align(alignment: Alignment.topRight, child: Padding(padding: const EdgeInsets.all(12), child: _ImageAction(label: 'Edit cover', icon: Icons.camera_alt_outlined))) : null)),
              Positioned(left: 22, bottom: -48, child: GestureDetector(onTap: own ? () => _upload(repository, 'avatar') : null, child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, shape: BoxShape.circle), child: Stack(children: <Widget>[ConnectlyAvatar(image: avatar == null ? null : NetworkImage(avatar), initials: name, size: 92), if (own) const Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 15, child: Icon(Icons.camera_alt, size: 16)))])))),
            ]),
            const SizedBox(height: 58),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Row(children: <Widget>[Expanded(child: Text(name, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800))), if (profile['is_verified'] == true) const Icon(Icons.verified_rounded, color: Color(0xFF2789E8), size: 22)]),
              Row(children: <Widget>[
                Text('@${profile['username'] ?? 'username'}', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                if (profile['is_private'] == true) const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.lock_outline, size: 15)),
              ]),
              if ((profile['bio'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(profile['bio'] as String, style: Theme.of(context).textTheme.bodyLarge)),
              if ((profile['location'] as String? ?? '').isNotEmpty) _MetaLine(icon: Icons.location_on_outlined, text: profile['location'] as String),
              if ((profile['website'] as String? ?? '').isNotEmpty) _MetaLine(icon: Icons.link_rounded, text: profile['website'] as String),
              const SizedBox(height: 18),
              if (profile['is_private'] == true && !own)
                Text('Private account · Follow to see connections', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))
              else
                FutureBuilder<List<int>>(future: Future.wait(<Future<int>>[followers, following]), builder: (context, snapshot) {
                  final values = snapshot.data ?? <int>[0, 0];
                  return Row(children: <Widget>[
                    _CountButton(count: values[0], label: 'Followers', onTap: () => context.push('/connections/$id/followers')),
                    const SizedBox(width: 24), _CountButton(count: values[1], label: 'Following', onTap: () => context.push('/connections/$id/following')),
                  ]);
                }),
              const SizedBox(height: 18),
              if (own) Wrap(spacing: 10, runSpacing: 8, children: <Widget>[
                ConnectlyButton(label: 'Edit profile', icon: Icons.edit_outlined, onPressed: _busy ? null : () => context.push('/edit-profile')),
                OutlinedButton.icon(onPressed: () => context.push('/profile-settings'), icon: const Icon(Icons.shield_outlined), label: const Text('Privacy & verification')),
              ]) else _OtherProfileActions(profileId: id, isPrivate: profile['is_private'] == true),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 12),
              Text('About', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              ConnectlyCard(variant: ConnectlyCardVariant.subtle, child: Row(children: <Widget>[const Icon(Icons.calendar_month_outlined), const SizedBox(width: 10), Expanded(child: Text('On Connectly since ${_date(profile['created_at'])}'))])),
            ])),
          ]);
        },
      ),
    );
  }
  String _date(Object? raw) { final date = DateTime.tryParse(raw?.toString() ?? ''); return date == null ? 'recently' : '${date.month}/${date.year}'; }
}

class _OtherProfileActions extends ConsumerStatefulWidget {
  const _OtherProfileActions({required this.profileId, required this.isPrivate});
  final String profileId;
  final bool isPrivate;
  @override
  ConsumerState<_OtherProfileActions> createState() => _OtherProfileActionsState();
}
class _OtherProfileActionsState extends ConsumerState<_OtherProfileActions> {
  bool loading = true;
  Map<String, dynamic> state = <String, dynamic>{};
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async { state = await ref.read(profileRepositoryProvider).relationship(widget.profileId); if (mounted) setState(() => loading = false); }
  Future<void> _act(Future<void> Function() action) async { try { await action(); await _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); } }
  @override
  Widget build(BuildContext context) {
    final outgoing = state['outgoing'] as Map<String, dynamic>?;
    final bool blocked = state['blocked'] == true;
    final String status = outgoing?['status'] as String? ?? '';
    return Wrap(spacing: 10, children: <Widget>[
      FilledButton.icon(onPressed: loading || blocked ? null : () => _act(() async { if (status.isEmpty) { await ref.read(profileRepositoryProvider).follow(widget.profileId); } else { await ref.read(profileRepositoryProvider).unfollow(widget.profileId); } }), icon: Icon(status == 'pending' ? Icons.hourglass_top : status == 'accepted' ? Icons.check : Icons.person_add_alt_1), label: Text(blocked ? 'Blocked' : status == 'pending' ? 'Requested' : status == 'accepted' ? 'Following' : widget.isPrivate ? 'Request to follow' : 'Follow')),
      OutlinedButton.icon(onPressed: loading ? null : () => _act(() => ref.read(profileRepositoryProvider).setRestricted(widget.profileId, state['restricted'] != true)), icon: const Icon(Icons.visibility_off_outlined), label: Text(state['restricted'] == true ? 'Unrestrict' : 'Restrict')),
      PopupMenuButton<String>(onSelected: (value) { if (value == 'report') { showUserReportDialog(context, widget.profileId); } else { _act(() => ref.read(profileRepositoryProvider).setBlocked(widget.profileId, value == 'block')); } }, itemBuilder: (_) => <PopupMenuEntry<String>>[PopupMenuItem(value: blocked ? 'unblock' : 'block', child: Text(blocked ? 'Unblock user' : 'Block user')), const PopupMenuItem(value: 'report', child: Text('Report account'))], child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.more_horiz))),
    ]);
  }
}

class EditProfilePage extends ConsumerStatefulWidget {
  const EditProfilePage({super.key});
  @override
  ConsumerState<EditProfilePage> createState() => _EditProfilePageState();
}
class _EditProfilePageState extends ConsumerState<EditProfilePage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(); final _username = TextEditingController(); final _bio = TextEditingController(); final _website = TextEditingController(); final _location = TextEditingController();
  bool _private = false; bool _loaded = false; bool _saving = false;
  @override
  void dispose() { _name.dispose(); _username.dispose(); _bio.dispose(); _website.dispose(); _location.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider);
    return Scaffold(appBar: AppBar(title: const Text('Edit profile')), body: profile.when(loading: () => const Center(child: CircularProgressIndicator()), error: (e,s) => Center(child: Text(e.toString())), data: (data) {
      if (data == null) return const Center(child: Text('Profile not found.'));
      if (!_loaded) { _name.text = data['display_name'] as String? ?? ''; _username.text = data['username'] as String? ?? ''; _bio.text = data['bio'] as String? ?? ''; _website.text = data['website'] as String? ?? ''; _location.text = data['location'] as String? ?? ''; _private = data['is_private'] == true; _loaded = true; }
      return Form(key: _form, child: ListView(padding: const EdgeInsets.all(20), children: <Widget>[
        TextFormField(controller: _name, maxLength: 40, decoration: const InputDecoration(labelText: 'Display name'), validator: ProfileInputRules.validateDisplayName),
        TextFormField(controller: _username, maxLength: 20, decoration: const InputDecoration(labelText: 'Username', prefixText: '@'), validator: ProfileInputRules.validateUsername),
        TextFormField(controller: _bio, maxLength: 160, maxLines: 4, validator: ProfileInputRules.validateBiography, decoration: const InputDecoration(labelText: 'Biography', hintText: 'Tell people a little about yourself')),
        TextFormField(controller: _website, maxLength: 200, decoration: const InputDecoration(labelText: 'Website', prefixIcon: Icon(Icons.link))),
        TextFormField(controller: _location, maxLength: 80, decoration: const InputDecoration(labelText: 'Location', prefixIcon: Icon(Icons.location_on_outlined))),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _private, onChanged: (v) => setState(() => _private = v), title: const Text('Private account'), subtitle: const Text('New followers must be approved.')),
        const SizedBox(height: 20), FilledButton(onPressed: _saving ? null : _save, child: _saving ? const CircularProgressIndicator() : const Text('Save changes')),
      ]));
    }));
  }
  Future<void> _save() async { if (!_form.currentState!.validate()) return; setState(() => _saving = true); try { await ref.read(profileRepositoryProvider).updateProfile(displayName: _name.text, username: _username.text, bio: _bio.text, website: _website.text, location: _location.text, isPrivate: _private); ref.invalidate(myProfileProvider); ref.invalidate(profileByIdProvider); if (mounted) context.pop(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is PostgrestException ? e.message : e.toString()))); } finally { if (mounted) setState(() => _saving = false); } }
}

class ProfileSettingsPage extends ConsumerWidget {
  const ProfileSettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: const Text('Profile settings')), body: ListView(padding: const EdgeInsets.all(20), children: <Widget>[
    ListTile(leading: const Icon(Icons.shield_outlined), title: const Text('Privacy & security'), subtitle: const Text('Privacy controls, two-factor authentication and devices'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/security/privacy')),
    ListTile(leading: const Icon(Icons.article_outlined), title: const Text('Open-source licenses'), subtitle: const Text('Review third-party software and FFmpeg notices'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/legal/licenses')),
    ListTile(leading: const Icon(Icons.devices_outlined), title: const Text('Devices & sessions'), subtitle: const Text('Review active sign-in sessions'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/security/devices')),
    ListTile(leading: const Icon(Icons.person_add_alt_1_outlined), title: const Text('Follow requests'), subtitle: const Text('Review people who want to follow you'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/follow-requests')),
    ListTile(leading: const Icon(Icons.verified_user_outlined), title: const Text('Request verification'), subtitle: const Text('Submit your account for moderator review'), trailing: const Icon(Icons.chevron_right), onTap: () => _verificationDialog(context, ref)),
    ListTile(leading: const Icon(Icons.block_outlined), title: const Text('Blocked accounts'), subtitle: const Text('Manage accounts you have blocked'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/blocked-users')),
    ListTile(leading: const Icon(Icons.visibility_off_outlined), title: const Text('Restricted accounts'), subtitle: const Text('Manage accounts you have restricted'), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/restricted-users')),
    const Padding(padding: EdgeInsets.only(top: 18), child: Text('Verification is reviewed by Connectly moderators. A request does not automatically grant a badge.')),
  ]));
  Future<void> _verificationDialog(BuildContext context, WidgetRef ref) async { final controller = TextEditingController(); final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Verification request'), content: TextField(controller: controller, minLines: 3, maxLines: 6, decoration: const InputDecoration(hintText: 'Explain why your account should be verified (20–1000 characters).')), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit'))])); if (ok == true) { try { await ref.read(profileRepositoryProvider).submitVerificationRequest(controller.text); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Verification request submitted for review.'))); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); } } controller.dispose(); }
}

class FollowRequestsPage extends ConsumerStatefulWidget { const FollowRequestsPage({super.key}); @override ConsumerState<FollowRequestsPage> createState() => _FollowRequestsPageState(); }
class _FollowRequestsPageState extends ConsumerState<FollowRequestsPage> {
  late Future<List<Map<String,dynamic>>> requests;
  @override void initState() { super.initState(); requests = ref.read(profileRepositoryProvider).getFollowRequests(); }
  void refresh() => setState(() => requests = ref.read(profileRepositoryProvider).getFollowRequests());
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Follow requests')), body: FutureBuilder<List<Map<String,dynamic>>>(future: requests, builder: (context,s) { if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator()); if (s.hasError) return Center(child: Text(s.error.toString())); final rows = s.data ?? []; if (rows.isEmpty) return const Center(child: Text('No pending follow requests.')); return ListView.builder(itemCount: rows.length, itemBuilder: (context,i) { final row=rows[i]; final user=row['profiles'] as Map<String,dynamic>? ?? {}; return ListTile(leading: const ConnectlyAvatar(size: 44), title: Text(user['display_name'] as String? ?? 'Connectly member'), subtitle: Text('@${user['username'] ?? 'unknown'}'), trailing: FilledButton(onPressed: () async { await ref.read(profileRepositoryProvider).acceptFollowRequest(row['follower_id'] as String); refresh(); }, child: const Text('Accept'))); }); }));
}

class ConnectionsPage extends ConsumerWidget { const ConnectionsPage({super.key, required this.userId, required this.followers}); final String userId; final bool followers; @override Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: Text(followers ? 'Followers' : 'Following')), body: FutureBuilder<List<Map<String,dynamic>>>(future: ref.read(profileRepositoryProvider).getConnections(userId, followers: followers), builder: (context,s) { if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator()); if (s.hasError) return Center(child: Text(s.error.toString())); final rows=s.data ?? []; return ListView.builder(itemCount: rows.length, itemBuilder: (context,i) { final user=rows[i]['profiles'] as Map<String,dynamic>? ?? {}; return ListTile(leading: const ConnectlyAvatar(size: 44), title: Text(user['display_name'] as String? ?? 'Connectly member'), subtitle: Text('@${user['username'] ?? 'unknown'}'), trailing: followers && Supabase.instance.client.auth.currentUser?.id == userId ? TextButton(onPressed: () async { await ref.read(profileRepositoryProvider).removeFollower(user['id'] as String); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Follower removed.'))); }, child: const Text('Remove')) : null, onTap: () => context.push('/profile/${user['id']}')); }); }));
}

class _ImageAction extends StatelessWidget { const _ImageAction({required this.label, required this.icon}); final String label; final IconData icon; @override Widget build(BuildContext context) => DecoratedBox(decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(AppTokens.radius12)), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[Icon(icon, color: Colors.white, size: 16), const SizedBox(width: 6), Text(label, style: const TextStyle(color: Colors.white))]))); }
class _MetaLine extends StatelessWidget { const _MetaLine({required this.icon, required this.text}); final IconData icon; final String text; @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: <Widget>[Icon(icon, size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant), const SizedBox(width: 7), Flexible(child: Text(text, style: Theme.of(context).textTheme.bodySmall))])); }
class _CountButton extends StatelessWidget { const _CountButton({required this.count, required this.label, required this.onTap}); final int count; final String label; final VoidCallback onTap; @override Widget build(BuildContext context) => InkWell(onTap: onTap, child: Row(children: <Widget>[Text('$count', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(width: 5), Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))])); }

class ProfileSearchPage extends ConsumerStatefulWidget { const ProfileSearchPage({super.key}); @override ConsumerState<ProfileSearchPage> createState() => _ProfileSearchPageState(); }
class _ProfileSearchPageState extends ConsumerState<ProfileSearchPage> { final controller=TextEditingController(); Future<List<Map<String,dynamic>>>? results; @override void dispose(){controller.dispose();super.dispose();} @override Widget build(BuildContext context)=>Scaffold(appBar: AppBar(title: const Text('Find people')), body: Padding(padding: const EdgeInsets.all(16), child: Column(children: <Widget>[TextField(controller: controller, autofocus: true, decoration: InputDecoration(hintText: 'Search names or usernames', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: () { setState(() { results=ref.read(profileRepositoryProvider).searchProfiles(controller.text); }); }, icon: const Icon(Icons.arrow_forward))), onSubmitted: (_) => setState(() { results=ref.read(profileRepositoryProvider).searchProfiles(controller.text); })), const SizedBox(height: 12), Expanded(child: results == null ? const Center(child: Text('Search for people on Connectly.')) : FutureBuilder<List<Map<String,dynamic>>>(future: results, builder: (context,s) { if(s.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator()); if(s.hasError) return Center(child:Text(s.error.toString())); final rows=s.data??[]; return ListView.builder(itemCount:rows.length,itemBuilder:(context,i){final u=rows[i];return ListTile(leading:const ConnectlyAvatar(size:44),title:Text(u['display_name'] as String? ?? 'Connectly member'),subtitle:Text('@${u['username']??''}'),trailing: u['is_verified']==true?const Icon(Icons.verified,color:Color(0xFF2789E8)):null,onTap:()=>context.push('/profile/${u['id']}'));}); }))]))); }

class ModeratedUsersPage extends ConsumerStatefulWidget {
  const ModeratedUsersPage({super.key, required this.blocked});
  final bool blocked;
  @override
  ConsumerState<ModeratedUsersPage> createState() => _ModeratedUsersPageState();
}
class _ModeratedUsersPageState extends ConsumerState<ModeratedUsersPage> {
  late Future<List<Map<String,dynamic>>> items;
  @override void initState(){super.initState();items=ref.read(profileRepositoryProvider).getModeratedUsers(blocked:widget.blocked);}
  void refresh()=>setState(()=>items=ref.read(profileRepositoryProvider).getModeratedUsers(blocked:widget.blocked));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.blocked?'Blocked accounts':'Restricted accounts')),body:FutureBuilder<List<Map<String,dynamic>>>(future:items,builder:(context,s){if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());if(s.hasError)return Center(child:Text(s.error.toString()));final rows=s.data??[];if(rows.isEmpty)return Center(child:Text(widget.blocked?'You have not blocked anyone.':'You have not restricted anyone.'));return ListView.builder(itemCount:rows.length,itemBuilder:(context,i){final row=rows[i];final user=row['profiles'] as Map<String,dynamic>? ?? {};return ListTile(leading:const ConnectlyAvatar(size:44),title:Text(user['display_name'] as String? ?? 'Connectly member'),subtitle:Text('@${user['username']??''}'),trailing:TextButton(onPressed:()async{final repo=ref.read(profileRepositoryProvider);if(widget.blocked){await repo.setBlocked(user['id'] as String,false);}else{await repo.setRestricted(user['id'] as String,false);}refresh();},child:Text(widget.blocked?'Unblock':'Unrestrict')));});}));
}
