import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/aircob_ai_service.dart';
final aircobAiServiceProvider = Provider<AircobAiService>((ref) => AircobAiService(Supabase.instance.client));
