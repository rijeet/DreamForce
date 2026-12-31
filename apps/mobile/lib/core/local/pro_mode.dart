import 'package:flutter/foundation.dart';

abstract final class ProMode {
  static const _defaultEnabled = bool.fromEnvironment(
    'DREAM_FORCE_PRO',
    defaultValue: true,
  );

  @visibleForTesting
  static bool? overrideForTests;

  static bool get enabled => overrideForTests ?? _defaultEnabled;
}
