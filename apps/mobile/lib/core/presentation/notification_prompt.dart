import 'package:dream_force/core/platform/session_media.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Explains, once per [preferenceKey], why notifications help and then asks
/// Android. Also offers exact alarms once. Returns true when newly allowed.
Future<bool> offerNotifications(
  BuildContext context, {
  required String preferenceKey,
  required String title,
  required String message,
  bool offerExactAlarms = true,
}) async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  final preferences = await SharedPreferences.getInstance();
  var allowed = await SessionMedia.hasNotificationPermission();
  var newlyAllowed = false;
  if (!allowed) {
    if (preferences.getBool(preferenceKey) == true || !context.mounted) {
      return false;
    }
    final accepted = await _ask(context, title, message, 'Continue');
    await preferences.setBool(preferenceKey, true);
    if (!accepted) return false;
    allowed = newlyAllowed = await SessionMedia.requestNotificationPermission();
    if (!allowed) return false;
  }
  if (!offerExactAlarms) return newlyAllowed;
  const exactKey = 'exact_alarm_asked';
  if (preferences.getBool(exactKey) == true ||
      await SessionMedia.canScheduleExactAlarms() ||
      !context.mounted) {
    return newlyAllowed;
  }
  final open = await _ask(
    context,
    'Get alerts on time?',
    'Android may deliver alerts several minutes late. Allow “Alarms & reminders” for Dream Force so they arrive on time.',
    'Open settings',
  );
  await preferences.setBool(exactKey, true);
  if (open) await SessionMedia.openExactAlarmSettings();
  return newlyAllowed;
}

Future<bool> _ask(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
