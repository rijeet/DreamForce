import 'dart:convert';

import 'package:dream_force/core/local/pro_mode.dart';

import 'package:dream_force/features/activities/domain/activity_draft.dart';
import 'package:dream_force/features/activities/presentation/create_activity_screen.dart';
import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';
import 'package:dream_force/features/profile/presentation/notification_settings_card.dart';
import 'package:dream_force/features/timer/domain/focus_session.dart';
import 'package:dream_force/features/timer/presentation/session_complete_screen.dart';
import 'package:dream_force/features/timer/presentation/timer_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

FocusSession _session({int minutes = 30}) => FocusSession(
  ActivityDraft(name: 'Study', icon: Icons.bolt, plannedMinutes: minutes),
  remoteId: 'session',
  phaseTargetEndAt: DateTime.now().add(const Duration(minutes: 20)),
);

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUpAll(() => ProMode.overrideForTests = false);
  tearDownAll(() => ProMode.overrideForTests = null);
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => FlutterSecureStorage.setMockInitialValues({
      'dream_force_access_token': 'access',
      'dream_force_refresh_token': 'refresh',
    }),
  );

  test('a failed cancel leaves the session open', () async {
    final session = _session();
    addTearDown(session.dispose);
    await http.runWithClient(
      () => expectLater(session.cancel(), throwsA(isA<AuthApiException>())),
      () => MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(session.status, SessionStatus.running);
  });

  test('cancel retries with the latest version', () async {
    final session = _session();
    addTearDown(session.dispose);
    final versions = <Object?>[];
    await http.runWithClient(
      session.cancel,
      () => MockClient((request) async {
        if (request.method == 'GET') {
          return _json({'status': 'running', 'version': 4});
        }
        final version = (jsonDecode(request.body) as Map)['expectedVersion'];
        versions.add(version);
        return version == 4
            ? _json({'version': 5})
            : _json({'code': 'VERSION_STALE'}, 412);
      }),
    );
    expect(versions, [1, 4]);
    expect(session.status, SessionStatus.cancelled);
  });

  test('cancel accepts one that already reached the server', () async {
    final session = _session();
    addTearDown(session.dispose);
    await http.runWithClient(
      session.cancel,
      () => MockClient(
        (request) async => request.method == 'GET'
            ? _json({'status': 'cancelled', 'version': 2})
            : _json({'code': 'VERSION_STALE'}, 412),
      ),
    );
    expect(session.status, SessionStatus.cancelled);
  });

  testWidgets('a failed delete shows the error and offers Retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _session();
    var attempts = 0;
    await tester.pumpWidget(
      _app(
        TimerScreen(
          session: session,
          onDelete: () async {
            attempts++;
            if (attempts == 1) throw const AuthApiException('No connection.');
          },
        ),
      ),
    );
    await tester.tap(find.text('Delete session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete session').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });

  testWidgets('90 minutes reports two blocks, 80 and 10 minutes', (
    tester,
  ) async {
    final session = _session(minutes: 90);
    await tester.pumpWidget(
      _app(
        SessionCompleteScreen(
          session: session,
          onDone: () {},
          onStartAnother: () {},
        ),
      ),
    );
    expect(find.text('2 focus blocks and 2 breaks.'), findsOneWidget);
    expect(find.text('80 min'), findsWidgets);
    expect(find.text('10 min'), findsWidgets);
    session.dispose();
  });

  testWidgets('a failed activity save is shown, without a seconds unit', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        CreateActivityScreen(
          onBack: () {},
          onSave: (_) async => throw const AuthApiException('Not saved.'),
        ),
      ),
    );
    expect(find.text('Sec'), findsNothing);
    await tester.enterText(find.byType(TextFormField), 'Deep work');
    await tester.tap(find.text('Save activity'));
    await tester.pumpAndSettle();
    expect(find.text('Not saved.'), findsOneWidget);
    expect(find.text('Save activity'), findsOneWidget);
  });

  testWidgets('a notification choice is saved and applied to the phone', (
    tester,
  ) async {
    const channel = MethodChannel('dream_force/session_media');
    final applied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'applyNotificationSettings') {
        applied.add(call.arguments);
      }
      return call.method == 'hasNotificationPermission' ? true : null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    var fail = false;
    final sent = <Object?>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          _app(
            const SingleChildScrollView(
              child: NotificationSettingsCard(profile: {'soundEnabled': true}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sound'));
        await tester.pumpAndSettle();
        fail = true;
        await tester.tap(find.text('Vibration'));
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        sent.add((jsonDecode(request.body) as Map)['settings']);
        return fail ? _json({'code': 'INTERNAL_ERROR'}, 500) : _json({});
      }),
    );
    expect(sent.first, {'soundEnabled': false});
    expect(applied, [
      {'phaseAlerts': true, 'sound': false, 'vibration': true},
    ]);
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    final vibration = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Vibration'),
    );
    expect(vibration.value, isTrue);
  });
}
