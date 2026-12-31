import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

typedef LocalRecord = Map<String, dynamic>;

/// Each record is authenticated with its bucket and id. The key is kept in
/// Android Keystore through flutter_secure_storage, outside the database.
class LocalStore {
  LocalStore._();
  static final instance = LocalStore._();
  static const buckets = {
    'activities',
    'plans',
    'occurrences',
    'sessions',
    'reviews',
    'usage',
    'settings',
  };
  static const _keyName = 'dream_force_pro_database_key_v1';
  final _cipher = AesGcm.with256bits();
  final _secure = const FlutterSecureStorage();
  Future<Database>? _opening;
  SecretKey? _key;
  Future<void> _tail = Future.value();

  Future<T> exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Database> get database => _opening ??= _open().catchError((Object e) {
    _opening = null;
    throw e;
  });

  Future<Database> _open() async {
    final dbPath = path.join(await getDatabasesPath(), 'dream_force_pro_v1.db');
    var encoded = await _secure.read(key: _keyName);
    if (encoded == null) {
      if (await databaseExists(dbPath)) {
        throw StateError(
          'The local encryption key is missing. Restore a backup after clearing app storage.',
        );
      }
      final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
      encoded = base64Encode(bytes);
      await _secure.write(key: _keyName, value: encoded);
    }
    _key = SecretKey(base64Decode(encoded));
    return openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE records (bucket TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(bucket,id))',
        );
      },
    );
  }

  List<int> _aad(String bucket, String id) => utf8.encode('$bucket/$id');

  Future<String> _encrypt(String bucket, String id, LocalRecord record) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(record)),
      secretKey: _key!,
      aad: _aad(bucket, id),
    );
    return jsonEncode({
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    });
  }

  Future<LocalRecord> _decrypt(String bucket, String id, String payload) async {
    final box = jsonDecode(payload) as Map<String, dynamic>;
    final clear = await _cipher.decrypt(
      SecretBox(
        base64Decode(box['c'] as String),
        nonce: base64Decode(box['n'] as String),
        mac: Mac(base64Decode(box['m'] as String)),
      ),
      secretKey: _key!,
      aad: _aad(bucket, id),
    );
    return jsonDecode(utf8.decode(clear)) as LocalRecord;
  }

  Future<List<LocalRecord>> all(String bucket) async {
    final db = await database;
    final rows = await db.query(
      'records',
      where: 'bucket = ?',
      whereArgs: [bucket],
    );
    return [
      for (final row in rows)
        await _decrypt(bucket, row['id'] as String, row['payload'] as String),
    ];
  }

  Future<List<LocalRecord>> range(
    String bucket,
    String start,
    String end,
  ) async {
    final db = await database;
    final rows = await db.query(
      'records',
      where: 'bucket = ? AND id >= ? AND id < ?',
      whereArgs: [bucket, start, end],
    );
    return [
      for (final row in rows)
        await _decrypt(bucket, row['id'] as String, row['payload'] as String),
    ];
  }

  Future<void> putMany(String bucket, Map<String, LocalRecord> records) async {
    if (records.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final entry in records.entries) {
      batch.insert('records', {
        'bucket': bucket,
        'id': entry.key,
        'payload': await _encrypt(bucket, entry.key, entry.value),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<LocalRecord?> get(String bucket, String id) async {
    final db = await database;
    final rows = await db.query(
      'records',
      where: 'bucket = ? AND id = ?',
      whereArgs: [bucket, id],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : _decrypt(bucket, id, rows.first['payload'] as String);
  }

  Future<void> put(String bucket, String id, LocalRecord record) async {
    final db = await database;
    await db.insert('records', {
      'bucket': bucket,
      'id': id,
      'payload': await _encrypt(bucket, id, record),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> remove(String bucket, String id) async {
    await (await database).delete(
      'records',
      where: 'bucket = ? AND id = ?',
      whereArgs: [bucket, id],
    );
  }

  Future<Map<String, Map<String, LocalRecord>>> snapshot() async {
    final db = await database;
    final rows = await db.query('records');
    final result = <String, Map<String, LocalRecord>>{};
    for (final row in rows) {
      final bucket = row['bucket'] as String;
      final id = row['id'] as String;
      (result[bucket] ??= {})[id] = await _decrypt(
        bucket,
        id,
        row['payload'] as String,
      );
    }
    return result;
  }

  Future<void> replace(Map<String, Map<String, LocalRecord>> data) async {
    final db = await database;
    final rows = <Map<String, Object?>>[];
    for (final bucket in data.entries) {
      if (!buckets.contains(bucket.key)) {
        throw const FormatException('Unknown backup category');
      }
      for (final record in bucket.value.entries) {
        rows.add({
          'bucket': bucket.key,
          'id': record.key,
          'payload': await _encrypt(bucket.key, record.key, record.value),
        });
      }
    }
    await db.transaction((txn) async {
      await txn.delete('records');
      final batch = txn.batch();
      for (final row in rows) {
        batch.insert('records', row);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> deleteHistory() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'records',
        where: 'bucket IN (?, ?, ?, ?)',
        whereArgs: ['sessions', 'reviews', 'usage', 'occurrences'],
      );
    });
  }
}
