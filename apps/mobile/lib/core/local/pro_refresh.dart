import 'package:flutter/foundation.dart';

abstract final class ProRefresh {
  static final generation = ValueNotifier<int>(0);
  static void restartScreens() => generation.value++;
}
