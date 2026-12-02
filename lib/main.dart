import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/music/data/music_audio_handler.dart';
import 'features/calls/data/call_platform_service.dart';
import 'features/journal/data/journal_database.dart';
import 'features/journal/data/journal_offline_identity.dart';
import 'features/journal/data/journal_repository.dart';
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
  await JournalOfflineIdentity.remember(Supabase.instance.client.auth.currentUser?.id);
  JournalOfflineIdentity.bind(Supabase.instance.client);
  await JournalDatabase.instance.initialize();
  if (JournalDatabase.instance.isSupported) {
    await JournalRepository().secureLocalAttachments();
  }
  MusicAudioHandler.instance = await MusicAudioHandler.initialize();
  AppLogger.initialize();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppLogger.error('Flutter framework error', details.exception, details.stack);
  };
  runApp(const ProviderScope(child: ConnectlyApp()));
  JournalSyncCoordinator.instance.start(Supabase.instance.client);
  unawaited(CallPlatformService.instance.initialize(Supabase.instance.client));
}
