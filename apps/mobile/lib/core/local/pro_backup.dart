import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dream_force/core/local/local_store.dart';
import 'package:file_picker/file_picker.dart';

class ProBackup {
  static const _format = 'dream-force-pro-backup';
  static const _aad = 'dream-force-pro-backup-v1';
  static const maxBytes = 64 * 1024 * 1024;
  final _cipher = AesGcm.with256bits();
  final _kdf = Argon2id(
    memory: 65536,
    parallelism: 1,
    iterations: 3,
    hashLength: 32,
  );

  Future<SecretKey> _derive(String password, List<int> salt) =>
      _kdf.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  Future<Uint8List> encrypt(
    Map<String, Map<String, LocalRecord>> data,
    String password,
  ) async {
    if (password.length < 12) {
      throw const FormatException('Use a password of at least 12 characters.');
    }
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final key = await _derive(password, salt);
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(data)),
      secretKey: key,
      aad: utf8.encode(_aad),
    );
    final bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': _format,
          'version': 1,
          'salt': base64Encode(salt),
          'nonce': base64Encode(box.nonce),
          'ciphertext': base64Encode(box.cipherText),
          'mac': base64Encode(box.mac.bytes),
        }),
      ),
    );
    if (bytes.length > maxBytes) {
      throw const FormatException('Backup exceeds the 64 MB limit.');
    }
    return bytes;
  }

  Future<Map<String, Map<String, LocalRecord>>> decrypt(
    Uint8List bytes,
    String password,
  ) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('Backup exceeds the 64 MB limit.');
    }
    final envelope = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (envelope['format'] != _format || envelope['version'] != 1) {
      throw const FormatException('Unsupported backup format.');
    }
    final salt = base64Decode(envelope['salt'] as String);
    final nonce = base64Decode(envelope['nonce'] as String);
    final mac = base64Decode(envelope['mac'] as String);
    if (salt.length != 16 || nonce.length != 12 || mac.length != 16) {
      throw const FormatException('Invalid backup.');
    }
    final key = await _derive(password, salt);
    final clear = await _cipher.decrypt(
      SecretBox(
        base64Decode(envelope['ciphertext'] as String),
        nonce: nonce,
        mac: Mac(mac),
      ),
      secretKey: key,
      aad: utf8.encode(_aad),
    );
    final decoded = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    final result = <String, Map<String, LocalRecord>>{};
    for (final bucket in decoded.entries) {
      if (!LocalStore.buckets.contains(bucket.key) || bucket.value is! Map) {
        throw const FormatException('Invalid backup category.');
      }
      final records = <String, LocalRecord>{};
      for (final record in (bucket.value as Map<String, dynamic>).entries) {
        if (record.key.isEmpty ||
            record.key.length > 512 ||
            record.value is! Map) {
          throw const FormatException('Invalid backup record.');
        }
        records[record.key] = Map<String, dynamic>.from(record.value as Map);
      }
      result[bucket.key] = records;
    }
    return result;
  }

  Future<bool> exportFile(String password) async {
    final store = LocalStore.instance;
    final snapshot = await store.exclusive(store.snapshot);
    final bytes = await encrypt(snapshot, password);
    final destination = await FilePicker.platform.saveFile(
      fileName: 'dream-force-pro.dfbackup',
      bytes: bytes,
    );
    return destination != null;
  }

  Future<Uint8List?> pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      withData: true,
      allowMultiple: false,
    );
    if (result == null) return null;
    final file = result.files.single;
    if (file.size > maxBytes || file.bytes == null) {
      throw const FormatException('Backup is too large or could not be read.');
    }
    return file.bytes;
  }

  Future<void> restore(Map<String, Map<String, LocalRecord>> data) {
    final store = LocalStore.instance;
    return store.exclusive(() => store.replace(data));
  }
}
