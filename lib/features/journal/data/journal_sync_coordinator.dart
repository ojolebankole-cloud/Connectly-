import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'journal_repository.dart';

/// App-wide sync scheduler. It retries while the app is active, flushes when
/// the app is backgrounded, and immediately retries on resume/auth changes.
/// The local SQLCipher journal remains authoritative while offline.
class JournalSyncCoordinator with WidgetsBindingObserver {
  JournalSyncCoordinator._();
  static final JournalSyncCoordinator instance = JournalSyncCoordinator._();

  Timer? _timer;
  StreamSubscription<AuthState>? _authSubscription;
  bool _running = false;
  bool _requestedAgain = false;

  void start(SupabaseClient client) {
    if (_timer != null) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => unawaited(syncNow(client)));
    _authSubscription = client.auth.onAuthStateChange.listen((event) {
      if (event.event == AuthChangeEvent.signedIn || event.event == AuthChangeEvent.tokenRefreshed) {
        unawaited(syncNow(client));
      }
    });
    unawaited(syncNow(client));
  }

  Future<void> syncNow(SupabaseClient client) async {
    if (client.auth.currentUser == null) return;
    if (_running) {
      _requestedAgain = true;
      return;
    }
    _running = true;
    try {
      do {
        _requestedAgain = false;
        await JournalRepository(client: client).sync();
      } while (_requestedAgain && client.auth.currentUser != null);
    } finally {
      _running = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final client = Supabase.instance.client;
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      unawaited(syncNow(client));
    }
  }

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
    await _authSubscription?.cancel();
    _authSubscription = null;
  }
}
