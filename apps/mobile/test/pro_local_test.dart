import 'dart:convert';
import 'dart:io';

import 'package:dream_force/core/local/local_store.dart';
import 'package:dream_force/core/local/pro_backup.dart';
import 'package:dream_force/core/local/pro_local_api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = ProLocalApi.instance;
  final store = LocalStore.instance;
  late Directory directory;

  Future<dynamic> request(String method, String path, [Object? body]) async {
    final response = await api.request(method, path, body: body);
    return jsonDecode(response.body);
  }

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    directory = await Directory.systemTemp.createTemp('dream_force_pro_test');
    await databaseFactory.setDatabasesPath(directory.path);
    FlutterSecureStorage.setMockInitialValues({});
    await store.database;
  });

  setUp(() => store.replace({}));

  tearDownAll(() async {
    await (await store.database).close();
    await directory.delete(recursive: true);
  });

  test('activities, weekly plans and reviews persist locally', () async {
    final activity = await request('POST', '/v1/activity-templates', {
      'name': 'Study',
      'plannedMinutes': 30,
      'iconKey': 'study',
    }) as Map;
    final date = DateTime.now();
    final day =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    await request('POST', '/v1/plans', {
      'name': 'Week',
      'timezone': 'Asia/Dhaka',
      'entries': [
        {
          'weekday': date.weekday,
          'templateId': activity['id'],
          'localStartTime': '09:00',
        },
      ],
    });
    final plan =
        await request('GET', '/v1/plans/current?localDate=$day') as Map;
    expect((plan['occurrences'] as List).single['name'], 'Study');
    await request('PUT', '/v1/daily-reviews/$day', {'summary': 'A good day'});
    expect(
      (await request('GET', '/v1/daily-reviews/$day'))['summary'],
      'A good day',
    );
    final db = await store.database;
    final rows = await db.query(
      'records',
      where: 'bucket = ?',
      whereArgs: ['reviews'],
    );
    expect(rows.single['payload'].toString(), isNot(contains('A good day')));
  });

  test(
    'session start is idempotent and pause, resume, cancel persist',
    () async {
      final body = {'name': 'Study', 'plannedMinutes': 30};
      final first = jsonDecode(
        (await api.request(
          'POST',
          '/v1/sessions',
          body: body,
          idempotencyKey: 'start-1',
        )).body,
      ) as Map;
      final retry = jsonDecode(
        (await api.request(
          'POST',
          '/v1/sessions',
          body: body,
          idempotencyKey: 'start-1',
        )).body,
      ) as Map;
      expect(retry['id'], first['id']);
      final path = '/v1/sessions/${first['id']}/events';
      final paused = await request('POST', path, {
        'eventType': 'pause',
        'expectedVersion': 1,
      }) as Map;
      expect(paused['status'], 'paused');
      final resumed = await request('POST', path, {
        'eventType': 'resume',
        'expectedVersion': 2,
      }) as Map;
      expect(resumed['status'], 'running');
      final cancelled = await request('POST', path, {
        'eventType': 'cancel',
        'expectedVersion': 3,
      }) as Map;
      expect(cancelled['status'], 'cancelled');
      expect(await request('GET', '/v1/sessions/current'), isNull);
    },
  );

  test('long sessions use four cycles and preserve stored schedules', () async {
    final session = await request('POST', '/v1/sessions', {
      'name': 'Study',
      'plannedMinutes': 180,
    }) as Map;
    expect(session['phaseSeconds'], [
      2400,
      300,
      2400,
      300,
      2400,
      300,
      2400,
      300,
    ]);
    expect((session['phases'] as List).length, 8);
    await store.put('sessions', session['id'] as String, {
      ...Map<String, dynamic>.from(session),
      'phaseSeconds': [9000, 1800],
    });
    final restored = await request('GET', '/v1/sessions/current') as Map;
    expect((restored['phases'] as List).length, 2);
    expect(restored['phases'][0]['plannedSeconds'], 9000);
  });

  test('screen-time history survives missing or smaller later readings', () async {
    final now = DateTime.now();
    final day =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final row = {
      'localDate': day,
      'timezoneId': 'UTC',
      'packageName': 'example.app',
      'appLabel': 'Example',
      'usageSeconds': 120,
    };
    await request('PUT', '/v1/me/screen-time', {
      'rows': [row],
      'queriedAt': now.toIso8601String(),
    });
    await request('PUT', '/v1/me/screen-time', {
      'rows': [
        {...row, 'usageSeconds': 20},
      ],
    });
    await request('PUT', '/v1/me/screen-time', {'rows': []});
    final result = await request(
      'GET',
      '/v1/me/screen-time?period=day&timezone=Other',
    ) as Map;
    expect(result['totalUsageSeconds'], 120);
    expect((result['apps'] as List).single['appLabel'], 'Example');
  });

  test('encrypted backup authenticates and restores records', () async {
    await store.put('reviews', '2027-01-01', {'summary': 'Private reflection'});
    final backup = ProBackup();
    final bytes = await backup.encrypt(
      await store.snapshot(),
      'a long test password',
    );
    expect(utf8.decode(bytes), isNot(contains('Private reflection')));
    await expectLater(
      backup.decrypt(bytes, 'wrong password'),
      throwsA(anything),
    );
    await store.replace({});
    final restored = await backup.decrypt(bytes, 'a long test password');
    await backup.restore(restored);
    expect(
      (await store.get('reviews', '2027-01-01'))?['summary'],
      'Private reflection',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
