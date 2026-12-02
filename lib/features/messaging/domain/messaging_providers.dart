import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/messaging_repository.dart';
final messagingRepositoryProvider=Provider<MessagingRepository>((ref)=>MessagingRepository(Supabase.instance.client));
