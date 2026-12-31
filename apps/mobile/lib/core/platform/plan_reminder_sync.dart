import 'package:dream_force/core/platform/plan_reminder.dart';
import 'package:dream_force/core/platform/session_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the phone's plan alarms in step with a `/v1/plans/current` response.
abstract final class PlanReminderSync {
  static const _skippedKey = 'plan_reminder_skipped';

  /// [body] must be the plan day for [localDate].
  static Future<void> schedule(
    Map<String, dynamic> body,
    String localDate,
  ) async {
    final now = DateTime.now();
    final plan = body['plan'];
    await SessionMedia.schedulePlanReminders(
      upcomingReminders(
        occurrences: _maps(body['occurrences']),
        occurrenceDate: localDate,
        entries: plan is Map ? _maps(plan['entries']) : const [],
        templates: _maps(body['templates']),
        now: now,
        skipped: await _skipped(now),
      ),
    );
  }

  /// Remembers a skip for a later day, which weekly entries do not record.
  static Future<void> rememberSkip(
    String date,
    Map<String, dynamic> occurrence,
  ) async {
    final skipped = await _skipped(DateTime.now());
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(_skippedKey, [
      ...skipped,
      skippedItemKey(
        date,
        occurrence['templateId'],
        occurrence['localStartTime'],
      ),
    ]);
  }

  static Future<void> clear() async {
    await SessionMedia.schedulePlanReminders(const []);
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_skippedKey);
  }

  static Future<Set<String>> _skipped(DateTime now) async {
    final preferences = await SharedPreferences.getInstance();
    final today = dhakaDate(now);
    return {
      for (final key in preferences.getStringList(_skippedKey) ?? const [])
        if (key.compareTo(today) >= 0) key,
    };
  }

  static List<Map<String, dynamic>> _maps(Object? value) =>
      (value is List ? value : const [])
          .whereType<Map<String, dynamic>>()
          .toList();
}
