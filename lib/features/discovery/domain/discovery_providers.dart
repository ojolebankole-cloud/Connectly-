import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/discovery_repository.dart';

final discoveryRepositoryProvider = Provider<DiscoveryRepository>(
  (Ref ref) => DiscoveryRepository(Supabase.instance.client),
);
