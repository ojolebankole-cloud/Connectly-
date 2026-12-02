import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/groups_communities_repository.dart';

final groupsCommunitiesRepositoryProvider = Provider<GroupsCommunitiesRepository>(
  (ref) => GroupsCommunitiesRepository(Supabase.instance.client),
);
