import 'dart:convert';

import 'package:dream_force/core/local/pro_mode.dart';

import 'package:dream_force/app/app.dart';
import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';
import 'package:dream_force/features/auth/domain/legal_content.dart';
import 'package:dream_force/features/auth/presentation/auth_gate.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );

Future<void> _phone(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> _readToEnd(WidgetTester tester) async {
  expect(_button(tester, 'I agree').onPressed, isNull);
  await tester.drag(
    find.byType(SingleChildScrollView),
    const Offset(0, -10000),
  );
  await tester.pumpAndSettle();
  expect(_button(tester, 'I agree').onPressed, isNotNull);
}

void _signedIn() => FlutterSecureStorage.setMockInitialValues({
  'dream_force_access_token': 'access',
  'dream_force_refresh_token': 'refresh',
});

Widget _gate() => MaterialApp(
  home: AuthGate(
    child: (user, _) => Scaffold(body: Text('Home ${user.email}')),
  ),
);

http.Response _profile(String terms) => http.Response(
  jsonEncode({
    'email': 'a@example.com',
    'country': 'Bangladesh',
    'timezone': 'Asia/Dhaka',
    'termsAcceptedVersion': terms,
  }),
  200,
);

void main() {
  setUpAll(() => ProMode.overrideForTests = false);
  tearDownAll(() => ProMode.overrideForTests = null);
  testWidgets('login needs no agreement', (tester) async {
    await _phone(tester);
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const DreamForceApp());
    await tester.pumpAndSettle();

    expect(find.text('Log in'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Today'), findsNothing);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GOOGLE_SERVER_CLIENT_ID'), findsOneWidget);
  });

  testWidgets('create account requires reading to the end', (tester) async {
    await _phone(tester);
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const DreamForceApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    await _readToEnd(tester);
    await tester.tap(find.text('বাংলা'));
    await tester.pumpAndSettle();
    expect(
      find.text(termsDocument[LegalLanguage.bangla]!.title),
      findsOneWidget,
    );
    await tester.tap(find.text('I agree'));
    await tester.pumpAndSettle();

    expect(find.textContaining('You agreed to the Terms'), findsOneWidget);
    expect(_button(tester, 'Continue with Google').onPressed, isNotNull);
  });

  testWidgets('an older agreement is renewed once without logging out', (
    tester,
  ) async {
    await _phone(tester);
    _signedIn();
    final patches = <Object?>[];
    final client = MockClient((request) async {
      if (request.method == 'PATCH') patches.add(jsonDecode(request.body));
      return _profile('terms-v1-2026-11-14');
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(_gate());
      await tester.pumpAndSettle();
      expect(find.text('Updated Terms and Privacy'), findsOneWidget);
      await _readToEnd(tester);
      await tester.tap(find.text('I agree'));
      await tester.pumpAndSettle();
    }, () => client);

    expect(find.text('Home a@example.com'), findsOneWidget);
    expect(patches, [
      {
        'settings': {
          'termsAcceptedVersion': DreamForceAuthApi.termsAcceptedVersion,
        },
      },
    ]);
  });

  testWidgets('a network failure offers Retry and keeps the login', (
    tester,
  ) async {
    await _phone(tester);
    _signedIn();
    var offline = true;
    final client = MockClient((_) async {
      if (offline) throw http.ClientException('offline');
      return _profile(DreamForceAuthApi.termsAcceptedVersion);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(_gate());
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      offline = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
    }, () => client);
    expect(find.text('Home a@example.com'), findsOneWidget);
  });

  testWidgets('a session ended by the server returns to Login', (tester) async {
    await _phone(tester);
    _signedIn();
    await http.runWithClient(
      () async {
        await tester.pumpWidget(_gate());
        await tester.pumpAndSettle();
      },
      () => MockClient(
        (_) async => _profile(DreamForceAuthApi.termsAcceptedVersion),
      ),
    );
    expect(find.text('Home a@example.com'), findsOneWidget);
    DreamForceAuthApi.sessionEnded.value++;
    await tester.pumpAndSettle();
    expect(find.text('Log in'), findsOneWidget);
    expect(find.textContaining('Session expired'), findsOneWidget);
  });
}
