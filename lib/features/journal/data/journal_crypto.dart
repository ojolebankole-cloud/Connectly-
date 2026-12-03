import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Device-only key management and authenticated encryption for journal files.
/// Keys are never stored beside the encrypted database or attachments.
class JournalCrypto {
  JournalCrypto._();
  static final JournalCrypto instance = JournalCrypto._();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final AesGcm _aes = AesGcm.with256bits();
  final Map<String, SecretKey> _keys = <String, SecretKey>{};
  final Random _random = Random.secure();

  String _scope(String userId) => base64Url.encode(utf8.encode(userId)).replaceAll('=', '');
  String _keyName(String userId, String purpose) => 'connectly_journal_${purpose}_${_scope(userId)}';

  Future<String> databaseKey(String userId, {required bool mayCreate}) async {
    final name = _keyName(userId, 'sqlcipher_key');
    var key = await _storage.read(key: name);
    if (key == null) {
      if (!mayCreate) throw StateError('The secure Journal database key is missing. The encrypted journal was not changed.');
      key = _randomHex(32);
      await _storage.write(key: name, value: key);
    }
    return key;
  }

  Future<SecretKey> _attachmentKey(String userId) async {
    final cached = _keys[userId];
    if (cached != null) return cached;
    final name = _keyName(userId, 'attachment_key');
    var encoded = await _storage.read(key: name);
    if (encoded == null) {
      final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
      encoded = base64Encode(bytes);
      await _storage.write(key: name, value: encoded);
    }
    final key = SecretKey(base64Decode(encoded));
    _keys[userId] = key;
    return key;
  }

  String _randomHex(int bytes) => List<String>.generate(bytes, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  static const int _chunkSize = 1024 * 1024;

  /// Chunked authenticated file encryption. Each 1 MiB chunk has its own
  /// nonce and AAD, so large files never need to be loaded into RAM at once.
  /// C4JE1 remains readable for files encrypted by earlier app versions.
  Future<File> encryptAttachment(String userId, String attachmentId, File source, String encryptedPath) async {
    final secret = await _attachmentKey(userId);
    final sourceHandle = await source.open();
    final target = File(encryptedPath);
    await target.parent.create(recursive: true);
    final output = await target.open(mode: FileMode.write);
    try {
      final length = await source.length();
      final header = ByteData(12)..setUint32(0, _chunkSize, Endian.big)..setUint64(4, length, Endian.big);
      await output.writeFrom(<int>[...utf8.encode('C4JE2'), ...header.buffer.asUint8List()]);
      var index = 0;
      while (true) {
        final plain = await sourceHandle.read(_chunkSize);
        if (plain.isEmpty) break;
        final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
        final box = await _aes.encrypt(plain, secretKey: secret, nonce: nonce, aad: utf8.encode('$userId:$attachmentId:$index'));
        final size = ByteData(4)..setUint32(0, plain.length, Endian.big);
        await output.writeFrom(<int>[...size.buffer.asUint8List(), ...nonce, ...box.mac.bytes, ...box.cipherText]);
        index++;
      }
      await output.flush();
    } catch (_) {
      try { await output.close(); } catch (_) {}
      try { await sourceHandle.close(); } catch (_) {}
      try { if (await target.exists()) await target.delete(); } catch (_) {}
      rethrow;
    }
    await output.close();
    await sourceHandle.close();
    return target;
  }

  /// Compatibility helper for byte-backed callers. New large-file paths use
  /// encryptAttachment directly so the input is streamed from disk.
  Future<File> encryptBytes(String userId, String attachmentId, List<int> plain, String encryptedPath) async {
    final temp = await getTemporaryDirectory();
    final scope = base64Url.encode(utf8.encode(userId)).replaceAll('=', '');
    final source = File(p.join(temp.path, 'connectly_journal_decrypted', scope, 'sync-staging', 'journal_encrypt_${_randomHex(12)}.tmp'));
    await source.parent.create(recursive: true);
    await source.writeAsBytes(plain, flush: true);
    try { return await encryptAttachment(userId, attachmentId, source, encryptedPath); }
    finally { try { await source.delete(); } catch (_) {} }
  }

  Future<void> decryptAttachmentToFile(String userId, String attachmentId, File encryptedFile, File outputFile) async {
    final handle = await encryptedFile.open();
    try {
      final magic = await handle.read(5);
      if (String.fromCharCodes(magic) == 'C4JE1') {
        final bytes = await encryptedFile.readAsBytes();
        final clear = await _decryptLegacyBytes(userId, attachmentId, bytes);
        await outputFile.parent.create(recursive: true);
        await outputFile.writeAsBytes(clear, flush: true);
        return;
      }
      if (String.fromCharCodes(magic) != 'C4JE2') throw const FormatException('Journal attachment is not in the encrypted format.');
      final header = await _readExact(handle, 12);
      final headerData = ByteData.sublistView(Uint8List.fromList(header));
      final chunkSize = headerData.getUint32(0, Endian.big);
      final expectedLength = headerData.getUint64(4, Endian.big);
      if (chunkSize == 0 || chunkSize > 4 * 1024 * 1024 || expectedLength > 1024 * 1024 * 1024) {
        throw const FormatException('Journal attachment encryption header is invalid.');
      }
      final secret = await _attachmentKey(userId);
      await outputFile.parent.create(recursive: true);
      final output = await outputFile.open(mode: FileMode.write);
      var total = 0;
      var index = 0;
      try {
        while (total < expectedLength) {
          final lengthBytes = await _readExact(handle, 4);
          final length = ByteData.sublistView(Uint8List.fromList(lengthBytes)).getUint32(0, Endian.big);
          if (length == 0 || length > chunkSize || total + length > expectedLength) throw const FormatException('Journal attachment chunk is invalid.');
          final nonce = await _readExact(handle, 12);
          final mac = await _readExact(handle, 16);
          final cipherText = await _readExact(handle, length);
          final clear = await _aes.decrypt(
            SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
            secretKey: secret,
            aad: utf8.encode('$userId:$attachmentId:$index'),
          );
          if (clear.length != length) throw const FormatException('Journal attachment chunk length mismatch.');
          await output.writeFrom(clear);
          total += clear.length;
          index++;
        }
        if (await handle.read(1).then((value) => value.isNotEmpty)) throw const FormatException('Journal attachment contains trailing data.');
        if (total != expectedLength) throw const FormatException('Journal attachment length mismatch.');
        await output.flush();
      } catch (_) {
        await output.close();
        try { await outputFile.delete(); } catch (_) {}
        rethrow;
      }
      await output.close();
    } finally {
      await handle.close();
    }
  }

  Future<List<int>> _readExact(RandomAccessFile file, int count) async {
    final result = <int>[];
    while (result.length < count) {
      final part = await file.read(count - result.length);
      if (part.isEmpty) throw const FormatException('Journal attachment is truncated.');
      result.addAll(part);
    }
    return result;
  }

  Future<Uint8List> decryptAttachmentBytes(String userId, String attachmentId, File encryptedFile) async {
    final handle = await encryptedFile.open();
    final magic = await handle.read(5);
    await handle.close();
    if (String.fromCharCodes(magic) == 'C4JE2') {
      final temp = await getTemporaryDirectory();
      final scope = base64Url.encode(utf8.encode(userId)).replaceAll('=', '');
      final output = File(p.join(temp.path, 'connectly_journal_decrypted', scope, 'sync-staging', 'journal_decrypt_${_randomHex(12)}.tmp'));
      try { await decryptAttachmentToFile(userId, attachmentId, encryptedFile, output); return await output.readAsBytes(); }
      finally { try { await output.delete(); } catch (_) {} }
    }
    return _decryptLegacyBytes(userId, attachmentId, await encryptedFile.readAsBytes());
  }

  Future<Uint8List> _decryptLegacyBytes(String userId, String attachmentId, List<int> bytes) async {
    final magic = utf8.encode('C4JE1');
    if (bytes.length < magic.length + 12 + 16 || !_startsWith(bytes, magic)) {
      throw const FormatException('Journal attachment is not in the encrypted format.');
    }
    final nonce = bytes.sublist(5, 17);
    final mac = Mac(bytes.sublist(17, 33));
    final cipherText = bytes.sublist(33);
    final clear = await _aes.decrypt(SecretBox(cipherText, nonce: nonce, mac: mac), secretKey: await _attachmentKey(userId), aad: utf8.encode('$userId:$attachmentId'));
    return Uint8List.fromList(clear);
  }

  Future<File> materializeAttachment(String userId, String attachmentId, String name, File encryptedFile) async {
    final temp = await getTemporaryDirectory();
    final safeName = p.basename(name).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final output = File(p.join(temp.path, 'connectly_journal_decrypted', _scope(userId), attachmentId, safeName));
    await decryptAttachmentToFile(userId, attachmentId, encryptedFile, output);
    return output;
  }

  Future<void> clearAttachmentCache(String userId, String attachmentId) async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'connectly_journal_decrypted', _scope(userId), attachmentId));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> clearDecryptedCache() async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'connectly_journal_decrypted'));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> deleteUserKeys(String userId) async {
    _keys.remove(userId);
    await _storage.delete(key: _keyName(userId, 'sqlcipher_key'));
    await _storage.delete(key: _keyName(userId, 'attachment_key'));
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'connectly_journal_decrypted', _scope(userId)));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  bool _startsWith(List<int> bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) { if (bytes[i] != prefix[i]) return false; }
    return true;
  }
}
