import 'dart:convert';
import 'dart:math';

import 'package:dream_force/core/local/local_store.dart';
import 'package:dream_force/core/platform/device_settings.dart';
import 'package:http/http.dart' as http;

/// Pro's on-device implementation of the data operations used by the UI.
/// No HTTP client or account credentials are used here.
class ProLocalApi {
  ProLocalApi._();
  static final instance = ProLocalApi._();
  final store = LocalStore.instance;

  String _id() => List<int>.generate(
    16,
    (_) => Random.secure().nextInt(256),
  ).map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  String _iso(DateTime d) => d.toUtc().toIso8601String();
  DateTime _now() => DateTime.now();
  LocalRecord _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : {};
  List<LocalRecord> _list(Object? value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : [];
  http.Response _response(Object? value, [int status = 200]) => http.Response(
    jsonEncode(value),
    status,
    headers: {'content-type': 'application/json'},
  );
  http.Response _error(String code, [int status = 404]) =>
      _response({'code': code}, status);

  Future<http.Response> request(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) => store.exclusive(
    () => _dispatch(
      method,
      Uri.parse(path),
      _map(body),
      idempotencyKey: idempotencyKey,
    ),
  );

  Future<bool> captureUsage({String period = 'day'}) async {
    final summary = await DeviceSettings.getScreenTime(period);
    if (!summary.hasPermission) return false;
    if (summary.dailyUsage.isEmpty) return true;
    await request(
      'PUT',
      '/v1/me/screen-time',
      body: {
        'queriedAt': summary.queriedAt,
        'rows': [
          for (final day in summary.dailyUsage)
            for (final app in day.apps)
              if (app.usageSeconds > 0)
                {
                  'localDate': day.localDate,
                  'timezoneId': summary.timezoneId,
                  'packageName': app.packageName,
                  'appLabel': app.appLabel,
                  'usageSeconds': app.usageSeconds,
                },
        ],
      },
    );
    return true;
  }

  Future<http.Response> _dispatch(
    String method,
    Uri uri,
    LocalRecord body, {
    String? idempotencyKey,
  }) async {
    final parts = uri.pathSegments;
    final query = uri.queryParameters;
    if (parts.length < 2 || parts.first != 'v1') return _error('NOT_FOUND');
    final resource = parts[1];
    if (resource == 'me') {
      if (parts.length == 2) {
        final profile = <String, dynamic>{
          'displayName': 'Local profile',
          'timezone': 'Asia/Dhaka',
          'country': 'Bangladesh',
          'screenTimeSyncEnabled': true,
          'phaseNotificationsEnabled': true,
          'soundEnabled': true,
          'vibrationEnabled': true,
          'accountStatus': 'active',
          ...?await store.get('settings', 'profile'),
        };
        if (method == 'PATCH') {
          profile.addAll(_map(body['profile']));
          profile.addAll(_map(body['settings']));
          profile['screenTimeSyncEnabled'] = true;
          await store.put('settings', 'profile', profile);
        }
        return _response(profile);
      }
      if (parts[2] == 'screen-time') {
        if (method == 'PUT') {
          final incoming = _list(body['rows']);
          if (incoming.isNotEmpty) {
            final dates = incoming.map((r) => r['localDate'] as String).toList()
              ..sort();
            final existing = await store.range(
              'usage',
              dates.first,
              '${dates.last}~',
            );
            String key(LocalRecord row) =>
                '${row['localDate']}|${row['packageName']}';
            final saved = {for (final row in existing) key(row): row};
            final changes = <String, LocalRecord>{};
            for (final row in incoming) {
              final id = key(row);
              final old = changes[id] ?? saved[id];
              // Android can drop an uninstalled package from a later query.
              if ((old?['usageSeconds'] as int? ?? -1) >=
                  (row['usageSeconds'] as int? ?? 0)) {
                continue;
              }
              final label = row['appLabel'] == row['packageName']
                  ? (old?['appLabel'] ?? row['appLabel'])
                  : row['appLabel'];
              changes[id] = {
                ...row,
                'appLabel': label,
                'queriedAt': body['queriedAt'],
              };
            }
            await store.putMany('usage', changes);
          }
          return _response({'queriedAt': body['queriedAt']});
        }
        final period = query['period'] ?? 'day';
        final bounds = _bounds(period, int.tryParse(query['year'] ?? ''));
        final rows = await store.range('usage', bounds.$1, bounds.$2);
        final apps = <String, LocalRecord>{};
        final days = <String, int>{};
        String? updated;
        for (final row in rows) {
          final pkg = row['packageName'] as String;
          final seconds = row['usageSeconds'] as int? ?? 0;
          final app = apps.putIfAbsent(
            pkg,
            () => {
              'packageName': pkg,
              'appLabel': row['appLabel'],
              'usageSeconds': 0,
            },
          );
          app['usageSeconds'] = (app['usageSeconds'] as int) + seconds;
          final day = row['localDate'] as String;
          days[day] = (days[day] ?? 0) + seconds;
          final time = row['queriedAt'] as String?;
          if (time != null &&
              (updated == null || time.compareTo(updated) > 0)) {
            updated = time;
          }
        }
        final sorted = apps.values.toList()
          ..sort(
            (a, b) =>
                (b['usageSeconds'] as int).compareTo(a['usageSeconds'] as int),
          );
        return _response({
          'period': period,
          'startDate': bounds.$1,
          'endDate': bounds.$2,
          'updatedAt': updated,
          'apps': sorted,
          'totalUsageSeconds': days.values.fold<int>(0, (a, b) => a + b),
          'days': [
            for (final e in days.entries)
              {'date': e.key, 'usageSeconds': e.value},
          ],
        });
      }
      return _error('NOT_FOUND');
    }
    if (resource == 'activity-templates') {
      if (method == 'GET') return _response(await store.all('activities'));
      if (method == 'POST') {
        final id = _id();
        final row = {...body, 'id': id, 'version': 1, 'isBuiltin': false};
        await store.put('activities', id, row);
        return _response(row, 201);
      }
      if (parts.length == 3) {
        final id = parts[2];
        final row = await store.get('activities', id);
        if (row == null) return _error('ACTIVITY_NOT_FOUND');
        if (method == 'DELETE') {
          await store.remove('activities', id);
          return _response(null);
        }
        row.addAll(body);
        row['version'] = (row['version'] as int? ?? 1) + 1;
        await store.put('activities', id, row);
        return _response(row);
      }
    }
    if (resource == 'plans') {
      if (parts.length == 3 && parts[2] == 'current' && method == 'GET') {
        final plans = await store.all('plans');
        final plan = plans.isEmpty ? null : plans.first;
        final templates = await store.all('activities');
        final day = query['localDate'] ?? _date(_now());
        final weekday = DateTime.parse(day).weekday;
        final occurrences = <LocalRecord>[];
        if (plan != null) {
          for (final entry in _list(
            plan['entries'],
          ).where((e) => e['weekday'] == weekday)) {
            final template = templates
                .where((t) => t['id'] == entry['templateId'])
                .firstOrNull;
            if (template == null) continue;
            final id = '$day|${entry['id']}';
            final saved = await store.get('occurrences', id);
            final row = <String, dynamic>{
              'id': id,
              'localDate': day,
              'timezone': plan['timezone'],
              'localStartTime': entry['localStartTime'],
              'plannedMinutes':
                  entry['plannedMinutesOverride'] ?? template['plannedMinutes'],
              'name': template['name'],
              'iconKey': template['iconKey'],
              'category': template['category'],
              'templateId': template['id'],
              'state': 'scheduled',
              'displayState': 'scheduled',
              ...?saved,
            };
            occurrences.add(row);
          }
        }
        return _response({
          'plan': plan,
          'templates': templates,
          'occurrences': occurrences,
        });
      }
      if (method == 'POST') {
        final id = _id();
        final row = {
          ...body,
          'id': id,
          'version': 1,
          'entries': _entries(body['entries']),
        };
        await store.put('plans', id, row);
        return _response(row, 201);
      }
      if (method == 'PUT' && parts.length == 3) {
        final row = await store.get('plans', parts[2]);
        if (row == null) return _error('PLAN_NOT_FOUND');
        row.addAll(body);
        row['entries'] = _entries(body['entries']);
        row['version'] = (row['version'] as int? ?? 1) + 1;
        await store.put('plans', parts[2], row);
        return _response(row);
      }
    }
    if (resource == 'plan-occurrences') {
      if (method == 'GET') {
        final response = await _dispatch(
          'GET',
          Uri.parse(
            '/v1/plans/current?localDate=${query['localDate'] ?? _date(_now())}',
          ),
          {},
        );
        return _response(
          (jsonDecode(response.body) as LocalRecord)['occurrences'],
        );
      }
      if (method == 'PATCH' && parts.length == 3) {
        final row = {
          'id': parts[2],
          'state': body['state'],
          'displayState': body['state'],
        };
        await store.put('occurrences', parts[2], row);
        return _response(row);
      }
    }
    if (resource == 'daily-reviews' && parts.length == 3) {
      final id = parts[2];
      if (method == 'GET') return _response(await store.get('reviews', id));
      if (method == 'DELETE') {
        await store.remove('reviews', id);
        return _response(null);
      }
      if (method == 'PUT') {
        final old = await store.get('reviews', id);
        final row = {
          ...body,
          'localDate': id,
          'version': (old?['version'] as int? ?? 0) + 1,
        };
        await store.put('reviews', id, row);
        return _response(row);
      }
    }
    if (resource == 'sessions') {
      if (parts.length == 3 && parts[2] == 'current') {
        for (final row in await store.all('sessions')) {
          await _advance(row);
          if (row['status'] == 'running' || row['status'] == 'paused') {
            return _sessionResponse(row);
          }
        }
        return _response(null);
      }
      if (parts.length == 2 && method == 'POST') {
        if (idempotencyKey != null) {
          final previous = await store.get(
            'settings',
            'session-key|$idempotencyKey',
          );
          if (previous != null) {
            final existing = await store.get(
              'sessions',
              previous['id'] as String,
            );
            if (existing != null) {
              await _advance(existing);
              return _sessionResponse(existing);
            }
          }
        }
        for (final row in await store.all('sessions')) {
          await _advance(row);
          if (row['status'] == 'running' || row['status'] == 'paused') {
            return _error('OPEN_SESSION_EXISTS', 409);
          }
        }
        final minutes = body['plannedMinutes'] as int? ?? 25;
        if (minutes < 1 || minutes > 480) {
          return _error('INVALID_DURATION', 400);
        }
        final phases = _focusPhaseSeconds(minutes);
        final now = _now();
        final id = _id();
        final row = {
          ...body,
          'id': id,
          'status': 'running',
          'version': 1,
          'currentPhaseIndex': 0,
          'phaseSeconds': phases,
          'startedAt': _iso(now),
          'phaseTargetEndAt': _iso(now.add(Duration(seconds: phases.first))),
          'actualFocusSeconds': 0,
          'actualRestSeconds': 0,
        };
        await store.put('sessions', id, row);
        if (idempotencyKey != null) {
          await store.put('settings', 'session-key|$idempotencyKey', {
            'id': id,
          });
        }
        if (body['planOccurrenceId'] is String) {
          final occurrence = body['planOccurrenceId'] as String;
          await store.put('occurrences', occurrence, {
            'id': occurrence,
            'state': 'started',
            'displayState': 'started',
          });
        }
        return _sessionResponse(row, 201);
      }
      if (parts.length >= 3) {
        final row = await store.get('sessions', parts[2]);
        if (row == null) return _error('SESSION_NOT_FOUND');
        await _advance(row);
        if (parts.length == 4 && parts[3] == 'events' && method == 'POST') {
          if (body['expectedVersion'] != row['version']) {
            return _error('VERSION_STALE', 409);
          }
          final now = _now();
          final event = body['eventType'];
          if (event == 'pause' && row['status'] == 'running') {
            row['pausedAt'] = _iso(now);
            row['remainingMs'] = DateTime.parse(
              row['phaseTargetEndAt'] as String,
            ).difference(now).inMilliseconds.clamp(0, 999999999);
            row['status'] = 'paused';
          } else if (event == 'resume' && row['status'] == 'paused') {
            row['phaseTargetEndAt'] = _iso(
              now.add(Duration(milliseconds: row['remainingMs'] as int)),
            );
            row['pausedAt'] = null;
            row['status'] = 'running';
          } else if (event == 'cancel' &&
              (row['status'] == 'running' || row['status'] == 'paused')) {
            final phases = (row['phaseSeconds'] as List).cast<int>();
            final index = row['currentPhaseIndex'] as int;
            final remaining = row['status'] == 'paused'
                ? row['remainingMs'] as int
                : DateTime.parse(row['phaseTargetEndAt'] as String)
                      .difference(now)
                      .inMilliseconds;
            final elapsed = (phases[index] - (remaining / 1000).round()).clamp(
              0,
              phases[index],
            );
            final key = index.isEven
                ? 'actualFocusSeconds'
                : 'actualRestSeconds';
            row[key] = (row[key] as int? ?? 0) + elapsed;
            row['status'] = 'cancelled';
            row['endedAt'] = _iso(now);
            final occurrence = row['planOccurrenceId'] as String?;
            if (occurrence != null) {
              await store.put('occurrences', occurrence, {
                'id': occurrence,
                'state': 'scheduled',
                'displayState': 'scheduled',
              });
            }
          } else {
            return _error('SESSION_TERMINAL', 409);
          }
          row['version'] = (row['version'] as int) + 1;
          await store.put('sessions', parts[2], row);
        }
        return _sessionResponse(row);
      }
    }
    if (resource == 'insights' && parts.length == 3 && parts[2] == 'activity') {
      final period = query['period'] ?? 'day';
      final bounds = _bounds(period, int.tryParse(query['year'] ?? ''));
      final days = <String, LocalRecord>{};
      final categories = <String, LocalRecord>{};
      var total = 0;
      var count = 0;
      for (final row in await store.all('sessions')) {
        await _advance(row);
        final ended = row['endedAt'] as String?;
        if (row['status'] != 'completed' || ended == null) continue;
        final day = _date(DateTime.parse(ended).toLocal());
        if (day.compareTo(bounds.$1) < 0 || day.compareTo(bounds.$2) >= 0) {
          continue;
        }
        final seconds = row['actualFocusSeconds'] as int? ?? 0;
        final bucket = days.putIfAbsent(
          day,
          () => {'date': day, 'focusSeconds': 0, 'completedSessions': 0},
        );
        bucket['focusSeconds'] = (bucket['focusSeconds'] as int) + seconds;
        bucket['completedSessions'] = (bucket['completedSessions'] as int) + 1;
        final name =
            row['category'] as String? ??
            row['name'] as String? ??
            'Uncategorized';
        final cat = categories.putIfAbsent(
          name,
          () => {'name': name, 'focusSeconds': 0, 'completedSessions': 0},
        );
        cat['focusSeconds'] = (cat['focusSeconds'] as int) + seconds;
        cat['completedSessions'] = (cat['completedSessions'] as int) + 1;
        total += seconds;
        count++;
      }
      final dateRows = <LocalRecord>[];
      for (
        var day = DateTime.parse(bounds.$1);
        _date(day).compareTo(bounds.$2) < 0;
        day = DateTime(day.year, day.month, day.day + 1)
      ) {
        final key = _date(day);
        dateRows.add(
          days[key] ?? {'date': key, 'focusSeconds': 0, 'completedSessions': 0},
        );
      }
      return _response({
        'period': period,
        'totalFocusSeconds': total,
        'completedSessions': count,
        'days': dateRows,
        'categories': categories.values.toList(),
      });
    }
    return _error('LOCAL_OPERATION_UNSUPPORTED', 400);
  }

  // Match the API schedule while retaining the stored phases of older sessions.
  List<int> _focusPhaseSeconds(int minutes) {
    final total = minutes * 60;
    if (minutes < 90) {
      final focus = (total * 5 / 6).round();
      return [focus, total - focus];
    }
    final cycles = (total + 2699) ~/ 2700;
    final base = total ~/ cycles;
    final extra = total % cycles;
    final phases = <int>[];
    for (var i = 0; i < cycles; i++) {
      final duration = base + (i < extra ? 1 : 0);
      final focus = (duration * 8 / 9).round();
      phases.addAll([focus, duration - focus]);
    }
    return phases;
  }

  http.Response _sessionResponse(LocalRecord row, [int status = 200]) {
    final seconds = (row['phaseSeconds'] as List).cast<int>();
    return _response({
      ...row,
      'phases': [
        for (var i = 0; i < seconds.length; i++)
          {
            'phaseType': i.isEven ? 'focus' : 'rest',
            'plannedSeconds': seconds[i],
          },
      ],
    }, status);
  }

  List<LocalRecord> _entries(Object? value) => [
    for (final entry in _list(value)) {...entry, 'id': entry['id'] ?? _id()},
  ];

  (String, String) _bounds(String period, int? year) {
    final now = _now();
    final start = switch (period) {
      'week' => DateTime(now.year, now.month, now.day - now.weekday + 1),
      'month' => DateTime(now.year, now.month),
      'year' => DateTime(year ?? now.year),
      _ => DateTime(now.year, now.month, now.day),
    };
    final end = switch (period) {
      'week' => DateTime(start.year, start.month, start.day + 7),
      'month' => DateTime(start.year, start.month + 1),
      'year' => DateTime(start.year + 1),
      _ => DateTime(start.year, start.month, start.day + 1),
    };
    return (_date(start), _date(end));
  }

  Future<void> _advance(LocalRecord row) async {
    if (row['status'] != 'running') return;
    final phases = (row['phaseSeconds'] as List).cast<int>();
    var index = row['currentPhaseIndex'] as int;
    var end = DateTime.parse(row['phaseTargetEndAt'] as String);
    var changed = false;
    while (!end.isAfter(_now()) && row['status'] == 'running') {
      changed = true;
      final key = index.isEven ? 'actualFocusSeconds' : 'actualRestSeconds';
      row[key] = (row[key] as int? ?? 0) + phases[index];
      row['version'] = (row['version'] as int) + 1;
      if (index == phases.length - 1) {
        row['status'] = 'completed';
        row['endedAt'] = _iso(end);
        final occurrence = row['planOccurrenceId'] as String?;
        if (occurrence != null) {
          final old = await store.get('occurrences', occurrence);
          await store.put('occurrences', occurrence, {
            ...?old,
            'id': occurrence,
            'state': 'completed',
            'displayState': 'completed',
          });
        }
      } else {
        index++;
        row['currentPhaseIndex'] = index;
        end = end.add(Duration(seconds: phases[index]));
        row['phaseTargetEndAt'] = _iso(end);
      }
    }
    if (changed) await store.put('sessions', row['id'] as String, row);
  }
}
