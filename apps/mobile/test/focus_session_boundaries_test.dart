import 'package:dream_force/features/activities/domain/activity_draft.dart';
import 'package:dream_force/features/timer/domain/focus_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

FocusSession _session({
  int minutes = 90,
  int phaseIndex = 0,
  SessionStatus status = SessionStatus.running,
  required DateTime end,
}) => FocusSession(
  ActivityDraft(name: 'Study', icon: Icons.bolt, plannedMinutes: minutes),
  remoteId: 'session',
  phaseTargetEndAt: end,
  phaseIndex: phaseIndex,
  status: status,
  pausedAt: status == SessionStatus.paused ? DateTime.now() : null,
);

void main() {
  final end = DateTime.now().add(const Duration(minutes: 40));

  test('lists every remaining block end', () {
    final session = _session(end: end);
    addTearDown(session.dispose);
    final boundaries = session.remainingBoundaries;
    expect(boundaries.map((item) => item.key), [
      'session:0',
      'session:1',
      'session:2',
      'session:3',
    ]);
    expect(boundaries.map((item) => item.at.difference(end).inMinutes), [
      0,
      5,
      45,
      50,
    ]);
    expect(boundaries.last.notice.title, 'Session finished');
  });

  test('starts from the current block after a restore', () {
    final session = _session(end: end, phaseIndex: 2);
    addTearDown(session.dispose);
    expect(session.remainingBoundaries.map((item) => item.key), [
      'session:2',
      'session:3',
    ]);
  });

  test('has no boundaries while paused', () {
    final session = _session(end: end, status: SessionStatus.paused);
    addTearDown(session.dispose);
    expect(session.remainingBoundaries, isEmpty);
  });
}
