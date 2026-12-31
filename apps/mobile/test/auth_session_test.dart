import 'dart:convert';

import 'package:dream_force/core/local/pro_mode.dart';

import 'package:dream_force/features/auth/data/dream_force_auth_api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _storage = FlutterSecureStorage();
const _pending = 'dream_force_pending_refresh_token';

http.Response _problem(int status, String code) =>
    http.Response(jsonEncode({'code': code}), status);

void main() {
  setUpAll(() => ProMode.overrideForTests = false);
  tearDownAll(() => ProMode.overrideForTests = null);
  TestWidgetsFlutterBinding.ensureInitialized();
  const api = DreamForceAuthApi();

  setUp(
    () => FlutterSecureStorage.setMockInitialValues({
      'dream_force_refresh_token': 'old-refresh',
    }),
  );

  test('a lost refresh response is retried with the same next token', () async {
    final sent = <Map<String, dynamic>>[];
    var lose = true;
    final client = MockClient((request) async {
      if (request.url.path == '/v1/auth/refresh') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add(body);
        if (lose) throw http.ClientException('connection lost');
        return http.Response(
          jsonEncode({
            'accessToken': 'access',
            'refreshToken': body['nextRefreshToken'],
            'expiresIn': 900,
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await expectLater(
        api.request('GET', '/v1/me'),
        throwsA(isA<AuthApiException>()),
      );
      expect(await api.hasSession(), isTrue);
      lose = false;
      await api.request('GET', '/v1/me');
    }, () => client);

    expect(sent, hasLength(2));
    expect(sent[0], sent[1]);
    expect(
      await _storage.read(key: 'dream_force_refresh_token'),
      sent[0]['nextRefreshToken'],
    );
    expect(await _storage.read(key: _pending), isNull);
  });

  test('a server failure keeps the saved login', () async {
    await http.runWithClient(() async {
      await expectLater(
        api.request('GET', '/v1/me'),
        throwsA(isA<AuthApiException>()),
      );
    }, () => MockClient((_) async => _problem(500, 'INTERNAL_ERROR')));
    expect(await api.hasSession(), isTrue);
  });

  test('a rejected refresh token ends the session and reports it', () async {
    final before = DreamForceAuthApi.sessionEnded.value;
    await http.runWithClient(() async {
      await expectLater(
        api.request('GET', '/v1/me'),
        throwsA(isA<AuthApiException>()),
      );
    }, () => MockClient((_) async => _problem(401, 'REFRESH_TOKEN_INVALID')));
    expect(await api.hasSession(), isFalse);
    expect(DreamForceAuthApi.sessionEnded.value, before + 1);
  });

  test('login omits terms and exposes an unknown account', () async {
    late Map<String, dynamic> body;
    await http.runWithClient(
      () => expectLater(
        api.exchangeGoogleIdToken('google-token'),
        throwsA(
          isA<AuthApiException>().having(
            (error) => error.code,
            'code',
            'ACCOUNT_NOT_FOUND',
          ),
        ),
      ),
      () => MockClient((request) async {
        if (request.url.path == '/v1/ready') return http.Response('{}', 200);
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return _problem(404, 'ACCOUNT_NOT_FOUND');
      }),
    );
    expect(body.containsKey('termsAcceptedVersion'), isFalse);
  });
}
