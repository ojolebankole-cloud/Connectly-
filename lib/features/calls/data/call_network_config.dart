import 'package:supabase_flutter/supabase_flutter.dart';

/// Retrieves short-lived TURN credentials from the authenticated backend.
/// Long-lived Cloudflare TURN keys never leave the Edge Function.
class CallNetworkConfig {
  CallNetworkConfig(this.client);

  final SupabaseClient client;

  static const fallbackIceServers = <Map<String, dynamic>>[
    {
      'urls': [
        'stun:stun.cloudflare.com:3478',
        'stun:stun.l.google.com:19302',
      ],
    },
  ];

  Future<List<Map<String, dynamic>>> loadIceServers(String callId) async {
    final response = await client.functions.invoke('connectly-turn-credentials', body: {'call_id': callId});
    if (response.status < 200 || response.status >= 300) {
      throw StateError('TURN credential service returned ${response.status}.');
    }
    final body = response.data;
    if (body is! Map) throw const FormatException('Invalid ICE configuration.');
    final raw = body['iceServers'];
    if (raw is! List || raw.isEmpty) {
      throw const FormatException('TURN service returned no ICE servers.');
    }
    final servers = <Map<String, dynamic>>[];
    var hasTurn = false;
    for (final item in raw) {
      if (item is! Map) continue;
      final urls = item['urls'];
      final urlList = urls is String ? <String>[urls] : urls is List
          ? urls.whereType<String>().toList()
          : <String>[];
      if (urlList.isEmpty) continue;
      final hasTurnUrl = urlList.any((url) => url.startsWith('turn:') || url.startsWith('turns:'));
      if (hasTurnUrl) {
        if (item['username'] is! String || item['credential'] is! String ||
            (item['username'] as String).isEmpty || (item['credential'] as String).isEmpty) {
          throw const FormatException('TURN credentials are incomplete.');
        }
        hasTurn = true;
      }
      final server = <String, dynamic>{'urls': urlList};
      if (item['username'] is String) server['username'] = item['username'];
      if (item['credential'] is String) server['credential'] = item['credential'];
      servers.add(server);
    }
    if (servers.isEmpty || !hasTurn) {
      throw const FormatException('TURN relay credentials are missing.');
    }
    return servers;
  }

  Future<List<Map<String, dynamic>>> loadIceServersOrFallback(String callId) async {
    try {
      return await loadIceServers(callId);
    } catch (_) {
      // Keep basic calls working while the owner configures the relay service.
      return fallbackIceServers;
    }
  }
}
