import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/media_repository.dart';
final mediaRepositoryProvider = Provider<MediaRepository>((ref) => MediaRepository(Supabase.instance.client));
