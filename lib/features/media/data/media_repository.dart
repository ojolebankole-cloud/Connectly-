import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_environment.dart';
import '../domain/media_rules.dart';

class MediaUploadProgress {
  const MediaUploadProgress(this.sent, this.total, {this.resumable = false});
  final int sent;
  final int total;
  final bool resumable;
  double get fraction => total == 0 ? 0 : (sent / total).clamp(0, 1).toDouble();
}

class MediaRepository {
  MediaRepository(this.client);
  final SupabaseClient client;
  static const bucket = 'connectly-media';
  String get uid => client.auth.currentUser!.id;

  Future<Uint8List> compressImage(Uint8List source, {int maxDimension = 2048, int quality = 82}) async {
    return compute(_compressImage, <String, Object>{'bytes': source, 'maxDimension': maxDimension, 'quality': quality});
  }

  Future<Map<String, dynamic>> upload({
    required String scopeType, required String scopeId, required String filename,
    required Uint8List bytes, String? mimeType, bool compress = true,
    void Function(MediaUploadProgress progress)? onProgress,
  }) async {
    if (filename.trim().isEmpty || filename.length > 255) throw ArgumentError('File names must contain 1–255 characters.');
    if (!MediaRules.allowed(filename)) throw ArgumentError('Unsupported file type. Choose an image, video, audio file or document.');
    if (bytes.isEmpty || bytes.length > MediaRules.maxBytes) throw ArgumentError('Files must be between 1 byte and 50 MB.');
    if (!{'conversation','group','community'}.contains(scopeType)) throw ArgumentError('Invalid media destination.');
    await _assertScopeAccess(scopeType, scopeId);
    final originalSize = bytes.length;
    var payload = bytes;
    var name = filename;
    var mime = mimeType ?? MediaRules.mime(filename);
    if (compress && {'jpg','jpeg'}.contains(MediaRules.extension(filename))) {
      try {
        final reduced = await compressImage(bytes);
        if (reduced.length < bytes.length) { payload = reduced; name = '${filename.split('.').first}.jpg'; mime = 'image/jpeg'; }
      } catch (_) { /* Keep the original image when a decoder cannot process it. */ }
    }
    if (payload.length > MediaRules.maxBytes) throw ArgumentError('Compressed file exceeds the 50 MB upload limit.');
    final ext = MediaRules.extension(name).isEmpty ? 'bin' : MediaRules.extension(name);
    final prefs = await SharedPreferences.getInstance();
    final digest = sha256.convert(payload).toString();
    final nameDigest = sha256.convert(utf8.encode(filename)).toString().substring(0, 12);
    final pendingPathKey = 'connectly.pending.media.$uid.$scopeType.$scopeId.$nameDigest.$digest';
    final path = prefs.getString(pendingPathKey) ?? '$scopeType/$scopeId/$uid/${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32)}.$ext';
    await prefs.setString(pendingPathKey, path);
    var uploaded = false;
    try {
      if (payload.length > MediaRules.resumableThreshold) {
        onProgress?.call(MediaUploadProgress(0, payload.length, resumable: true));
        await _tusUpload(path, payload, mime, onProgress);
        uploaded = true;
      } else {
        onProgress?.call(MediaUploadProgress(0, payload.length));
        await client.storage.from(bucket).uploadBinary(path, payload, fileOptions: FileOptions(contentType: mime, upsert: false));
        onProgress?.call(MediaUploadProgress(payload.length, payload.length));
        uploaded = true;
      }
      final row = await client.from('media_assets').insert({
        'owner_id': uid, 'scope_type': scopeType, 'scope_id': scopeId,
        'bucket_id': bucket, 'storage_path': path, 'file_name': filename,
        'mime_type': mime, 'file_size': payload.length, 'original_size': originalSize,
        'media_kind': MediaRules.kind(filename), 'is_compressed': payload.length < originalSize,
      }).select().single();
      await prefs.remove(pendingPathKey);
      return row.cast<String, dynamic>();
    } catch (_) {
      if (uploaded) { try { await client.storage.from(bucket).remove([path]); } catch (_) {} await prefs.remove(pendingPathKey); }
      rethrow;
    }
  }

  Future<void> _assertScopeAccess(String type, String id) async {
    if (type == 'conversation') {
      final row = await client.from('conversation_members').select('user_id').eq('conversation_id', id).eq('user_id', uid).maybeSingle();
      if (row == null) throw Exception('You are not a member of this conversation.');
    } else if (type == 'group') {
      final row = await client.from('chat_group_members').select('user_id').eq('group_id', id).eq('user_id', uid).eq('status', 'active').maybeSingle();
      if (row == null) throw Exception('You are not an active group member.');
    } else {
      final row = await client.from('community_members').select('user_id').eq('community_id', id).eq('user_id', uid).eq('status', 'active').maybeSingle();
      if (row == null) throw Exception('You are not an active community member.');
    }
  }

  Future<void> _tusUpload(String path, Uint8List bytes, String mime, void Function(MediaUploadProgress)? onProgress) async {
    final session = client.auth.currentSession;
    if (session == null) throw Exception('Sign in again before uploading.');
    final base = AppEnvironment.supabaseUrl.replaceFirst('.supabase.co', '.storage.supabase.co');
    final endpoint = Uri.parse('$base/storage/v1/upload/resumable');
    final prefs = await SharedPreferences.getInstance();
    final fingerprint = 'connectly.tus.$uid.$bucket.$path';
    const secureStorage = FlutterSecureStorage();
    var uploadUrl = await secureStorage.read(key: fingerprint);
    var offset = 0;
    final headers = <String, String>{'authorization': 'Bearer ${session.accessToken}', 'apikey': AppEnvironment.supabasePublishableKey, 'tus-resumable': '1.0.0'};
    final http = HttpClient();
    try {
      if (uploadUrl != null) {
        final head = await http.openUrl('HEAD', Uri.parse(uploadUrl));
        for (final entry in headers.entries) { head.headers.set(entry.key, entry.value); }
        head.headers.set('tus-resumable', '1.0.0');
        final response = await head.close();
        if (response.statusCode >= 200 && response.statusCode < 300) {
          offset = int.tryParse(response.headers.value('upload-offset') ?? '0') ?? 0;
        } else { uploadUrl = null; await secureStorage.delete(key: fingerprint); }
        await response.drain<void>();
      }
      if (uploadUrl == null) {
        final meta = <String, String>{'bucketName': bucket, 'objectName': path, 'contentType': mime, 'cacheControl': '3600'};
        final encoded = meta.entries.map((e) => '${e.key} ${base64.encode(utf8.encode(e.value))}').join(',');
        final request = await http.postUrl(endpoint);
        for (final entry in headers.entries) { request.headers.set(entry.key, entry.value); }
        request.headers.set('upload-length', '${bytes.length}');
        request.headers.set('upload-metadata', encoded);
        request.headers.set('x-upsert', 'false');
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) throw HttpException('Could not start resumable upload (${response.statusCode}).');
        final location = response.headers.value('location');
        if (location == null) throw const HttpException('Storage did not return a resumable upload URL.');
        uploadUrl = Uri.parse(endpoint.toString()).resolve(location).toString();
        offset = int.tryParse(response.headers.value('upload-offset') ?? '0') ?? 0;
        await response.drain<void>();
        await secureStorage.write(key: fingerprint, value: uploadUrl);
      }
      const chunkSize = 6 * 1024 * 1024;
      while (offset < bytes.length) {
        final end = min(offset + chunkSize, bytes.length);
        final request = await http.openUrl('PATCH', Uri.parse(uploadUrl));
        for (final entry in headers.entries) { request.headers.set(entry.key, entry.value); }
        request.headers.set('content-type', 'application/offset+octet-stream');
        request.headers.set('upload-offset', '$offset');
        request.contentLength = end - offset;
        request.add(bytes.sublist(offset, end));
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) throw HttpException('Resumable upload paused (${response.statusCode}). Retry to continue.');
        final serverOffset = int.tryParse(response.headers.value('upload-offset') ?? '$end') ?? end;
        await response.drain<void>();
        if (serverOffset <= offset || serverOffset > bytes.length) throw const HttpException('Storage returned an invalid upload offset.');
        offset = serverOffset;
        onProgress?.call(MediaUploadProgress(offset, bytes.length, resumable: true));
      }
      await secureStorage.delete(key: fingerprint);
    } finally { http.close(force: true); }
  }

  Future<List<Map<String, dynamic>>> gallery({String? kind}) async {
    var q = client.from('media_assets').select();
    if (kind != null && kind != 'all') q = q.eq('media_kind', kind);
    final rows = await q.order('created_at', ascending: false).limit(250);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<String> signedUrl(String path) async {
    final asset = await client.from('media_assets')
        .select('scope_type,scope_id')
        .eq('storage_path', path)
        .maybeSingle();
    if (asset != null) {
      final scopeType = asset['scope_type'] as String?;
      final scopeId = asset['scope_id'] as String?;
      if (scopeType == 'conversation' && scopeId != null) {
      } else if (scopeType == 'group' && scopeId != null) {
      }
    }
    return client.storage.from(bucket).createSignedUrl(path, 3600);
  }

  Future<String> download(Map<String, dynamic> asset, void Function(double)? onProgress) async {
    final scopeType = asset['scope_type'] as String?;
    final scopeId = asset['scope_id'] as String?;
    if (scopeId != null && scopeType == 'conversation') {
    } else if (scopeId != null && scopeType == 'group') {
    }
    final url = await signedUrl(asset['storage_path'] as String);
    final http = HttpClient();
    File? output;
    IOSink? sink;
    try {
      final request = await http.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) throw HttpException('Download failed (${response.statusCode}).');
      final directory = await getApplicationDocumentsDirectory();
      final downloads = Directory('${directory.path}/Connectly Downloads');
      if (!await downloads.exists()) await downloads.create(recursive: true);
      final safeName = (asset['file_name'] as String).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      output = File('${downloads.path}/${DateTime.now().millisecondsSinceEpoch}_$safeName');
      sink = output.openWrite();
      var received = 0;
      final total = response.contentLength;
      await for (final chunk in response) { sink.add(chunk); received += chunk.length; if (total > 0) onProgress?.call(received / total); }
      await sink.flush(); await sink.close(); sink = null; onProgress?.call(1);
      final prefs=await SharedPreferences.getInstance(); final key='connectly.downloads.$uid'; final history=(prefs.getStringList(key)??[]).toList(); history.insert(0,jsonEncode({'path':output.path,'name':asset['file_name'],'size':asset['file_size'],'downloaded_at':DateTime.now().toIso8601String()})); await prefs.setStringList(key,history.take(200).toList());
      return output.path;
    } catch (_) {
      if (sink != null) await sink.close();
      if (output != null && await output.exists()) await output.delete();
      rethrow;
    } finally { http.close(force: true); }
  }



  Future<List<Map<String,dynamic>>> downloadHistory() async {
    final prefs=await SharedPreferences.getInstance(); final raw=prefs.getStringList('connectly.downloads.$uid')??[]; final rows=<Map<String,dynamic>>[];
    for(final item in raw){try{final row=jsonDecode(item) as Map<String,dynamic>; if(await File(row['path'] as String).exists()) rows.add(row);}catch(_){}}
    return rows;
  }
  Future<void> deleteDownload(Map<String,dynamic> item) async {
    final file=File(item['path'] as String); if(await file.exists()) await file.delete();
    final prefs=await SharedPreferences.getInstance(); final key='connectly.downloads.$uid'; final rows=prefs.getStringList(key)??[]; rows.removeWhere((raw){try{return (jsonDecode(raw) as Map)['path']==item['path'];}catch(_){return false;}}); await prefs.setStringList(key,rows);
  }

  Future<void> deleteAsset(Map<String, dynamic> asset) async {
    await client.storage.from(bucket).remove([asset['storage_path'] as String]);
    await client.from('media_assets').delete().eq('id', asset['id']).eq('owner_id', uid);
  }
}

Uint8List _compressImage(Map<String, Object> input) {
  final bytes = input['bytes'] as Uint8List;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  final maxDimension = input['maxDimension'] as int;
  final resized = decoded.width > maxDimension || decoded.height > maxDimension
      ? img.copyResize(decoded, width: decoded.width >= decoded.height ? maxDimension : null, height: decoded.height > decoded.width ? maxDimension : null, interpolation: img.Interpolation.average)
      : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: input['quality'] as int));
}
