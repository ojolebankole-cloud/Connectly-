import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/feed_repository.dart';

final feedRepositoryProvider = Provider<FeedRepository>((Ref ref) => FeedRepository(Supabase.instance.client));
final savedPostsProvider = FutureProvider<List<Map<String, dynamic>>>((Ref ref) => ref.watch(feedRepositoryProvider).getSavedPosts());
