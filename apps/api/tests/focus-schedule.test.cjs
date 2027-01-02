require('tsx/cjs');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { focusSchedule } = require('../src/domain/focus-schedule.ts');

test('three hours produces four focus and rest cycles', () => {
  assert.deepEqual(focusSchedule(180), Array.from({ length: 4 }, () => [
    { type: 'focus', seconds: 2400 }, { type: 'rest', seconds: 300 },
  ]).flat());
});

test('short schedules and the existing 90-minute schedule are preserved', () => {
  assert.deepEqual(focusSchedule(60), [
    { type: 'focus', seconds: 3000 }, { type: 'rest', seconds: 600 },
  ]);
  assert.deepEqual(focusSchedule(90), [
    { type: 'focus', seconds: 2400 }, { type: 'rest', seconds: 300 },
    { type: 'focus', seconds: 2400 }, { type: 'rest', seconds: 300 },
  ]);
});

test('all supported durations retain their total and alternate phases', () => {
  for (let minutes = 1; minutes <= 480; minutes++) {
    const phases = focusSchedule(minutes);
    assert.equal(phases.reduce((sum, phase) => sum + phase.seconds, 0), minutes * 60);
    phases.forEach((phase, index) => {
      assert.equal(phase.type, index % 2 === 0 ? 'focus' : 'rest');
      assert.ok(phase.seconds > 0);
      if (minutes >= 90) assert.ok(phase.seconds <= 2400);
    });
  }
  assert.throws(() => focusSchedule(0), RangeError);
});
