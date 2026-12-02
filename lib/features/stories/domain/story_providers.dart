import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/story_repository.dart';

final storyRepositoryProvider = Provider<StoryRepository>((Ref ref) => StoryRepository(Supabase.instance.client));
final storiesTrayProvider = FutureProvider<List<Map<String, dynamic>>>((Ref ref) => ref.watch(storyRepositoryProvider).getTray());
final storyArchiveProvider = FutureProvider<List<Map<String, dynamic>>>((Ref ref) => ref.watch(storyRepositoryProvider).getArchive());
