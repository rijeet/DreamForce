class PlanReminder {
  const PlanReminder({required this.id, required this.title, required this.at});

  final String id;
  final String title;
  final DateTime at;
}

const reminderDays = 14;
const _dhakaOffset = Duration(hours: 6);

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// The current calendar date in Asia/Dhaka, the fixed account time zone.
String dhakaDate(DateTime now) => _dateKey(now.toUtc().add(_dhakaOffset));

/// Identifies one planned item on one date, for skips made ahead of time.
String skippedItemKey(String date, Object? templateId, Object? startTime) =>
    '$date|$templateId|$startTime';

/// Reminders for the next [reminderDays] days of timed activities.
///
/// [occurrences] are the real items for [occurrenceDate] and carry their state,
/// so skipped and finished ones are left out. Other days come from the weekly
/// [entries], minus anything in [skipped]. Times are in Asia/Dhaka.
List<PlanReminder> upcomingReminders({
  required List<Map<String, dynamic>> occurrences,
  required String occurrenceDate,
  required List<Map<String, dynamic>> entries,
  required List<Map<String, dynamic>> templates,
  required DateTime now,
  Set<String> skipped = const {},
}) {
  final reminders = <PlanReminder>[];

  void add(Object? id, Object? name, String date, Object? time) {
    if (id is! String || id.isEmpty || time is! String) return;
    final match = RegExp(r'^(\d{2}):(\d{2})').firstMatch(time);
    final day = DateTime.tryParse('${date}T00:00:00Z');
    if (match == null || day == null) return;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return;
    final at = day
        .add(Duration(hours: hour, minutes: minute))
        .subtract(_dhakaOffset);
    if (!at.isAfter(now)) return;
    final title = name is String ? name.trim() : '';
    reminders.add(
      PlanReminder(
        id: id,
        title: title.isEmpty ? 'Planned activity' : title,
        at: at,
      ),
    );
  }

  for (final occurrence in occurrences) {
    final state = occurrence['displayState'] as String? ?? 'scheduled';
    if (state != 'scheduled' && state != 'unstarted') continue;
    add(
      occurrence['id'],
      occurrence['name'],
      occurrenceDate,
      occurrence['localStartTime'],
    );
  }

  final names = {
    for (final template in templates) template['id']: template['name'],
  };
  final today = now.toUtc().add(_dhakaOffset);
  for (var offset = 0; offset < reminderDays; offset++) {
    final day = DateTime.utc(today.year, today.month, today.day + offset);
    final date = _dateKey(day);
    if (date == occurrenceDate) continue;
    for (final entry in entries) {
      if ((entry['weekday'] as num?)?.toInt() != day.weekday) continue;
      final templateId = entry['templateId'];
      final time = entry['localStartTime'];
      if (skipped.contains(skippedItemKey(date, templateId, time))) continue;
      add('${entry['id']}:$date', names[templateId], date, time);
    }
  }
  return reminders;
}
