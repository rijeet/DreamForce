import 'package:dream_force/core/platform/plan_reminder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Saturday 21 November 2026, 09:30 in Dhaka.
  final now = DateTime.utc(2026, 11, 21, 3, 30);

  List<PlanReminder> build({
    List<Map<String, dynamic>> occurrences = const [],
    List<Map<String, dynamic>> entries = const [],
    Set<String> skipped = const {},
  }) => upcomingReminders(
    occurrences: occurrences,
    occurrenceDate: '2026-11-21',
    entries: entries,
    templates: const [
      {'id': 't1', 'name': 'Study'},
    ],
    now: now,
    skipped: skipped,
  );

  Map<String, dynamic> occurrence(String state, String? time) => {
    'id': 'o-$state-$time',
    'name': 'Study',
    'displayState': state,
    'localStartTime': time,
  };

  test('schedules a later item today in Dhaka time', () {
    final reminders = build(occurrences: [occurrence('scheduled', '18:15:00')]);
    expect(reminders.single.title, 'Study');
    expect(reminders.single.at, DateTime.utc(2026, 11, 21, 12, 15));
  });

  test('leaves out past, any-time, skipped and started items', () {
    expect(
      build(
        occurrences: [
          occurrence('scheduled', '08:00:00'),
          occurrence('scheduled', null),
          occurrence('skipped', '20:00:00'),
          occurrence('started', '20:00:00'),
        ],
      ),
      isEmpty,
    );
  });

  test('covers 14 days from weekly entries without repeating today', () {
    final reminders = build(
      entries: [
        {
          'id': 'sat',
          'templateId': 't1',
          'weekday': 6,
          'localStartTime': '07:00:00',
        },
        {
          'id': 'sun',
          'templateId': 't1',
          'weekday': 7,
          'localStartTime': '07:00:00',
        },
      ],
    );
    expect(reminders.map((item) => item.id), [
      'sun:2026-11-22',
      'sat:2026-11-28',
      'sun:2026-11-29',
    ]);
    expect(reminders.first.at, DateTime.utc(2026, 11, 22, 1));
  });

  test('respects a skip made for a later day', () {
    final reminders = build(
      entries: [
        {
          'id': 'sun',
          'templateId': 't1',
          'weekday': 7,
          'localStartTime': '07:00:00',
        },
      ],
      skipped: {skippedItemKey('2026-11-22', 't1', '07:00:00')},
    );
    expect(reminders.single.id, 'sun:2026-11-29');
  });
}
