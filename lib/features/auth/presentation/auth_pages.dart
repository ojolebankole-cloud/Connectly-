import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../journal/data/journal_offline_identity.dart';
import '../../../design_system/components/connectly_button.dart';
import '../../../design_system/components/connectly_mark.dart';
import '../../../design_system/components/connectly_text_field.dart';
import '../../../design_system/components/glass_surface.dart';
import '../../../design_system/tokens/app_tokens.dart';
import '../data/auth_repository.dart';
import '../../security/data/device_session_repository.dart';
import '../../../core/config/app_environment.dart';
import 'turnstile_challenge.dart';

class AuthPageFrame extends StatelessWidget {
  const AuthPageFrame({super.key, required this.title, required this.subtitle, required this.child, this.showBack = true});
  final String title;
  final String subtitle;
  final Widget child;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= AppTokens.compactBreakpoint;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: wide ? 32 : 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (showBack)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: 'Go back',
                        onPressed: () => context.canPop() ? context.pop() : context.go('/welcome'),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    )
                  else
                    const SizedBox(height: 12),
                  const SizedBox(height: 12),
                  const Center(child: ConnectlyMark(size: 58)),
                  const SizedBox(height: 20),
                  Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(subtitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 28),
                  GlassSurface(padding: const EdgeInsets.all(22), blur: AppTokens.blurSubtle, child: child),
                  const SizedBox(height: 20),
                  Text('Connectly · One Platform. Endless Possibilities.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SplashPage extends StatefulWidget {
  const SplashPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_continue());
  }

  Future<void> _continue() async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (!mounted) return;
    if (widget.repository.currentSession == null) {
      context.go(JournalOfflineIdentity.cachedUserId == null ? '/welcome' : '/journal');
      return;
    }
    try {
      final restriction = await Supabase.instance.client.rpc('connectly_get_account_restriction').timeout(const Duration(seconds: 10));
      if (restriction is Map && restriction['restricted'] == true) {
        if (mounted) context.go('/account-restricted');
        return;
      }
      try { await DeviceSessionRepository(Supabase.instance.client).registerCurrent().timeout(const Duration(seconds: 8)); } catch (_) { /* Device inventory must never block sign-in. */ }
      final aal = await Supabase.instance.client.auth.mfa.getAuthenticatorAssuranceLevel().timeout(const Duration(seconds: 8));
      final currentLevel = aal.currentLevel?.name ?? 'aal1';
      final nextLevel = aal.nextLevel?.name ?? currentLevel;
      if (currentLevel != 'aal2' && nextLevel == 'aal2') {
        if (mounted) context.go('/mfa-challenge');
        return;
      }
      final Map<String, dynamic>? profile = await widget.repository.loadMyProfile().timeout(const Duration(seconds: 12));
      if (!mounted) return;
      if (profile == null || profile['username'] == null) {
        context.go('/username');
      } else if (profile['is_onboarded'] != true) {
        context.go('/profile-setup');
      } else {
        context.go('/home');
      }
    } catch (error) {
      if (!mounted) return;
      if (JournalOfflineIdentity.cachedUserId != null) {
        context.go('/journal');
      } else {
        setState(() => _problem = _friendlyError(error));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
      const ConnectlyMark(size: 76),
      const SizedBox(height: 20),
      Text('Connectly', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 12),
      if (_problem == null) const CircularProgressIndicator() else ...<Widget>[
        Padding(padding: const EdgeInsets.symmetric(horizontal: 28), child: Text(_problem!, textAlign: TextAlign.center)),
        const SizedBox(height: 12),
        ConnectlyButton(label: 'Try again', onPressed: () { setState(() => _problem = null); unawaited(_continue()); }),
        TextButton(onPressed: () async { await widget.repository.signOutThisDevice(); if (context.mounted) context.go('/welcome'); }, child: const Text('Sign out')),
      ],
    ])),
  );
}

class AccountRestrictedPage extends StatelessWidget {
  const AccountRestrictedPage({super.key, this.details = const <String, dynamic>{}});
  final Map<String, dynamic> details;
  @override
  Widget build(BuildContext context) {
    final type = details['type']?.toString() ?? 'restricted';
    final reason = details['reason']?.toString() ?? '';
    final expires = details['expires_at']?.toString();
    return AuthPageFrame(title: type == 'banned' ? 'Account access suspended' : 'Account temporarily restricted', subtitle: 'Connectly has applied an account-level moderation restriction.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
      const Icon(Icons.gpp_bad_outlined, size: 52),
      if (reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(reason)),
      if (expires != null && expires.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Restriction expiry: $expires')),
      const SizedBox(height: 16),
      const Text('If this signed-in session is still active, you can submit an appeal for independent review. A public appeal intake for accounts that have already been signed out is not configured yet.'),
      if (Supabase.instance.client.auth.currentUser != null) TextButton.icon(onPressed: () => context.go('/security/reports'), icon: const Icon(Icons.policy_outlined), label: const Text('View decisions and submit an appeal')), 
      const SizedBox(height: 16),
      ConnectlyButton(label: 'Sign out', expand: true, onPressed: () async { await Supabase.instance.client.auth.signOut(scope: SignOutScope.local); if (context.mounted) context.go('/welcome'); }),
    ]));
  }
}

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});
  @override
  Widget build(BuildContext context) => AuthPageFrame(
    title: 'A place for what connects us.',
    subtitle: 'Share the moments, conversations and experiences that matter.',
    showBack: false,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
      const _WelcomeArtwork(),
      const SizedBox(height: 22),
      ConnectlyButton(label: 'Create your account', icon: Icons.person_add_alt_1_rounded, expand: true, onPressed: () => context.go('/register')),
      const SizedBox(height: 10),
      ConnectlyButton(label: 'I already have an account', style: ConnectlyButtonStyle.outline, expand: true, onPressed: () => context.go('/login')),
      const SizedBox(height: 8),
      TextButton(onPressed: () => context.go('/onboarding'), child: const Text('Discover Connectly')),
    ]),
  );
}

class _WelcomeArtwork extends StatelessWidget {
  const _WelcomeArtwork();
  @override
  Widget build(BuildContext context) => Container(
    height: 178,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: <Color>[Theme.of(context).colorScheme.primary.withValues(alpha: .22), AppTokens.accent.withValues(alpha: .22), Theme.of(context).colorScheme.secondary.withValues(alpha: .16)]),
    ),
    child: Stack(alignment: Alignment.center, children: <Widget>[
      Positioned(left: 22, top: 24, child: _BubbleIcon(icon: Icons.photo_camera_back_rounded, color: Theme.of(context).colorScheme.primary)),
      Positioned(right: 24, top: 30, child: _BubbleIcon(icon: Icons.forum_rounded, color: AppTokens.accent)),
      Positioned(left: 46, bottom: 22, child: _BubbleIcon(icon: Icons.music_note_rounded, color: Theme.of(context).colorScheme.secondary)),
      Positioned(right: 50, bottom: 18, child: _BubbleIcon(icon: Icons.auto_awesome_rounded, color: Theme.of(context).colorScheme.primary)),
      const ConnectlyMark(size: 72),
    ]),
  );
}

class _BubbleIcon extends StatelessWidget {
  const _BubbleIcon({required this.icon, required this.color});
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(width: 48, height: 48, decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: color));
}

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final PageController _controller = PageController();
  int _index = 0;
  final List<(IconData, String, String)> _slides = <(IconData, String, String)>[
    (Icons.people_alt_rounded, 'Stay connected', 'Find your people and keep meaningful conversations close.'),
    (Icons.play_circle_outline_rounded, 'Share your moments', 'Tell your story through photos, videos and everyday discoveries.'),
    (Icons.auto_awesome_rounded, 'Explore more together', 'Create, discover and make room for the things you love.'),
  ];
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AuthPageFrame(
    title: 'Welcome to Connectly',
    subtitle: 'A little look at what you can do here.',
    child: Column(children: <Widget>[
      SizedBox(height: 250, child: PageView.builder(controller: _controller, itemCount: _slides.length, onPageChanged: (int value) => setState(() => _index = value), itemBuilder: (BuildContext context, int index) {
        final (IconData icon, String title, String description) = _slides[index];
        return Column(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
          Container(width: 88, height: 88, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(32)), child: Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 16), Text(title, style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 8), Text(description, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
        ]);
      })),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: List<Widget>.generate(_slides.length, (int i) => AnimatedContainer(duration: AppTokens.motionStandard, margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _index ? 22 : 7, height: 7, decoration: BoxDecoration(color: i == _index ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor, borderRadius: BorderRadius.circular(8))))),
      const SizedBox(height: 24),
      ConnectlyButton(label: _index == _slides.length - 1 ? 'Get started' : 'Continue', expand: true, onPressed: () { if (_index < _slides.length - 1) { _controller.nextPage(duration: AppTokens.motionStandard, curve: Curves.easeOut); } else { context.go('/register'); } }),
      TextButton(onPressed: () => context.go('/welcome'), child: const Text('Skip')),
    ]),
  );
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _captchaToken;
  int _captchaGeneration = 0;
  @override
  void dispose() { _name.dispose(); _email.dispose(); _password.dispose(); _confirm.dispose(); super.dispose(); }
  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() { _busy = true; _error = null; });
    try {
      final AuthResponse response = await widget.repository.signUp(email: _email.text, password: _password.text, displayName: _name.text, captchaToken: AppEnvironment.turnstileEnabled ? _captchaToken : null);
      if (!mounted) return;
      if (response.session != null) { context.go('/splash'); } else { context.go('/verify-email', extra: _email.text.trim()); }
    } catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() { _busy = false; _captchaToken = null; _captchaGeneration++; }); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Create your account', subtitle: 'Join Connectly and make it yours.', child: Form(key: _form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    ConnectlyTextField(label: 'Your name', controller: _name, prefixIcon: Icons.person_outline_rounded, textInputAction: TextInputAction.next, validator: (String? v) { final String value = (v ?? '').trim(); if (value.length < 2) return 'Enter at least 2 characters.'; if (value.length > 40) return 'Use 40 characters or fewer.'; return null; }),
    const SizedBox(height: 14),
    ConnectlyTextField(label: 'Email address', controller: _email, prefixIcon: Icons.mail_outline_rounded, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, validator: _emailValidator),
    const SizedBox(height: 14),
    ConnectlyTextField(label: 'Password', controller: _password, prefixIcon: Icons.lock_outline_rounded, obscureText: true, textInputAction: TextInputAction.next, validator: (String? v) => (v == null || v.length < 8) ? 'Use at least 8 characters.' : null),
    const SizedBox(height: 14),
    ConnectlyTextField(label: 'Confirm password', controller: _confirm, prefixIcon: Icons.lock_reset_rounded, obscureText: true, validator: (String? v) => v != _password.text ? 'Passwords do not match.' : null),
    const SizedBox(height: 12),
    if (AppEnvironment.turnstileEnabled) ...<Widget>[
      Text('Security verification', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      TurnstileChallenge(key: ValueKey(_captchaGeneration), onToken: (token) { if (mounted) setState(() => _captchaToken = token); }),
    ],
    if (_error != null) _ErrorText(_error!),
    const SizedBox(height: 12),
    ConnectlyButton(label: 'Create account', expand: true, isLoading: _busy, onPressed: _busy || (AppEnvironment.turnstileEnabled && (_captchaToken == null || _captchaToken!.isEmpty)) ? null : _submit),
    const SizedBox(height: 10),
    TextButton(onPressed: () => context.go('/login'), child: const Text('Already have an account? Sign in')),
  ])));
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() { _email.dispose(); _password.dispose(); super.dispose(); }
  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.signIn(email: _email.text, password: _password.text); if (mounted) context.go('/splash'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Welcome back', subtitle: 'Sign in to continue where you left off.', child: Form(key: _form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    ConnectlyTextField(label: 'Email address', controller: _email, prefixIcon: Icons.mail_outline_rounded, keyboardType: TextInputType.emailAddress, validator: _emailValidator),
    const SizedBox(height: 14),
    ConnectlyTextField(label: 'Password', controller: _password, prefixIcon: Icons.lock_outline_rounded, obscureText: true, validator: (String? v) => (v == null || v.isEmpty) ? 'Enter your password.' : null),
    Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => context.go('/forgot-password'), child: const Text('Forgot password?'))),
    if (_error != null) _ErrorText(_error!),
    ConnectlyButton(label: 'Sign in', expand: true, isLoading: _busy, onPressed: _submit),
    const SizedBox(height: 10),
    TextButton(onPressed: () => context.go('/register'), child: const Text('New to Connectly? Create an account')),
  ])));
}

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.repository, this.email = ''});
  final AuthRepository repository;
  final String email;
  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  late final TextEditingController _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  bool _busy = false;
  String? _message;
  String? _error;
  @override
  void dispose() { _email.dispose(); _code.dispose(); super.dispose(); }
  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() { _busy = true; _error = null; _message = null; });
    try { await action(); if (mounted) setState(() => _message = success); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _verify() async {
    final String? invalidEmail = _emailValidator(_email.text);
    if (invalidEmail != null) { setState(() => _error = invalidEmail); return; }
    if (_code.text.trim().length < 6) { setState(() => _error = 'Enter the verification code from your email.'); return; }
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.verifySignupCode(email: _email.text, token: _code.text); if (mounted) context.go('/splash'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Verify your email', subtitle: 'Confirm your email address to secure your Connectly account.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    Icon(Icons.mark_email_read_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
    const SizedBox(height: 14),
    ConnectlyTextField(label: 'Email address', controller: _email, keyboardType: TextInputType.emailAddress, prefixIcon: Icons.mail_outline_rounded, validator: _emailValidator),
    const SizedBox(height: 12),
    ConnectlyTextField(label: '6-digit code (if your email template sends one)', controller: _code, keyboardType: TextInputType.number, prefixIcon: Icons.pin_outlined),
    const SizedBox(height: 8),
    Text('If the confirmation email contains a button or link, open it on this device. Connectly will receive the secure callback automatically.', style: Theme.of(context).textTheme.bodySmall),
    if (_message != null) _SuccessText(_message!),
    if (_error != null) _ErrorText(_error!),
    const SizedBox(height: 12),
    ConnectlyButton(label: 'Verify code', expand: true, isLoading: _busy, onPressed: _verify),
    ConnectlyButton(label: 'Resend confirmation email', style: ConnectlyButtonStyle.outline, expand: true, onPressed: _busy ? null : () => _run(() => widget.repository.resendSignupEmail(_email.text), 'A new confirmation email has been requested.')),
    TextButton(onPressed: () => context.go('/login'), child: const Text('Back to sign in')),
  ]));
}

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _email = TextEditingController();
  bool _busy = false;
  String? _message;
  String? _error;
  @override
  void dispose() { _email.dispose(); super.dispose(); }
  Future<void> _submit() async {
    final String? invalid = _emailValidator(_email.text);
    if (invalid != null) { setState(() => _error = invalid); return; }
    setState(() { _busy = true; _error = null; _message = null; });
    try { await widget.repository.sendPasswordRecovery(_email.text); if (mounted) setState(() => _message = 'If an account exists for that email, a password recovery message has been requested.'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Reset your password', subtitle: 'We will send a secure recovery link to your email.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    ConnectlyTextField(label: 'Email address', controller: _email, keyboardType: TextInputType.emailAddress, prefixIcon: Icons.mail_outline_rounded),
    if (_message != null) _SuccessText(_message!), if (_error != null) _ErrorText(_error!),
    const SizedBox(height: 16), ConnectlyButton(label: 'Send recovery link', expand: true, isLoading: _busy, onPressed: _submit),
  ]));
}

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() { _password.dispose(); _confirm.dispose(); super.dispose(); }
  Future<void> _submit() async {
    if (_password.text.length < 8 || _password.text != _confirm.text) { setState(() => _error = 'Use at least 8 characters and make sure both passwords match.'); return; }
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.updatePassword(_password.text); await widget.repository.signOutThisDevice(); if (mounted) context.go('/login'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Choose a new password', subtitle: 'Make it unique and difficult to guess.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    ConnectlyTextField(label: 'New password', controller: _password, obscureText: true, prefixIcon: Icons.lock_outline_rounded), const SizedBox(height: 12),
    ConnectlyTextField(label: 'Confirm new password', controller: _confirm, obscureText: true, prefixIcon: Icons.lock_reset_rounded),
    if (_error != null) _ErrorText(_error!), const SizedBox(height: 16),
    ConnectlyButton(label: 'Update password', expand: true, isLoading: _busy, onPressed: _submit),
  ]));
}

class UsernamePage extends StatefulWidget {
  const UsernamePage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<UsernamePage> createState() => _UsernamePageState();
}

class _UsernamePageState extends State<UsernamePage> {
  final _username = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() { _username.dispose(); super.dispose(); }
  String? _validate(String? value) {
    final String text = (value ?? '').trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(text)) return 'Use 3–20 letters, numbers or underscores.';
    return null;
  }
  Future<void> _submit() async {
    final String? invalid = _validate(_username.text);
    if (invalid != null) { setState(() => _error = invalid); return; }
    setState(() { _busy = true; _error = null; });
    try {
      final bool available = await widget.repository.isUsernameAvailable(_username.text);
      if (!mounted) return;
      if (!available) { setState(() => _error = 'That username is already taken. Try another one.'); return; }
      await widget.repository.saveUsername(_username.text);
      if (mounted) context.go('/profile-setup');
    } catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Choose your username', subtitle: 'This is how people will find and mention you.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    ConnectlyTextField(label: 'Username', hint: 'e.g. amara_j', controller: _username, prefixIcon: Icons.alternate_email_rounded, onChanged: (_) => setState(() => _error = null)),
    const SizedBox(height: 8), Text('Your username must be unique. You can change it later where allowed.', style: Theme.of(context).textTheme.bodySmall),
    if (_error != null) _ErrorText(_error!),
    const SizedBox(height: 16), ConnectlyButton(label: 'Continue', expand: true, isLoading: _busy, onPressed: _submit),
  ]));
}

class ProfileSetupPage extends StatefulWidget {
  const ProfileSetupPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<ProfileSetupPage> createState() => _ProfileSetupPageState();
}

class _ProfileSetupPageState extends State<ProfileSetupPage> {
  final _name = TextEditingController();
  final _bio = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final Map<String, dynamic>? row = await widget.repository.loadMyProfile(); if (!mounted || row == null) return; _name.text = (row['display_name'] as String?) ?? ''; _bio.text = (row['bio'] as String?) ?? ''; }
    catch (_) { /* The user can still complete the form and retry saving. */ }
  }
  @override
  void dispose() { _name.dispose(); _bio.dispose(); super.dispose(); }
  Future<void> _submit() async {
    if (_name.text.trim().length < 2 || _name.text.trim().length > 40) { setState(() => _error = 'Your display name must contain 2–40 characters.'); return; }
    if (_bio.text.trim().length > 160) { setState(() => _error = 'Your bio must be 160 characters or fewer.'); return; }
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.saveProfile(displayName: _name.text, bio: _bio.text); if (mounted) context.go('/home'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Make yourself at home', subtitle: 'Add a few details so your profile feels like you.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    const Center(child: CircleAvatar(radius: 38, child: Icon(Icons.person_outline_rounded, size: 36))), const SizedBox(height: 20),
    ConnectlyTextField(label: 'Display name', controller: _name, prefixIcon: Icons.person_outline_rounded), const SizedBox(height: 14),
    ConnectlyTextField(label: 'A little about you (optional)', controller: _bio, maxLines: 3, prefixIcon: Icons.notes_rounded),
    const SizedBox(height: 8), Text('You can add a profile photo and more details later.', style: Theme.of(context).textTheme.bodySmall),
    if (_error != null) _ErrorText(_error!), const SizedBox(height: 16),
    ConnectlyButton(label: 'Finish setup', expand: true, isLoading: _busy, onPressed: _submit),
    TextButton(onPressed: () => context.go('/phone-verification'), child: const Text('Verify a phone number (optional)')),
  ]));
}

class PhoneVerificationPage extends StatefulWidget {
  const PhoneVerificationPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<PhoneVerificationPage> createState() => _PhoneVerificationPageState();
}

class _PhoneVerificationPageState extends State<PhoneVerificationPage> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _requested = false;
  bool _busy = false;
  String? _error;
  String? _message;
  @override
  void dispose() { _phone.dispose(); _code.dispose(); super.dispose(); }
  Future<void> _request() async {
    if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(_phone.text.trim())) { setState(() => _error = 'Enter a valid international number, for example +2348012345678.'); return; }
    setState(() { _busy = true; _error = null; _message = null; });
    try { await widget.repository.requestPhoneChange(_phone.text); if (mounted) setState(() { _requested = true; _message = 'A verification code has been requested if SMS delivery is configured for this Supabase project.'; }); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _verify() async {
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.verifyPhoneChange(phone: _phone.text, token: _code.text); if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Phone number verified.'))); context.go('/profile-setup'); } }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => AuthPageFrame(title: 'Verify your phone', subtitle: 'Add another way to confirm it is really you.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
    ConnectlyTextField(label: 'Phone number with country code', hint: '+2348012345678', controller: _phone, keyboardType: TextInputType.phone, prefixIcon: Icons.phone_outlined),
    if (_requested) ...<Widget>[const SizedBox(height: 12), ConnectlyTextField(label: 'SMS verification code', controller: _code, keyboardType: TextInputType.number, prefixIcon: Icons.pin_outlined)],
    if (_message != null) _SuccessText(_message!), if (_error != null) _ErrorText(_error!),
    const SizedBox(height: 16),
    ConnectlyButton(label: _requested ? 'Verify phone number' : 'Send verification code', expand: true, isLoading: _busy, onPressed: _requested ? _verify : _request),
    if (_requested) TextButton(onPressed: _busy ? null : () async { setState(() { _busy = true; _error = null; }); try { await widget.repository.resendPhoneChange(_phone.text); if (mounted) setState(() => _message = 'A new code has been requested.'); } catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); } finally { if (mounted) setState(() => _busy = false); } }, child: const Text('Resend code')),
    TextButton(onPressed: () => context.go('/profile-setup'), child: const Text('Do this later')),
    const SizedBox(height: 8), Text('SMS verification is optional. It will only work after an SMS provider or Supabase test-number configuration is set up. SMS delivery may incur charges; Connectly does not enable a paid provider automatically.', style: Theme.of(context).textTheme.bodySmall),
  ]));
}

class SessionManagementPage extends StatefulWidget {
  const SessionManagementPage({super.key, required this.repository});
  final AuthRepository repository;
  @override
  State<SessionManagementPage> createState() => _SessionManagementPageState();
}

class _SessionManagementPageState extends State<SessionManagementPage> {
  bool _busy = false;
  String? _message;
  String? _error;
  Future<void> _signOutOthers() async {
    setState(() { _busy = true; _message = null; _error = null; });
    try { await widget.repository.signOutOtherDevices(); if (mounted) setState(() => _message = 'Supabase has been asked to revoke your other refresh-token sessions. This device remains signed in.'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _signOutThis() async {
    setState(() => _busy = true);
    try { await widget.repository.signOutThisDevice(); if (mounted) context.go('/welcome'); }
    catch (error) { if (mounted) setState(() => _error = _friendlyError(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final User? user = widget.repository.currentUser;
    final Session? session = widget.repository.currentSession;
    final DateTime? expires = session?.expiresAt == null ? null : DateTime.fromMillisecondsSinceEpoch(session!.expiresAt! * 1000, isUtc: true).toLocal();
    return AuthPageFrame(title: 'Your sessions', subtitle: 'Manage where your Connectly account is signed in.', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
      ListTile(leading: const Icon(Icons.devices_rounded), title: const Text('This device'), subtitle: Text('${user?.email ?? 'Signed-in account'}\n${expires == null ? 'Session active' : 'Token refresh due around ${expires.toLocal()}'}'), isThreeLine: true, trailing: const Icon(Icons.check_circle, color: Colors.green)),
      const Divider(height: 24),
      Text('Multi-device access', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      const Text('Sign in with the same account on another device to sync your identity. Supabase manages the refresh-token sessions. This app does not yet display a per-device inventory or device names.'),
      if (_message != null) _SuccessText(_message!), if (_error != null) _ErrorText(_error!),
      const SizedBox(height: 18), ConnectlyButton(label: 'Sign out other devices', style: ConnectlyButtonStyle.outline, expand: true, isLoading: _busy, onPressed: _signOutOthers),
      const SizedBox(height: 10), ConnectlyButton(label: 'Sign out this device', expand: true, isLoading: _busy, onPressed: _signOutThis),
    ]));
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 10), child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.error), textAlign: TextAlign.center));
}

class _SuccessText extends StatelessWidget {
  const _SuccessText(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 10), child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.primary), textAlign: TextAlign.center));
}

String? _emailValidator(String? value) {
  final String text = (value ?? '').trim();
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) return 'Enter a valid email address.';
  return null;
}

String _friendlyError(Object error) {
  if (error is AuthException) {
    final String message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) return 'Email or password is incorrect.';
    if (message.contains('email not confirmed')) return 'Please verify your email before signing in.';
    if (message.contains('user already registered')) return 'An account already exists for this email.';
    if (message.contains('password should be at least')) return 'Your password is too short.';
    return error.message;
  }
  if (error is StateError) return error.message.toString();
  if (error is PostgrestException) {
    if (error.code == '23505') return 'That username is already taken.';
    return error.message;
  }
  return 'Something went wrong. Check your connection and try again.';
}
