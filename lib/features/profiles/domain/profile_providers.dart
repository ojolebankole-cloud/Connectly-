import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/profile_repository.dart';

final profileRepositoryProvider = Provider<ProfileRepository>((Ref ref) => ProfileRepository(Supabase.instance.client));
final profileByIdProvider = FutureProvider.family<Map<String, dynamic>?, String>((Ref ref, String id) => ref.watch(profileRepositoryProvider).getProfile(id));
final myProfileProvider = FutureProvider<Map<String, dynamic>?>((Ref ref) {
  final String? id = Supabase.instance.client.auth.currentUser?.id;
  return id == null ? Future<Map<String, dynamic>?>.value(null) : ref.watch(profileRepositoryProvider).getProfile(id);
});
