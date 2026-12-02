import '../../calls/data/call_platform_service.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../design_system/components/connectly_button.dart';
import '../data/device_session_repository.dart';
import '../data/privacy_security_repository.dart';
import '../../../core/security/security_rules.dart';

final privacySecurityRepositoryProvider = Provider<PrivacySecurityRepository>((ref) => PrivacySecurityRepository(Supabase.instance.client));
final deviceSessionRepositoryProvider = Provider<DeviceSessionRepository>((ref) => DeviceSessionRepository(Supabase.instance.client));

class PrivacySecurityPage extends ConsumerStatefulWidget {
  const PrivacySecurityPage({super.key});
  @override
  ConsumerState<PrivacySecurityPage> createState() => _PrivacySecurityPageState();
}

class _PrivacySecurityPageState extends ConsumerState<PrivacySecurityPage> {
  Map<String,dynamic> settings = {};
  bool privateProfile = false;
  bool loaded = false;
  bool busy = false;
  bool mfaBusy = false;
  List<dynamic> factors = [];
  String? enrollFactorId;
  String? enrollQr;
  String? enrollSecret;
  final code = TextEditingController();
  String? message;
  String? error;
  SupabaseClient get client => Supabase.instance.client;

  @override
  void initState() { super.initState(); unawaited(_load()); }
  @override
  void dispose() { code.dispose(); super.dispose(); }

  Future<void> _load() async {
    try {
      final repo = ref.read(privacySecurityRepositoryProvider);
      final values = await Future.wait<dynamic>([
        repo.loadPrivacySettings(),
        client.from('profiles').select('is_private').eq('id', client.auth.currentUser!.id).single(),
        client.auth.mfa.listFactors(),
      ]);
      if (!mounted) return;
      setState(() {
        settings = Map<String,dynamic>.from(values[0] as Map);
        privateProfile = (values[1] as Map)['is_private'] == true;
        factors = ((values[2] as dynamic).totp as List).where((factor) => factor.status.name == 'verified').toList();
        loaded = true;
      });
    } catch (e) { if (mounted) setState(() { error = _friendly(e); loaded = true; }); }
  }

  Future<void> _save(String key, dynamic value) async {
    final old = settings[key];
    setState(() { settings[key] = value; error = null; message = null; });
    try { await ref.read(privacySecurityRepositoryProvider).savePrivacySettings({key:value}); }
    catch (e) { if (mounted) setState(() { settings[key] = old; error = _friendly(e); }); }
  }

  Future<void> _setPrivate(bool value) async {
    final old = privateProfile;
    setState(() { privateProfile = value; error = null; });
    try { await ref.read(privacySecurityRepositoryProvider).setPrivateProfile(value); }
    catch (e) { if (mounted) setState(() { privateProfile = old; error = _friendly(e); }); }
  }

  Future<void> _enrollMfa() async {
    setState(() { mfaBusy = true; error = null; message = null; });
    try {
      final current = await client.auth.mfa.listFactors();
      final enrolledCount = current.totp.length;
      if (!ConnectlySecurityRules.canEnrollAnotherMfaFactor(enrolledCount)) {
        throw StateError('You have reached the authenticator limit. Remove an unused factor before adding another.');
      }
      final existingNames = current.totp
          .map((factor) => factor.friendlyName)
          .whereType<String>()
          .toSet();
      var nameIndex = 1;
      while (existingNames.contains('Connectly authenticator $nameIndex')) {
        nameIndex++;
      }
      final response = await client.auth.mfa.enroll(
        factorType: FactorType.totp,
        friendlyName: 'Connectly authenticator $nameIndex',
      );
      if (!mounted) return;
      setState(() {
        enrollFactorId = response.id;
        enrollQr = response.totp?.qrCode;
        enrollSecret = response.totp?.secret;
        code.clear();
      });
    } catch (e) { if (mounted) setState(() => error = _friendly(e)); }
    finally { if (mounted) setState(() => mfaBusy = false); }
  }

  Future<void> _verifyMfaEnrollment() async {
    final id = enrollFactorId;
    if (id == null || !ConnectlySecurityRules.isValidTotpCode(code.text)) {
      setState(() => error = 'Enter the six-digit code from your authenticator app.');
      return;
    }
    setState(() { mfaBusy = true; error = null; });
    try {
      final challenge = await client.auth.mfa.challenge(factorId: id);
      await client.auth.mfa.verify(factorId: id, challengeId: challenge.id, code: code.text.trim());
      if (!mounted) return;
      setState(() { enrollFactorId = null; enrollQr = null; enrollSecret = null; message = 'Two-factor authentication is enabled.'; });
      await _refreshFactors();
    } catch (e) { if (mounted) setState(() => error = _friendly(e)); }
    finally { if (mounted) setState(() => mfaBusy = false); }
  }

  Future<void> _refreshFactors() async {
    final result = await client.auth.mfa.listFactors();
    if (mounted) {
      setState(() => factors = result.totp.where((factor) => factor.status.name == 'verified').toList());
    }
  }

  Future<void> _cancelMfaEnrollment() async {
    final pendingId = enrollFactorId;
    setState(() { mfaBusy = true; error = null; });
    try {
      // Remove the unverified server-side factor too; hiding its QR code alone
      // would leave a stale pending enrollment behind.
      if (pendingId != null) await client.auth.mfa.unenroll(pendingId);
      await _refreshFactors();
      if (mounted) {
        setState(() {
          enrollFactorId = null;
          enrollQr = null;
          enrollSecret = null;
          code.clear();
          message = 'Authenticator setup cancelled.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    } finally {
      if (mounted) setState(() => mfaBusy = false);
    }
  }

  Future<void> _removeFactor(dynamic factor) async {
    if (!ConnectlySecurityRules.canRemoveVerifiedMfaFactor(factors.length)) {
      setState(() => error = 'This is your only verified authenticator. Add and verify a backup first, or use the separate Turn off MFA flow.');
      return;
    }
    final name = (factor.friendlyName as String?) ?? 'Authenticator';
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Remove this authenticator?'),
      content: Text('Remove "$name"? Your other verified authenticator will remain active, so you will not lose your second sign-in factor.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove authenticator')),
      ],
    ));
    if (accepted != true) return;
    setState(() { mfaBusy = true; error = null; message = null; });
    try {
      // Re-read server state immediately before removal so a stale screen from
      // another signed-in device cannot make the last-factor check out of date.
      final latest = await client.auth.mfa.listFactors();
      final latestVerified = latest.totp.where((item) => item.status.name == 'verified').toList();
      if (!ConnectlySecurityRules.canRemoveVerifiedMfaFactor(latestVerified.length)) {
        throw StateError('A verified backup is no longer available. Add and verify another authenticator before removing this one.');
      }
      final target = latestVerified.where((item) => item.id == factor.id).toList();
      if (target.isEmpty) throw StateError('That authenticator is no longer enrolled. Refresh and try again.');
      await client.auth.mfa.unenroll(target.first.id as String);
      await _refreshFactors();
      if (mounted) setState(() => message = 'Authenticator removed. Your remaining verified authenticator is still active.');
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    } finally {
      if (mounted) setState(() => mfaBusy = false);
    }
  }

  Future<void> _disableMfa() async {
    if (factors.isEmpty) return;
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Turn off two-factor authentication?'),
      content: const Text('This removes every verified authenticator and leaves your account protected by its primary sign-in method only. Do this only if you understand the security reduction. You must verify a current authenticator code first.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep MFA on')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
      ],
    ));
    if (accepted != true || !mounted) return;

    final codeController = TextEditingController();
    var selectedFactorId = factors.first.id as String;
    final otp = await showDialog<String>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('Confirm your identity'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (factors.length > 1) DropdownButtonFormField<String>(
            value: selectedFactorId,
            decoration: const InputDecoration(labelText: 'Authenticator'),
            items: factors.map((item) => DropdownMenuItem<String>(
              value: item.id as String,
              child: Text((item.friendlyName as String?) ?? 'Authenticator'),
            )).toList(),
            onChanged: (value) { if (value != null) setDialogState(() => selectedFactorId = value); },
          ),
          TextField(
            controller: codeController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'Current six-digit code'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ConnectlySecurityRules.isValidTotpCode(codeController.text) ? codeController.text.trim() : null),
            child: const Text('Verify and turn off'),
          ),
        ],
      ),
    ));
    codeController.dispose();
    if (otp == null || !mounted) return;

    setState(() { mfaBusy = true; error = null; message = null; });
    try {
      final challenge = await client.auth.mfa.challenge(factorId: selectedFactorId);
      await client.auth.mfa.verify(factorId: selectedFactorId, challengeId: challenge.id, code: otp);
      final latest = await client.auth.mfa.listFactors();
      final remaining = latest.totp.where((item) => item.status.name == 'verified').toList();
      // Remove the factor used for reauthentication last, preserving a valid
      // second factor for as long as possible during this explicit operation.
      final ordered = <dynamic>[
        ...remaining.where((item) => item.id != selectedFactorId),
        ...remaining.where((item) => item.id == selectedFactorId),
      ];
      for (final item in ordered) {
        await client.auth.mfa.unenroll(item.id as String);
      }
      await _refreshFactors();
      if (mounted) setState(() => message = 'Two-factor authentication is now off. You can turn it back on at any time.');
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
      // If the server rejects a removal part-way through, remaining factors stay enrolled.
      try { await _refreshFactors(); } catch (_) { /* Preserve the original error. */ }
    } finally {
      if (mounted) setState(() => mfaBusy = false);
    }
  }

  Future<void> _export() async {
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Export your Connectly data?'),
      content: const Text('The JSON file may contain private messages, Journal text and other personal records. The system share sheet will let you choose where to send it. Only share it with a destination you trust.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Continue'))],
    ));
    if (accepted != true) return;
    setState(() { busy = true; error = null; message = null; });
    try { await ref.read(privacySecurityRepositoryProvider).exportMyData(); if (mounted) setState(() => message = 'Your JSON data export has been prepared.'); }
    catch (e) { if (mounted) setState(() => error = _friendly(e)); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _deleteAccount() async {
    final confirmation = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Permanently delete your account?'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('This permanently deletes your Connectly account and cloud files owned by your account. You will be asked to verify an authenticator code immediately before deletion. This cannot be undone.'),
        const SizedBox(height: 14),
        TextField(controller: confirmation, decoration: const InputDecoration(labelText: 'Type DELETE MY CONNECTLY ACCOUNT')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx,confirmation.text.trim() == 'DELETE MY CONNECTLY ACCOUNT'), child: const Text('Continue'))],
    ));
    final phrase = confirmation.text.trim();
    confirmation.dispose();
    if (accepted != true) return;
    setState(() { busy = true; error = null; });
    try {
      final verifiedFactors = (await client.auth.mfa.listFactors()).totp.where((factor) => factor.status.name == 'verified').toList();
      if (verifiedFactors.isEmpty) throw StateError('Enable an authenticator in Two-factor authentication before deleting your account.');
      final factor = verifiedFactors.first;
      final challenge = await client.auth.mfa.challenge(factorId: factor.id);
      final codeController = TextEditingController();
      final codeAccepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Confirm account deletion'),
        content: TextField(controller: codeController, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Current authenticator code')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx,codeController.text.trim().length == 6), child: const Text('Verify'))],
      ));
      final otp = codeController.text.trim();
      codeController.dispose();
      if (codeAccepted != true) throw StateError('Account deletion was cancelled.');
      await client.auth.mfa.verify(factorId: factor.id, challengeId: challenge.id, code: otp);
      await CallPlatformService.instance.unregisterCurrentDevice();
      await ref.read(privacySecurityRepositoryProvider).deleteAccount(confirmation: phrase);
      await client.auth.signOut(scope: SignOutScope.local);
      if (mounted) context.go('/welcome');
    } catch (e) { if (mounted) setState(() => error = _friendly(e)); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return Scaffold(appBar: AppBar(title: const Text('Privacy & security')), body: const Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & security'), actions: [IconButton(tooltip:'My reports',onPressed:()=>context.push('/security/reports'),icon:const Icon(Icons.flag_outlined))]),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (message != null) _Notice(message!, success: true),
        if (error != null) _Notice(error!, success: false),
        _SectionTitle('Privacy controls', 'Choose how people can discover and contact you.'),
        SwitchListTile(contentPadding: EdgeInsets.zero,value: privateProfile,onChanged:_setPrivate,title:const Text('Private account'),subtitle:const Text('Approve new followers before they see follower-only content.')),
        SwitchListTile(contentPadding: EdgeInsets.zero,value: settings['show_activity_status']==true,onChanged:(v)=>_save('show_activity_status',v),title:const Text('Show activity status'),subtitle:const Text('Allow people you interact with to see when you are online.')),
        SwitchListTile(contentPadding: EdgeInsets.zero,value: settings['read_receipts_enabled']!=false,onChanged:(v)=>_save('read_receipts_enabled',v),title:const Text('Read receipts'),subtitle:const Text('Let other people see when you have read their direct messages.')),
        _ChoiceTile(title:'Who can message you?',value:settings['allow_messages_from'] as String? ?? 'anyone',values:const {'anyone':'Everyone','followers':'People you follow','nobody':'No one'},onChanged:(v)=>_save('allow_messages_from',v)),
        _ChoiceTile(title:'Who can mention you?',value:settings['allow_mentions_from'] as String? ?? 'anyone',values:const {'anyone':'Everyone','followers':'People you follow','nobody':'No one'},onChanged:(v)=>_save('allow_mentions_from',v)),
        _ChoiceTile(title:'Who can tag you?',value:settings['allow_tagging_from'] as String? ?? 'followers',values:const {'anyone':'Everyone','followers':'People you follow','nobody':'No one'},onChanged:(v)=>_save('allow_tagging_from',v)),
        const Divider(height:32),
        _SectionTitle('Account security', 'Protect your sign-in and review trusted devices.'),
        Card(child: Padding(padding: const EdgeInsets.all(14),child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[const Icon(Icons.verified_user_outlined),const SizedBox(width:10),Expanded(child:Text('Two-factor authentication',style:Theme.of(context).textTheme.titleMedium)),Chip(label:Text(factors.isEmpty?'Off':'On',style:const TextStyle(fontSize:12)),visualDensity:VisualDensity.compact)]),
          const SizedBox(height:6),
          if (enrollFactorId==null) ...[
            Text(factors.isEmpty ? 'Use an authenticator app that generates time-based one-time passwords (TOTP).' : 'Add a second authenticator as a backup sign-in factor.'),
            const SizedBox(height:10),
            ConnectlyButton(label:factors.isEmpty?'Set up authenticator':'Add backup authenticator',style:factors.isEmpty?ConnectlyButtonStyle.primary:ConnectlyButtonStyle.outline,isLoading:mfaBusy,onPressed:_enrollMfa),
          ],
          if (enrollFactorId!=null) ...[
            const Text('Scan this code with your authenticator app, or enter the setup key manually.'),
            if (enrollQr!=null) Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Center(child:Container(color:Colors.white,padding:const EdgeInsets.all(10),child:SizedBox(width:190,height:190,child:SvgPicture.string(enrollQr!))))),
            SelectableText(enrollSecret??'',style:Theme.of(context).textTheme.titleMedium),
            TextField(controller:code,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'Six-digit authenticator code')),
            ConnectlyButton(label:'Verify and enable',isLoading:mfaBusy,onPressed:_verifyMfaEnrollment),
            TextButton(onPressed:mfaBusy ? null : _cancelMfaEnrollment, child: const Text('Cancel setup')),
          ],
          for (var index = 0; index < factors.length; index++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(index == 0 ? Icons.key_outlined : Icons.vpn_key_outlined),
              title: Text((factors[index].friendlyName as String?) ?? 'Authenticator'),
              subtitle: const Text('Verified TOTP authenticator'),
              trailing: factors.length > 1
                  ? IconButton(
                      tooltip: 'Remove authenticator',
                      onPressed: mfaBusy ? null : () => _removeFactor(factors[index]),
                      icon: const Icon(Icons.delete_outline),
                    )
                  : const Chip(label: Text('Required')),
            ),
          if (factors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Keep a backup authenticator', style: TextStyle(fontWeight: FontWeight.w600)),
                SizedBox(height: 4),
                Text('Add a second authenticator on a different device or in a separate password manager. Verify it before removing or replacing your current authenticator.'),
              ]),
            ),
            const SizedBox(height: 8),
            Text('Recovery-code availability', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('Supabase hosted Auth does not currently enable recovery-code enrollment for Connectly end users. Connectly will not create homemade codes or store reusable recovery secrets. A second verified authenticator is the supported backup method.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: mfaBusy ? null : _disableMfa,
              icon: const Icon(Icons.shield_outlined),
              label: const Text('Turn off two-factor authentication'),
            ),
          ] else if (enrollFactorId == null) ...[
            Text('No verified authenticator is active. Set one up to enable two-factor protection.', style: Theme.of(context).textTheme.bodySmall),
          ],
        ]))),
        ListTile(leading:const Icon(Icons.devices_outlined),title:const Text('Devices and sessions'),subtitle:const Text('Review this device and other sign-in sessions.'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/security/devices')),
        ListTile(leading:const Icon(Icons.block_outlined),title:const Text('Blocked accounts'),subtitle:const Text('Review and unblock people you have blocked.'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/blocked-users')),
        ListTile(leading:const Icon(Icons.person_off_outlined),title:const Text('Restricted accounts'),subtitle:const Text('Manage accounts you have restricted.'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/restricted-users')),
        ListTile(leading:const Icon(Icons.admin_panel_settings_outlined),title:const Text('Moderator access and team'),subtitle:const Text('Owner bootstrap and trusted moderator provisioning.'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/moderation/team')),
        ListTile(leading:const Icon(Icons.lock_reset_outlined),title:const Text('Change password'),subtitle:const Text('Use the password recovery flow to set a new password.'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/forgot-password')),
        const Divider(height:32),
        _SectionTitle('Legal and community', 'Review how Connectly works, protects information and keeps the community safe.'),
        ListTile(leading: const Icon(Icons.privacy_tip_outlined), title: const Text('Privacy Policy'), onTap: () => context.push('/legal/privacy')),
        ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Terms of Service'), onTap: () => context.push('/legal/terms')),
        ListTile(leading: const Icon(Icons.people_alt_outlined), title: const Text('Community Guidelines'), onTap: () => context.push('/legal/community')),
        ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Moderation and Reporting Policy'), onTap: () => context.push('/legal/moderation')),
        ListTile(leading: const Icon(Icons.support_agent_outlined), title: const Text('Support and Contact'), onTap: () => context.push('/legal/support')),
        ListTile(leading: const Icon(Icons.dataset_outlined), title: const Text('Data Collection Disclosures'), onTap: () => context.push('/legal/disclosures')),
        ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Account Deletion Instructions'), onTap: () => context.push('/legal/deletion')),
        ListTile(leading: const Icon(Icons.article_outlined), title: const Text('Open-source Licenses'), onTap: () => context.push('/legal/licenses')),
        const Divider(height:32),
        _SectionTitle('Message security', 'Connectly protects your account and private conversations with secure transport and server-side access controls.'),
        Card(child: Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[const Icon(Icons.shield_outlined),const SizedBox(width:10),Expanded(child:Text('Secure standard messaging',style:Theme.of(context).textTheme.titleMedium)),const Chip(label:Text('Enabled'))]),
          const SizedBox(height:8),
          const Text('Messages travel over HTTPS/TLS and are protected by authenticated account access, private conversation membership rules and database row-level security. Connectly does not currently use end-to-end encryption. The service can process message content to provide messaging, moderation, search and account features.'),
        ]))),
        const Divider(height:32),
        _SectionTitle('Your data', 'Export your information or request account deletion.'),
        ConnectlyButton(label:'Export my data (JSON)',style:ConnectlyButtonStyle.outline,isLoading:busy,onPressed:_export),
        Text('The export includes account data and up to 5,000 records per supported content category. Binary media and attachment files are not bundled.',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:8),
        OutlinedButton.icon(onPressed:busy?null:()=>context.push('/security/reports'),icon:const Icon(Icons.flag_outlined),label:const Text('View my reports')),
        const SizedBox(height:8),
        TextButton.icon(onPressed:busy?null:_deleteAccount,icon:const Icon(Icons.delete_forever_outlined,color:Colors.red),label:const Text('Permanently delete account',style:TextStyle(color:Colors.red))),
        Text('Account deletion requires a recently verified MFA session. After server confirmation, the app purges this account’s local Journal database and encrypted attachment cache. Backup and legally retained audit copies may remain for limited periods.',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:20),
      ]),
    );
  }

  String _friendly(Object e) => e is PostgrestException ? e.message : e is AuthException ? e.message : e.toString();
}

class DeviceSessionsPage extends ConsumerStatefulWidget {
  const DeviceSessionsPage({super.key});
  @override ConsumerState<DeviceSessionsPage> createState()=>_DeviceSessionsPageState();
}
class _DeviceSessionsPageState extends ConsumerState<DeviceSessionsPage> {
  late Future<List<Map<String,dynamic>>> future;
  bool busy=false;
  String? error;
  @override void initState(){super.initState();future=_load();}
  Future<List<Map<String,dynamic>>> _load() async {final repo=ref.read(deviceSessionRepositoryProvider);await repo.registerCurrent();return repo.listDevices();}
  void refresh()=>setState(()=>future=_load());
  Future<void> _signOutOthers() async {setState(()=>busy=true);try{await ref.read(deviceSessionRepositoryProvider).signOutOtherDevices();if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Other refresh-token sessions have been revoked. Existing access tokens may remain valid until they expire.')));refresh();}}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Devices & sessions'),actions:[IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),body:FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(context,s){if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());if(s.hasError)return Center(child:Padding(padding:const EdgeInsets.all(20),child:Text('Could not load devices: ${s.error}')));final rows=s.data??[];final current=ref.read(deviceSessionRepositoryProvider).authSessionId;return ListView(padding:const EdgeInsets.all(16),children:[if(error!=null)_Notice(error!,success:false),const Text('Connectly records the session identifier from the signed-in token. It does not collect precise location or hardware serial numbers.'),const SizedBox(height:12),for(final row in rows)Card(child:ListTile(leading:Icon(_icon(row['platform'] as String?)),title:Text(row['device_name'] as String? ?? 'Device'),subtitle:Text('${row['platform']} · Last active ${_date(row['last_seen_at'])}\n${row['revoked_at']==null?'Session recorded':'Marked signed out'}'),isThreeLine:true,trailing:row['auth_session_id']==current?const Chip(label:Text('This device')):null)),const SizedBox(height:12),ConnectlyButton(label:'Sign out other devices',style:ConnectlyButtonStyle.outline,isLoading:busy,onPressed:busy?null:_signOutOthers),const SizedBox(height:8),Text('This uses Supabase refresh-token revocation for other sessions. Access tokens already issued to another device can continue working until their expiry.',style:Theme.of(context).textTheme.bodySmall)]); }));
  IconData _icon(String? p)=>switch(p){'android'=>Icons.phone_android,'ios'=>Icons.phone_iphone,'windows'=>Icons.desktop_windows,'macos'=>Icons.laptop_mac,'web'=>Icons.language,'linux'=>Icons.computer,_=>Icons.devices};
  String _date(Object? raw){final d=DateTime.tryParse(raw?.toString()??'')?.toLocal();return d==null?'unknown':d.toString().substring(0,16);}
}

class MfaChallengePage extends StatefulWidget {
  const MfaChallengePage({super.key});
  @override
  State<MfaChallengePage> createState() => _MfaChallengePageState();
}

class _MfaChallengePageState extends State<MfaChallengePage> {
  final code = TextEditingController();
  List<dynamic> factors = <dynamic>[];
  String? factorId;
  String? challengeId;
  String? error;
  bool busy = false;

  @override
  void initState() { super.initState(); unawaited(_start()); }
  @override
  void dispose() { code.dispose(); super.dispose(); }

  Future<void> _start() async {
    try {
      final listed = await Supabase.instance.client.auth.mfa.listFactors();
      factors = listed.totp.where((factor) => factor.status.name == 'verified').toList();
      if (factors.isEmpty) throw StateError('No verified authenticator is enrolled. Sign in again or contact support.');
      factorId = factors.first.id;
      await _issueChallenge();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> _issueChallenge() async {
    final selected = factorId;
    if (selected == null) return;
    try {
      final challenge = await Supabase.instance.client.auth.mfa.challenge(factorId: selected);
      if (mounted) setState(() { challengeId = challenge.id; code.clear(); error = null; });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> _verify() async {
    if (!ConnectlySecurityRules.isValidTotpCode(code.text)) { setState(() => error = 'Enter the six-digit code.'); return; }
    final selected = factorId;
    final challenge = challengeId;
    if (selected == null || challenge == null) return;
    setState(() { busy = true; error = null; });
    try {
      await Supabase.instance.client.auth.mfa.verify(factorId: selected, challengeId: challenge, code: code.text.trim());
      if (mounted) context.go('/splash');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth:440),
      child: Padding(padding:const EdgeInsets.all(24),child:Column(
        mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,
        children:[
          const Icon(Icons.security,size:52),
          const SizedBox(height:18),
          Text('Verify it’s you',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height:8),
          const Text('Enter a code from any verified authenticator to finish signing in. If your primary device is unavailable, choose your backup authenticator below.',textAlign:TextAlign.center),
          const SizedBox(height:22),
          if (factors.length > 1) DropdownButtonFormField<String>(
            value:factorId,
            decoration:const InputDecoration(labelText:'Choose authenticator'),
            items:factors.map((factor)=>DropdownMenuItem<String>(value:factor.id as String,child:Text((factor.friendlyName as String?)??'Authenticator'))).toList(),
            onChanged:(value) async { if(value!=null){setState(()=>factorId=value);await _issueChallenge();} },
          ),
          TextField(controller:code,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'Authenticator code',prefixIcon:Icon(Icons.pin_outlined))),
          if(error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          const SizedBox(height:12),
          ConnectlyButton(label:'Verify and continue',expand:true,isLoading:busy,onPressed:challengeId==null||busy?null:_verify),
          TextButton(onPressed:_issueChallenge,child:const Text('Get a fresh challenge')),
          const SizedBox(height: 8),
          const Text('Lost access to every authenticator? Password reset does not bypass MFA. Sign out and contact Connectly support through its verified support channel so account ownership can be reviewed. Never send anyone your authenticator setup key or one-time codes.', textAlign: TextAlign.center),
          TextButton(onPressed:()async{await CallPlatformService.instance.unregisterCurrentDevice();await Supabase.instance.client.auth.signOut(scope:SignOutScope.local);if(context.mounted)context.go('/welcome');},child:const Text('Sign out')),
        ],
      )),
    ))),
  );
}

class MyReportsPage extends ConsumerStatefulWidget {
  const MyReportsPage({super.key});
  @override
  ConsumerState<MyReportsPage> createState() => _MyReportsPageState();
}

class _MyReportsPageState extends ConsumerState<MyReportsPage> {
  late Future<List<dynamic>> future;
  @override
  void initState() { super.initState(); future = _load(); }
  Future<List<dynamic>> _load() async {
    List<Map<String,dynamic>> reports = [];
    try { reports = await ref.read(privacySecurityRepositoryProvider).myReports(); } catch (_) { /* A full account restriction intentionally hides ordinary report tables. */ }
    final actions = await ref.read(privacySecurityRepositoryProvider).myModerationActions();
    return [reports, actions];
  }
  void refresh() => setState(() => future = _load());

  Future<void> _appeal(Map<String,dynamic> action) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Appeal moderation decision'),
      content: TextField(controller: controller, minLines: 3, maxLines: 6, maxLength: 3000, decoration: const InputDecoration(hintText: 'Explain why this decision should be reviewed (20–3000 characters).')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Submit appeal'))],
    ));
    controller.dispose();
    if (reason == null) return;
    if (reason.length < 20) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please provide at least 20 characters.'))); return; }
    try { await ref.read(privacySecurityRepositoryProvider).submitAppeal(action['id'] as String, reason); refresh(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Appeal submitted for independent review.'))); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My reports & decisions'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context,s) {
      if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (s.hasError) return Center(child: Text(s.error.toString()));
      final reports = (s.data?[0] as List<Map<String,dynamic>>?) ?? [];
      final actions = (s.data?[1] as List<Map<String,dynamic>>?) ?? [];
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('Moderation decisions', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (actions.isEmpty) const Text('There are no moderation decisions on this account.'),
        ...actions.map((a) {
          final actionLabel = (a['action'] ?? 'Decision').toString().replaceAll('_',' ');
          final appealStatus = (a['appeal_status'] ?? 'Not appealed').toString();
          final appealDecision = a['appeal_decision']?.toString();
          final decisionReason = (a['appeal_decision_reason'] ?? '').toString();
          final details = '${a['reason'] ?? ''}\n${a['created_at'] ?? ''} · $appealStatus${appealDecision == null ? '' : ' · $appealDecision'}${decisionReason.isEmpty ? '' : '\n$decisionReason'}';
          return Card(child: ListTile(
            leading: const Icon(Icons.gavel_outlined), title: Text(actionLabel),
            subtitle: Text(details), isThreeLine: true,
            trailing: a['appeal_status'] == null ? TextButton(onPressed: () => _appeal(a), child: const Text('Appeal')) : const Icon(Icons.check_circle_outline),
          ));
        }),
        const SizedBox(height: 20),
        Text('Reports you submitted', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (reports.isEmpty) const Text('You have not submitted any reports.'),
        ...reports.map((row) {
          final reportLabel = row['report_type'] == 'user' ? 'Account' : (row['content_type'] ?? 'Content').toString();
          return ListTile(leading: const Icon(Icons.flag_outlined), title: Text('$reportLabel · ${row['reason']}'), subtitle: Text('${row['status']} · ${row['created_at']}'));
        }),
      ]);
    }),
  );
}

class ModerationQueuePage extends ConsumerStatefulWidget {
  const ModerationQueuePage({super.key});
  @override
  ConsumerState<ModerationQueuePage> createState() => _ModerationQueuePageState();
}

class _ModerationQueuePageState extends ConsumerState<ModerationQueuePage> {
  late Future<List<Map<String,dynamic>>> future;
  @override
  void initState() {
    super.initState();
    future = ref.read(privacySecurityRepositoryProvider).moderationQueue();
  }

  void refresh() => setState(() => future = ref.read(privacySecurityRepositoryProvider).moderationQueue());

  List<PopupMenuEntry<String>> _actionsFor(Map<String,dynamic> report) {
    final type = report['report_type'] as String? ?? 'content';
    final contentType = report['content_type'] as String?;
    final hasTarget = report['reported_user_id'] != null || type == 'moment';
    final canRemove = type == 'moment' || type == 'community' ||
        (type == 'content' && {'post','moment','story','group_message','community_message'}.contains(contentType));
    return <PopupMenuEntry<String>>[
      const PopupMenuItem(value:'reviewed',child:Text('Mark reviewed')),
      const PopupMenuItem(value:'warned',child:Text('Warn')),
      if (canRemove) const PopupMenuItem(value:'content_removed',child:Text('Remove content')),
      if (hasTarget) ...[
        const PopupMenuItem(value:'user_suspended',child:Text('Suspend account for 24h (blocks sign-in)')),
        const PopupMenuItem(value:'user_banned',child:Text('Permanently ban account (blocks sign-in)')),
        const PopupMenuItem(value:'user_restored',child:Text('Restore account access (unban sign-in)')),
      ],
      const PopupMenuItem(value:'dismissed',child:Text('Dismiss')),
    ];
  }

  Future<void> _performModeration(Map<String,dynamic> report, String action) async {
    var reason = '';
    if (['warned','content_removed','user_suspended','user_banned','user_restored'].contains(action)) {
      final controller = TextEditingController();
      final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
        title: Text(action.replaceAll('_',' ')),
        content: TextField(controller: controller, minLines: 2, maxLines: 5, maxLength: 2000, decoration: const InputDecoration(labelText: 'Reason / moderator notes')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Continue'))],
      ));
      controller.dispose();
      if (value == null) return;
      if (value.length < 10) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Provide a reason of at least 10 characters.'))); return; }
      reason = value;
    }
    try {
      await ref.read(privacySecurityRepositoryProvider).moderate(
        reportType: report['report_type'] as String,
        reportId: report['id'] as String,
        action: action,
        reason: reason,
      );
      refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Moderation action recorded.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Moderation queue'), actions:[IconButton(tooltip:'Appeals',onPressed:()=>context.push('/moderation/appeals'),icon:const Icon(Icons.policy_outlined)),IconButton(tooltip:'Moderator team',onPressed:()=>context.push('/moderation/team'),icon:const Icon(Icons.admin_panel_settings_outlined)),IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),
    body: FutureBuilder<List<Map<String,dynamic>>>(
      future: future,
      builder: (context,snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child:CircularProgressIndicator());
        if (snapshot.hasError) return const Center(child:Text('Platform moderator access is required.'));
        final rows = snapshot.data ?? <Map<String,dynamic>>[];
        if (rows.isEmpty) return const Center(child:Text('No open platform reports.'));
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context,index) {
            final report = rows[index];
            final details = report['details'] as String? ?? '';
            final targetType = report['content_type'] ?? (report['report_type'] == 'user' ? 'Account' : report['report_type']);
            return Card(child:ListTile(
              title:Text('${report['report_type']} · ${report['reason']}'),
              subtitle:Text(details.isEmpty ? '$targetType · ${report['created_at']}' : '$details\n$targetType · ${report['created_at']}'),
              isThreeLine:true,
              trailing:PopupMenuButton<String>(
                onSelected:(action) async {
                  await _performModeration(report, action);
                },
                itemBuilder: (_) => _actionsFor(report),
              ),
            ));
          },
        );
      },
    ),
  );
}

class ModerationAppealsPage extends ConsumerStatefulWidget {
  const ModerationAppealsPage({super.key});
  @override
  ConsumerState<ModerationAppealsPage> createState() => _ModerationAppealsPageState();
}
class _ModerationAppealsPageState extends ConsumerState<ModerationAppealsPage> {
  late Future<List<Map<String,dynamic>>> future;
  @override void initState(){super.initState();future=ref.read(privacySecurityRepositoryProvider).appealsQueue();}
  void refresh()=>setState(()=>future=ref.read(privacySecurityRepositoryProvider).appealsQueue());
  Future<void> claim(Map<String,dynamic> appeal) async {
    try { await ref.read(privacySecurityRepositoryProvider).claimAppeal(appeal['id'] as String); refresh(); if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Appeal assigned to you.'))); }
    catch(e) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString()))); }
  }
  Future<void> review(Map<String,dynamic> appeal,String decision) async {
    final reason=TextEditingController();
    final value=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:Text('Appeal: $decision'),content:TextField(controller:reason,minLines:2,maxLines:5,maxLength:3000,decoration:const InputDecoration(labelText:'Decision reasoning')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,reason.text.trim()),child:const Text('Confirm decision'))]));
    reason.dispose();if(value==null)return;
    if(value.trim().length<10){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a decision reason of at least 10 characters.')));return;}
    try{await ref.read(privacySecurityRepositoryProvider).reviewAppeal(appealId:appeal['id'] as String,decision:decision,reason:value);refresh();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Appeal decision recorded.')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Appeals review'),actions:[IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),body:FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(context,s){if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());if(s.hasError)return Center(child:Text(s.error.toString()));final rows=s.data??[];if(rows.isEmpty)return const Center(child:Text('No pending appeals.'));final myId=Supabase.instance.client.auth.currentUser?.id;return ListView.builder(itemCount:rows.length,itemBuilder:(context,i){final a=rows[i];final action=(a['moderation_actions'] as Map<String,dynamic>?) ?? <String,dynamic>{};final actionLabel=(action['action']??'Moderation decision').toString();final claimed=a['status']=='in_review';final mine=claimed&&a['reviewer_id']==myId;return Card(child:ListTile(title:Text('Appeal · $actionLabel'),subtitle:Text('${a['reason']}\nSubmitted ${a['created_at']}\n${claimed?(mine?'Assigned to you':'Assigned to another reviewer'):'Awaiting reviewer'}'),isThreeLine:true,trailing:claimed?(mine?PopupMenuButton<String>(onSelected:(v)=>review(a,v),itemBuilder:(_)=>const [PopupMenuItem(value:'upheld',child:Text('Uphold decision')),PopupMenuItem(value:'overturned',child:Text('Overturn decision')),PopupMenuItem(value:'dismissed',child:Text('Dismiss appeal'))]):const Icon(Icons.lock_outline)):TextButton(onPressed:()=>claim(a),child:const Text('Claim'))));});}));
}

class ModeratorTeamPage extends ConsumerStatefulWidget {
  const ModeratorTeamPage({super.key});
  @override ConsumerState<ModeratorTeamPage> createState()=>_ModeratorTeamPageState();
}
class _ModeratorTeamPageState extends ConsumerState<ModeratorTeamPage> {
  final token=TextEditingController(); final username=TextEditingController();
  bool loading=true,admin=false,busy=false; String role='moderator'; String? message,error; List<Map<String,dynamic>> roster=[];
  @override void initState(){super.initState();_check();}
  @override void dispose(){token.dispose();username.dispose();super.dispose();}
  Future<void> _check() async {try{final value=await Supabase.instance.client.rpc('connectly_is_platform_admin');if(mounted)setState(()=>admin=value==true);if(value==true){final rows=await ref.read(privacySecurityRepositoryProvider).platformModerators();if(mounted)setState(()=>roster=rows);}}catch(_){}if(mounted)setState(()=>loading=false);}
  Future<void> _claim() async {setState(()=>busy=true);try{await ref.read(privacySecurityRepositoryProvider).claimPlatformOwner(token.text);token.clear();await _check();if(mounted)setState(()=>message='Platform owner access has been provisioned for this signed-in account.');}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> _add() async {setState(()=>busy=true);try{await ref.read(privacySecurityRepositoryProvider).provisionModerator(username:username.text,role:role);username.clear();if(mounted)setState(()=>message='Moderator role updated.');await _check();}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> _revoke(String name) async {final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Revoke moderator access?'),content:Text('This will deactivate moderator access for @$name.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Revoke access'))]));if(ok!=true)return;setState(()=>busy=true);try{await ref.read(privacySecurityRepositoryProvider).revokeModerator(name);await _check();if(mounted)setState(()=>message='Moderator access revoked.');}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Trusted moderator provisioning')),body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
    Text('Initial owner setup',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:8),const Text('The first platform owner must claim this project using the one-time bootstrap token supplied to the project owner. Only the first successful claim is accepted.'),const SizedBox(height:8),TextField(controller:token,obscureText:true,decoration:const InputDecoration(labelText:'One-time owner bootstrap token')),const SizedBox(height:8),FilledButton(onPressed:busy?null:_claim,child:const Text('Claim platform owner')),
    if(admin)...[const Divider(height:32),Text('Add trusted moderator',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:8),const Text('Use the exact Connectly username of an existing verified team member. Assign the least privilege needed.'),TextField(controller:username,decoration:const InputDecoration(labelText:'Connectly username',prefixText:'@')),DropdownButtonFormField<String>(value:role,decoration:const InputDecoration(labelText:'Role'),items:const [DropdownMenuItem(value:'moderator',child:Text('Moderator')),DropdownMenuItem(value:'appeals_reviewer',child:Text('Appeals reviewer')),DropdownMenuItem(value:'lead_moderator',child:Text('Lead moderator'))],onChanged:(v)=>setState(()=>role=v??'moderator')),const SizedBox(height:10),FilledButton(onPressed:busy?null:_add,child:const Text('Grant moderator role')),const Divider(height:30),Text('Current moderator roster',style:Theme.of(context).textTheme.titleMedium),...roster.map((m){final name=(m['username']??m['user_id']).toString();return ListTile(title:Text('@$name'),subtitle:Text('${m['role']} · ${m['active']==true?'Active':'Inactive'}'),trailing:m['role']=='owner'||m['active']!=true?null:IconButton(tooltip:'Revoke access',onPressed:busy?null:()=>_revoke(name),icon:const Icon(Icons.person_remove_outlined)));})],
    if(!admin)const Padding(padding:EdgeInsets.only(top:18),child:Text('Moderator management becomes available after the first owner is provisioned.')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:const TextStyle(color:Colors.green))),if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
  ]));
}

Future<void> showUserReportDialog(BuildContext context, String targetUserId) async {
  final client=Supabase.instance.client;
  final details=TextEditingController();
  String reason='spam';
  await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Report account'),content:Column(mainAxisSize:MainAxisSize.min,children:[DropdownButtonFormField<String>(value:reason,items:const['spam','harassment','impersonation','hate','violence','sexual_content','scam','underage_safety','other'].map((v)=>DropdownMenuItem(value:v,child:Text(v.replaceAll('_',' ')))).toList(),onChanged:(v)=>reason=v??'spam'),TextField(controller:details,maxLength:2000,minLines:2,maxLines:5,decoration:const InputDecoration(labelText:'Additional details (optional)'))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{try{await PrivacySecurityRepository(client).reportUser(targetUserId,reason,details.text);if(ctx.mounted)Navigator.pop(ctx);if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Report submitted. Thank you.')));}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}},child:const Text('Submit report'))]));
  details.dispose();
}

Future<void> showContentReportDialog(BuildContext context,{required String contentType,required String contentId,String? reportedUserId}) async {
  final details=TextEditingController();
  String reason='spam';
  await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text('Report $contentType'),content:Column(mainAxisSize:MainAxisSize.min,children:[DropdownButtonFormField<String>(value:reason,items:const['spam','harassment','hate','violence','sexual_content','scam','misinformation','copyright','privacy_violation','other'].map((v)=>DropdownMenuItem(value:v,child:Text(v.replaceAll('_',' ')))).toList(),onChanged:(v)=>reason=v??'spam'),TextField(controller:details,maxLength:2000,minLines:2,maxLines:5,decoration:const InputDecoration(labelText:'What is wrong with this content?'))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{try{await PrivacySecurityRepository(Supabase.instance.client).reportContent(contentType:contentType,contentId:contentId,reportedUserId:reportedUserId,reason:reason,details:details.text);if(ctx.mounted)Navigator.pop(ctx);if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Report submitted. Thank you.')));}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}},child:const Text('Submit report'))]));
  details.dispose();
}

class _ChoiceTile extends StatelessWidget {const _ChoiceTile({required this.title,required this.value,required this.values,required this.onChanged});final String title,value;final Map<String,String> values;final ValueChanged<String> onChanged;@override Widget build(BuildContext context)=>ListTile(contentPadding:EdgeInsets.zero,title:Text(title),trailing:DropdownButton<String>(value:values.containsKey(value)?value:values.keys.first,items:values.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:(v){if(v!=null)onChanged(v);}));}
class _SectionTitle extends StatelessWidget {const _SectionTitle(this.title,this.subtitle);final String title,subtitle;@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(top:12,bottom:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:3),Text(subtitle,style:Theme.of(context).textTheme.bodySmall)]));}
class _Notice extends StatelessWidget {const _Notice(this.text,{required this.success});final String text;final bool success;@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:(success?Colors.green:Theme.of(context).colorScheme.error).withValues(alpha:.10),borderRadius:BorderRadius.circular(12)),child:Text(text,style:TextStyle(color:success?Colors.green:Theme.of(context).colorScheme.error)));}
