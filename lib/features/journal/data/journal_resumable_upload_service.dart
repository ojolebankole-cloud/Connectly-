import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase Storage TUS uploader for large Journal attachments. The upload URL
/// and acknowledged byte offset are persisted in the SQLCipher attachment row,
/// allowing a later sync to resume from the server's actual offset.
class JournalResumableUploadService {
  JournalResumableUploadService(this.client);
  final SupabaseClient client;

  static const int _chunkBytes = 6 * 1024 * 1024;

  Future<void> upload({
    required String bucket,
    required String objectPath,
    required File file,
    required String contentType,
    String? previousUploadUrl,
    required Future<void> Function(String uploadUrl, int offset) saveProgress,
  }) async {
    final storage = client.storage.from(bucket);
    // A completed TUS upload may have finished just before the app was closed.
    // Storage existence makes that finalization step idempotent.
    if (await storage.exists(objectPath)) return;

    final length = await file.length();
    if (length == 0) {
      await storage.upload(objectPath, file, fileOptions: FileOptions(contentType: contentType, upsert: true), retryAttempts: 3);
      return;
    }

    var session = client.auth.currentSession;
    if (session == null) throw StateError('A valid Supabase session is required to upload Journal attachments.');
    if (session.isExpired) {
      session = (await client.auth.refreshSession()).session;
    }
    final initialToken = session?.accessToken;
    final apiKey = client.storage.headers['apikey'] ?? client.storage.headers['Apikey'];
    if (initialToken == null || apiKey == null) throw StateError('The Supabase session could not be refreshed for Journal upload.');
    var accessToken = initialToken;

    final httpClient = http.Client();
    try {
      late String uploadUrl;
      var offset = 0;
      var resumed = false;
      if (previousUploadUrl != null && previousUploadUrl.isNotEmpty) {
        final serverOffset = await _headOffset(httpClient, Uri.parse(previousUploadUrl), accessToken, apiKey);
        if (serverOffset != null) {
          uploadUrl = previousUploadUrl;
          offset = serverOffset;
          if (offset > length) throw StateError('The saved Journal upload offset exceeds the local attachment size.');
          await saveProgress(uploadUrl, offset);
          resumed = true;
        }
        // A null offset means the 24-hour TUS session expired; start a fresh one.
      }
      if (!resumed) {
        uploadUrl = await _createUpload(httpClient, bucket, objectPath, length, contentType, accessToken, apiKey);
        offset = 0;
        await saveProgress(uploadUrl, offset);
      }

      final source = await file.open();
      try {
        while (offset < length) {
          final count = (length - offset) < _chunkBytes ? (length - offset) : _chunkBytes;
          await source.setPosition(offset);
          final chunk = await source.read(count);
          if (chunk.length != count) throw const FileSystemException('Journal attachment changed while it was being uploaded.');
          var acknowledged = false;
          Object? lastError;
          for (var attempt = 0; attempt < 3 && !acknowledged; attempt++) {
            try {
              final nextOffset = await _patchChunk(httpClient, Uri.parse(uploadUrl), chunk, offset, accessToken, apiKey);
              if (nextOffset != null) {
                if (nextOffset <= offset || nextOffset > length) throw StateError('Supabase returned an invalid TUS upload offset.');
                offset = nextOffset;
                acknowledged = true;
              } else {
                if (await storage.exists(objectPath)) {
                  offset = length;
                  acknowledged = true;
                  continue;
                }
                final reconciled = await _headOffset(httpClient, Uri.parse(uploadUrl), accessToken, apiKey);
                if (reconciled == null) {
                  uploadUrl = await _createUpload(httpClient, bucket, objectPath, length, contentType, accessToken, apiKey);
                  offset = 0;
                  await saveProgress(uploadUrl, offset);
                } else if (reconciled > offset) {
                  if (reconciled > length) throw StateError('Supabase returned an invalid TUS upload offset.');
                  offset = reconciled;
                  acknowledged = true;
                } else if (reconciled < offset) {
                  offset = reconciled;
                  acknowledged = true;
                } else if (reconciled == offset) {
                  lastError = StateError('Supabase did not acknowledge the Journal upload chunk.');
                }
              }
            } catch (error) {
              lastError = error;
              if (error is HttpException && error.message.contains('(401)')) {
                final refreshed = await client.auth.refreshSession();
                accessToken = refreshed.session?.accessToken ?? accessToken;
              }
              final reconciled = await _headOffset(httpClient, Uri.parse(uploadUrl), accessToken, apiKey);
              if (reconciled == null) {
                uploadUrl = await _createUpload(httpClient, bucket, objectPath, length, contentType, accessToken, apiKey);
                offset = 0;
                await saveProgress(uploadUrl, offset);
              } else if (reconciled != offset && reconciled <= length) {
                offset = reconciled;
                acknowledged = true;
              }
              if (!acknowledged && attempt < 2) await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
            }
          }
          if (!acknowledged && offset < length) throw StateError('Large Journal upload could not be resumed: $lastError');
          await saveProgress(uploadUrl, offset);
        }
        if (!await storage.exists(objectPath)) {
          throw StateError('The resumable Journal upload reached its final offset, but the object is not yet available in Storage.');
        }
      } finally {
        await source.close();
      }
    } finally {
      httpClient.close();
    }
  }

  Uri _endpoint() {
    final base = Uri.parse(client.storage.url);
    final match = RegExp(r'^([a-z0-9-]+)\.supabase\.co$', caseSensitive: false).firstMatch(base.host);
    final host = match == null ? base.host : '${match.group(1)}.storage.supabase.co';
    final basePath = base.path.replaceFirst(RegExp(r'/+$'), '');
    return base.replace(host: host, path: '$basePath/upload/resumable');
  }

  Future<String> _createUpload(
    http.Client httpClient,
    String bucket,
    String objectPath,
    int length,
    String contentType,
    String accessToken,
    String apiKey,
  ) async {
    final metadata = <String, String>{
      'bucketName': bucket,
      'objectName': objectPath,
      'contentType': contentType,
      'cacheControl': '3600',
    }.entries.map((entry) => '${entry.key} ${base64Encode(utf8.encode(entry.value))}').join(',');
    final request = http.Request('POST', _endpoint())
      ..headers.addAll(<String, String>{
        'Tus-Resumable': '1.0.0',
        'Upload-Length': '$length',
        'Upload-Metadata': metadata,
        'Authorization': 'Bearer $accessToken',
        'apikey': apiKey,
      });
    final response = await http.Response.fromStream(await httpClient.send(request));
    if (response.statusCode != 201 && response.statusCode != 204) {
      throw HttpException('Could not start resumable Journal upload (${response.statusCode}).', uri: _endpoint());
    }
    final location = response.headers['location'];
    if (location == null || location.isEmpty) throw const FormatException('Supabase did not return a resumable upload location.');
    return _endpoint().resolve(location).toString();
  }

  Future<int?> _headOffset(http.Client httpClient, Uri uploadUri, String accessToken, String apiKey) async {
    final request = http.Request('HEAD', uploadUri)
      ..headers.addAll(<String, String>{
        'Tus-Resumable': '1.0.0',
        'Authorization': 'Bearer $accessToken',
        'apikey': apiKey,
      });
    final response = await httpClient.send(request);
    await response.stream.drain<void>();
    if (response.statusCode == 404 || response.statusCode == 410) return null;
    if (response.statusCode != 200) throw HttpException('Could not resume Journal upload (${response.statusCode}).', uri: uploadUri);
    final offset = int.tryParse(response.headers['upload-offset'] ?? '');
    if (offset == null || offset < 0) throw const FormatException('Supabase returned an invalid resumable upload offset.');
    return offset;
  }

  Future<int?> _patchChunk(
    http.Client httpClient,
    Uri uploadUri,
    List<int> chunk,
    int offset,
    String accessToken,
    String apiKey,
  ) async {
    final request = http.StreamedRequest('PATCH', uploadUri)
      ..contentLength = chunk.length
      ..headers.addAll(<String, String>{
        'Tus-Resumable': '1.0.0',
        'Upload-Offset': '$offset',
        'Content-Type': 'application/offset+octet-stream',
        'Authorization': 'Bearer $accessToken',
        'apikey': apiKey,
      });
    request.sink.add(chunk);
    await request.sink.close();
    final response = await httpClient.send(request);
    await response.stream.drain<void>();
    if (response.statusCode == 409) return null;
    if (response.statusCode != 204) throw HttpException('Journal upload chunk failed (${response.statusCode}).', uri: uploadUri);
    final nextOffset = int.tryParse(response.headers['upload-offset'] ?? '');
    if (nextOffset == null) throw const FormatException('Supabase did not acknowledge the upload offset.');
    return nextOffset;
  }
}
