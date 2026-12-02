import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/moment_repository.dart';
final momentRepositoryProvider=Provider<MomentRepository>((ref)=>MomentRepository(Supabase.instance.client));
