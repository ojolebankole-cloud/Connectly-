import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_environment.dart';
import '../core/logging/app_logger.dart';
import '../core/security/secure_auth_storage.dart';
import '../features/calls/data/call_platform_service.dart';
import '../features/journal/data/journal_offline_identity.dart';
import '../features/journal/data/journal_startup_service.dart';
import '../features/journal/data/journal_sync_coordinator.dart';
import '../features/music/data/music_audio_handler.dart';
import 'connectly_app.dart';

/// Keeps Android/iOS from remaining on the native launch screen while
/// platform storage and Supabase are being initialized.
class ConnectlyBootstrap extends StatefulWidget {
  const ConnectlyBootstrap({super.key});

  @override
  State<ConnectlyBootstrap> createState() => _ConnectlyBootstrapState();
}

enum _BootstrapStatus { loading, ready, failed }

class _ConnectlyBootstrapState extends State<ConnectlyBootstrap> {
  _BootstrapStatus _status = _BootstrapStatus.loading;
  bool _takingLonger = false;
  Timer? _slowStartupTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _slowStartupTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _slowStartupTimer?.cancel();
    if (mounted && _status != _BootstrapStatus.loading) {
      setState(() {
        _status = _BootstrapStatus.loading;
        _takingLonger = false;
      });
    }
    _slowStartupTimer = Timer(const Duration(seconds: 20), () {
      if (mounted && _status == _BootstrapStatus.loading) {
        setState(() => _takingLonger = true);
      }
    });

    try {
      await _initializeCore();
      if (!mounted) return;
      _slowStartupTimer?.cancel();
      setState(() => _status = _BootstrapStatus.ready);

      final client = Supabase.instance.client;
      unawaited(_initializeJournalServices(client));
      unawaited(_initializeCallServices(client));
      unawaited(_initializeMusic());
    } catch (error, stack) {
      AppLogger.error('Connectly core startup failed', error, stack);
      if (!mounted) return;
      _slowStartupTimer?.cancel();
      setState(() {
        _status = _BootstrapStatus.failed;
      });
    }
  }

  Future<void> _initializeCore() async {
    await AppEnvironment.load();

    final secureAuthStorage = ConnectlySecureAuthStorage();
    await Supabase.initialize(
      url: AppEnvironment.supabaseUrl,
      publishableKey: AppEnvironment.supabasePublishableKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: secureAuthStorage,
        pkceAsyncStorage: ConnectlySecurePkceStorage(secureAuthStorage),
      ),
    );

    try {
      CallPlatformService.instance.prepareForLaunch();
    } catch (error, stack) {
      AppLogger.warning('Call launch hooks could not be prepared', error, stack);
    }

    // Journal offline identity is useful but must not prevent the whole
    // social app from opening if local preferences are temporarily unavailable.
    try {
      await JournalOfflineIdentity.initialize();
      await JournalOfflineIdentity.remember(
        Supabase.instance.client.auth.currentUser?.id,
      );
      JournalOfflineIdentity.bind(Supabase.instance.client);
    } catch (error, stack) {
      AppLogger.warning(
        'Journal offline identity could not be restored during startup',
        error,
        stack,
      );
    }
  }

  Future<void> _initializeJournalServices(SupabaseClient client) async {
    try {
      await JournalStartupService.ensureReady();
      JournalSyncCoordinator.instance.start(client);
    } catch (error, stack) {
      AppLogger.error('Journal background initialization failed', error, stack);
    }
  }

  Future<void> _initializeCallServices(SupabaseClient client) async {
    try {
      await CallPlatformService.instance.initialize(client);
    } catch (error, stack) {
      AppLogger.error('Call service initialization failed', error, stack);
    }
  }

  Future<void> _initializeMusic() async {
    try {
      await MusicAudioHandler.ensureInitialized();
    } catch (error, stack) {
      AppLogger.error('Music initialization failed', error, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_status == _BootstrapStatus.ready) {
      return const ConnectlyApp();
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
        scaffoldBackgroundColor: const Color(0xFFF7F7FB),
        useMaterial3: true,
      ),
      home: _StartupScreen(
        failed: _status == _BootstrapStatus.failed,
        takingLonger: _takingLonger,
        onRetry: _start,
      ),
    );
  }
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen({
    required this.failed,
    required this.takingLonger,
    required this.onRetry,
  });

  final bool failed;
  final bool takingLonger;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF7967D8), Color(0xFF35B8B0)],
                      ),
                    ),
                    child: const Icon(
                      Icons.hub_rounded,
                      color: Colors.white,
                      size: 42,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Connectly',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    failed
                        ? 'Connectly could not finish starting.'
                        : takingLonger
                            ? 'This is taking longer than usual. Connectly is still preparing.'
                            : 'Preparing your experience…',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  if (failed)
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                    )
                  else
                    const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2.6),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
