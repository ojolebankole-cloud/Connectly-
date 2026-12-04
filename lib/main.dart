import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/music/data/music_audio_handler.dart';
import 'features/calls/data/call_platform_service.dart';
import 'features/journal/data/journal_offline_identity.dart';
import 'features/journal/data/journal_startup_service.dart';
import 'features/journal/data/journal_sync_coordinator.dart';

import 'app/connectly_app.dart';
import 'core/config/app_environment.dart';
import 'core/logging/app_logger.dart';
import 'core/security/secure_auth_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

  CallPlatformService.instance.prepareForLaunch();

  await JournalOfflineIdentity.initialize();
  await JournalOfflineIdentity.remember(
    Supabase.instance.client.auth.currentUser?.id,
  );

  JournalOfflineIdentity.bind(Supabase.instance.client);

  AppLogger.initialize();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppLogger.error(
      'Flutter framework error',
      details.exception,
      details.stack,
    );
  };

  // Display the application before optional services and maintenance.
  runApp(const ProviderScope(child: ConnectlyApp()));

  final client = Supabase.instance.client;

  unawaited(_initializeJournalServices(client));
  unawaited(_initializeCallServices(client));
  unawaited(_initializeMusic());
}

Future<void> _initializeJournalServices(SupabaseClient client) async {
  try {
    await JournalStartupService.ensureReady();

    // Never start sync before Journal security maintenance finishes.
    JournalSyncCoordinator.instance.start(client);
  } catch (error, stack) {
    AppLogger.error(
      'Journal background initialization failed',
      error,
      stack,
    );
  }
}

Future<void> _initializeCallServices(SupabaseClient client) async {
  try {
    await CallPlatformService.instance.initialize(client);
  } catch (error, stack) {
    AppLogger.error(
      'Call service initialization failed',
      error,
      stack,
    );
  }
}

Future<void> _initializeMusic() async {
  try {
    await MusicAudioHandler.ensureInitialized();
  } catch (error, stack) {
    AppLogger.error(
      'Music initialization failed',
      error,
      stack,
    );
  }
}
