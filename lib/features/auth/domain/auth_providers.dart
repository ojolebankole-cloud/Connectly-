import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/auth_repository.dart';

final Provider<SupabaseClient> supabaseClientProvider = Provider<SupabaseClient>(
  (Ref ref) => Supabase.instance.client,
);

final Provider<AuthRepository> authRepositoryProvider = Provider<AuthRepository>(
  (Ref ref) => AuthRepository(ref.watch(supabaseClientProvider)),
);

final StreamProvider<AuthState> authStateProvider = StreamProvider<AuthState>(
  (Ref ref) => ref.watch(authRepositoryProvider).authStateChanges,
);
