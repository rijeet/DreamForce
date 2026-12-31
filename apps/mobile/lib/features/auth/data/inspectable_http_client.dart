import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Mirrors only non-sensitive metadata to Android's debug Chucker UI.
class InspectableHttpClient extends http.BaseClient {
  InspectableHttpClient();
  static const _channel = MethodChannel('dream_force/network_inspector');

  void _record(http.BaseRequest request, Stopwatch watch, int? status) {
    if (!kDebugMode || defaultTargetPlatform != TargetPlatform.android) return;
    final uri = request.url;
    final safeUrl = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    );
    unawaited(
      _channel
          .invokeMethod<void>('record', {
            'method': request.method,
            'url': safeUrl.toString(),
            'status': status ?? 599,
            'elapsedMs': watch.elapsedMilliseconds,
            'failed': status == null,
          })
          .catchError((Object _) {}),
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final inner = http.Client();
    final watch = Stopwatch()..start();
    try {
      final response = await inner.send(request);
      watch.stop();
      _record(request, watch, response.statusCode);
      Stream<List<int>> closeAfterReading() async* {
        try {
          yield* response.stream;
        } finally {
          inner.close();
        }
      }

      return http.StreamedResponse(
        closeAfterReading(),
        response.statusCode,
        contentLength: response.contentLength,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    } catch (_) {
      inner.close();
      watch.stop();
      _record(request, watch, null);
      rethrow;
    }
  }
}
