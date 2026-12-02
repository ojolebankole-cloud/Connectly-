import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_environment.dart';

class AircobApiException implements Exception {
  const AircobApiException(this.message, {this.statusCode, this.code});
  final String message;
  final int? statusCode;
  final String? code;

  bool get isUnavailable => statusCode == 503 || statusCode == 502 || statusCode == 504;
  bool get isRateLimited => statusCode == 429;
  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// A request-scoped cancellation handle. Cancelling closes only that request's
/// HTTP client, so it cannot accidentally interrupt unrelated app traffic.
class AircobRequestCancellation {
  void Function()? _cancel;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void bind(void Function() cancel) {
    if (_cancelled) {
      cancel();
    } else {
      _cancel = cancel;
    }
  }

  void unbind() => _cancel = null;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _cancel?.call();
    _cancel = null;
  }
}

class AircobAiService {
  AircobAiService(this.client);
  final SupabaseClient client;

  String get baseUrl =>
      AppEnvironment.aircobApiUrl.replaceFirst(RegExp(r'/+$'), '');

  Future<Map<String, String>> _headers({bool jsonBody = true}) async {
    final session = client.auth.currentSession;
    if (session == null) {
      throw const AircobApiException('Sign in to use Aircob AI.', statusCode: 401);
    }
    if (baseUrl.isEmpty) {
      throw const AircobApiException(
        'Aircob AI is not configured in this build. Please update Connectly or contact support.',
      );
    }
    return {
      'Authorization': 'Bearer ${session.accessToken}',
      if (jsonBody) 'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  Map<String, dynamic> _decodeJson(String body) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const FormatException('Unexpected response format.');
    } on FormatException {
      throw const AircobApiException(
        'Aircob returned an unreadable response. Please try again.',
      );
    }
  }

  AircobApiException _apiError(http.Response response) {
    final body = _decodeJson(response.body);
    final raw = body['error'] ?? body['message'];
    final message = switch (response.statusCode) {
      401 => 'Your Connectly session has expired. Sign in again to continue.',
      403 => 'Aircob could not verify permission to access that content.',
      404 => 'That Aircob conversation could not be found.',
      413 => 'This file or message is too large. Choose a smaller file.',
      415 => 'That file type is not supported.',
      422 => 'Aircob could not read enough content from that file.',
      429 => raw?.toString() ??
          'Aircob has reached a usage limit. Please try again later.',
      502 || 503 || 504 => raw?.toString() ??
          'Aircob AI services are temporarily unavailable. Your message has not been lost.',
      _ => raw?.toString() ??
          'Aircob request failed (${response.statusCode}). Please try again.',
    };
    return AircobApiException(
      message,
      statusCode: response.statusCode,
      code: body['code']?.toString(),
    );
  }

  Future<http.Response> _sendRequest(
    http.BaseRequest request, {
    Duration timeout = const Duration(seconds: 90),
    AircobRequestCancellation? cancellation,
  }) async {
    final client = http.Client();
    cancellation?.bind(client.close);
    try {
      final streamed = await client.send(request).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on AircobApiException {
      rethrow;
    } catch (error) {
      if (cancellation?.isCancelled == true) {
        throw const AircobApiException('Request cancelled.');
      }
      if (error is Exception) {
        throw const AircobApiException(
          'Could not reach Aircob AI. Check your connection and try again.',
        );
      }
      rethrow;
    } finally {
      cancellation?.unbind();
      client.close();
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    AircobRequestCancellation? cancellation,
  }) async {
    final headers = await _headers();
    final request = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final response = await _sendRequest(
      request,
      timeout: method == 'GET'
          ? const Duration(seconds: 45)
          : const Duration(seconds: 90),
      cancellation: cancellation,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _apiError(response);
    }
    return _decodeJson(response.body);
  }

  Future<Map<String, dynamic>> health() => _request('GET', '/v1/health');

  Future<List<Map<String, dynamic>>> conversations() async =>
      ((await _request('GET', '/v1/conversations'))['conversations'] as List? ??
              [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);

  Future<List<Map<String, dynamic>>> messages(String id) async =>
      ((await _request('GET', '/v1/conversations/$id/messages'))['messages']
                  as List? ??
              [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);

  Future<void> renameConversation(String id, String title) async {
    await _request('PATCH', '/v1/conversations/$id',
        body: {'title': title});
  }

  Future<void> deleteConversation(String id) async {
    await _request('DELETE', '/v1/conversations/$id');
  }

  Future<Map<String, dynamic>> send(
    String text, {
    String? conversationId,
    String? contextGrantId,
    String? contextText,
    String? contextConversationId,
    String? clientRequestId,
    AircobRequestCancellation? cancellation,
  }) =>
      _request('POST', '/v1/chat', cancellation: cancellation, body: {
        'message': text,
        if (clientRequestId != null) 'clientRequestId': clientRequestId,
        if (conversationId != null) 'conversationId': conversationId,
        if (contextGrantId != null) 'contextGrantId': contextGrantId,
        if (contextText != null) 'contextText': contextText,
        if (contextConversationId != null)
          'contextConversationId': contextConversationId,
      });

  Future<Map<String, dynamic>> sendStreaming(
    String text, {
    String? conversationId,
    String? contextGrantId,
    String? contextText,
    String? contextConversationId,
    String? clientRequestId,
    required void Function(String delta) onDelta,
    AircobRequestCancellation? cancellation,
  }) async {
    final headers = await _headers();
    final request = http.Request(
      'POST',
      Uri.parse('$baseUrl/v1/chat/stream'),
    )
      ..headers.addAll(headers)
      ..headers['Accept'] = 'text/event-stream'
      ..body = jsonEncode({
        'message': text,
        if (clientRequestId != null) 'clientRequestId': clientRequestId,
        if (conversationId != null) 'conversationId': conversationId,
        if (contextGrantId != null) 'contextGrantId': contextGrantId,
        if (contextText != null) 'contextText': contextText,
        if (contextConversationId != null)
          'contextConversationId': contextConversationId,
      });

    final httpClient = http.Client();
    cancellation?.bind(httpClient.close);
    try {
      final streamed = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 90));

      // Older deployments can still serve chat through the original JSON
      // endpoint until the updated Worker is deployed.
      if (streamed.statusCode == 404) {
        await streamed.stream.drain();
        cancellation?.unbind();
        httpClient.close();
        final result = await send(
          text,
          conversationId: conversationId,
          contextGrantId: contextGrantId,
          contextText: contextText,
          contextConversationId: contextConversationId,
          clientRequestId: clientRequestId,
          cancellation: cancellation,
        );
        final runes = (result['reply']?.toString() ?? '').runes.toList();
        for (var offset = 0; offset < runes.length; offset += 36) {
          if (cancellation?.isCancelled == true) {
            throw const AircobApiException('Request cancelled.');
          }
          final end = (offset + 36).clamp(0, runes.length).toInt();
          onDelta(String.fromCharCodes(runes.sublist(offset, end)));
          await Future<void>.delayed(const Duration(milliseconds: 12));
        }
        return result;
      }

      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        final body = await streamed.stream.bytesToString();
        throw _apiError(http.Response(
          body,
          streamed.statusCode,
          headers: streamed.headers,
        ));
      }

      final contentType = streamed.headers['content-type'] ?? '';
      if (!contentType.contains('text/event-stream')) {
        final body = await streamed.stream.bytesToString();
        final decoded = _decodeJson(body);
        final reply = decoded['reply']?.toString() ?? '';
        final runes = reply.runes.toList();
        for (var offset = 0; offset < runes.length; offset += 36) {
          if (cancellation?.isCancelled == true) {
            throw const AircobApiException('Request cancelled.');
          }
          final end = (offset + 36).clamp(0, runes.length).toInt();
          onDelta(String.fromCharCodes(runes.sublist(offset, end)));
        }
        return decoded;
      }

      var currentEvent = 'message';
      var completed = false;
      final result = <String, dynamic>{};
      await for (final line in streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (cancellation?.isCancelled == true) {
          throw const AircobApiException('Request cancelled.');
        }
        if (line.startsWith('event:')) {
          currentEvent = line.substring(6).trim();
          continue;
        }
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        final data = _decodeJson(payload);
        switch (currentEvent) {
          case 'meta':
            result.addAll(data);
            break;
          case 'delta':
            final delta = data['text']?.toString() ?? '';
            if (delta.isNotEmpty) onDelta(delta);
            break;
          case 'done':
            result.addAll(data);
            completed = true;
            break;
          case 'error':
            throw AircobApiException(
              data['error']?.toString() ??
                  'Aircob interrupted the response. Please retry.',
            );
        }
        currentEvent = 'message';
      }
      if (!completed) {
        throw const AircobApiException(
          'The response stream ended before Aircob finished. Retry to continue.',
        );
      }
      return result;
    } on AircobApiException {
      rethrow;
    } catch (error) {
      if (cancellation?.isCancelled == true) {
        throw const AircobApiException('Request cancelled.');
      }
      throw const AircobApiException(
        'The Aircob response was interrupted. Check your connection and retry.',
      );
    } finally {
      cancellation?.unbind();
      httpClient.close();
    }
  }

  Future<String> grantConversationContext(String conversationId) async =>
      (await _request('POST', '/v1/context-grants', body: {
        'scope': 'conversation',
        'resourceId': conversationId,
      }))['grantId'] as String;

  Future<void> revokeGrant(String grantId) async {
    await _request('DELETE', '/v1/context-grants/$grantId');
  }

  Future<List<Map<String, dynamic>>> budgets() async =>
      ((await _request('GET', '/v1/budgets'))['budgets'] as List? ?? [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);

  Future<void> saveBudget({
    required String provider,
    required bool enabled,
    int dailyRequestLimit = 30,
    double dailyCostLimitUsd = 0.02,
    double monthlyCostLimitUsd = 0.5,
  }) async {
    await _request('POST', '/v1/budgets', body: {
      'provider': provider,
      'enabled': enabled,
      'dailyRequestLimit': dailyRequestLimit,
      'dailyCostLimitUsd': dailyCostLimitUsd,
      'monthlyCostLimitUsd': monthlyCostLimitUsd,
    });
  }

  Future<Map<String, dynamic>> _upload(
    String path,
    Uint8List bytes,
    String filename,
    String mimeType, {
    String? prompt,
    String? conversationId,
    AircobRequestCancellation? cancellation,
  }) async {
    final headers = await _headers(jsonBody: false);
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'))
      ..headers.addAll(headers)
      ..files.add(http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
        contentType: MediaType.parse(mimeType),
      ));
    if (prompt != null) request.fields['prompt'] = prompt;
    if (conversationId != null) {
      request.fields['conversationId'] = conversationId;
    }
    final response = await _sendRequest(
      request,
      timeout: const Duration(minutes: 3),
      cancellation: cancellation,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _apiError(response);
    }
    return _decodeJson(response.body);
  }

  Future<Map<String, dynamic>> understandImage(
    Uint8List bytes,
    String filename,
    String mimeType, {
    String prompt = 'Describe this image and help me understand it.',
    String? conversationId,
    AircobRequestCancellation? cancellation,
  }) =>
      _upload('/v1/vision', bytes, filename, mimeType,
          prompt: prompt,
          conversationId: conversationId,
          cancellation: cancellation);

  Future<Map<String, dynamic>> understandDocument(
    Uint8List bytes,
    String filename,
    String mimeType, {
    String prompt = 'Summarize this document and identify its key points.',
    String? conversationId,
    AircobRequestCancellation? cancellation,
  }) =>
      _upload('/v1/documents', bytes, filename, mimeType,
          prompt: prompt,
          conversationId: conversationId,
          cancellation: cancellation);

  Future<Map<String, dynamic>> transcribeAudio(
    Uint8List bytes,
    String filename,
    String mimeType, {
    AircobRequestCancellation? cancellation,
  }) =>
      _upload('/v1/transcribe', bytes, filename, mimeType,
          cancellation: cancellation);

  Future<Map<String, dynamic>> voiceConversation(
    Uint8List bytes,
    String filename,
    String mimeType, {
    String? conversationId,
    AircobRequestCancellation? cancellation,
  }) =>
      _upload('/v1/voice', bytes, filename, mimeType,
          conversationId: conversationId,
          cancellation: cancellation);

  Future<Uint8List> speech(
    String text, {
    String language = 'en',
    AircobRequestCancellation? cancellation,
  }) async {
    final headers = await _headers();
    final request = http.Request('POST', Uri.parse('$baseUrl/v1/speech'))
      ..headers.addAll(headers)
      ..body = jsonEncode({'text': text, 'language': language});
    final response = await _sendRequest(
      request,
      timeout: const Duration(minutes: 2),
      cancellation: cancellation,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _apiError(response);
    }
    return response.bodyBytes;
  }
}
