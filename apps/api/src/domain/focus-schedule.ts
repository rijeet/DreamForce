export type FocusPhase = { type: 'focus' | 'rest'; seconds: number };

/** Preserve existing short schedules and split long sessions into balanced cycles. */
export function focusSchedule(totalMinutes: number): FocusPhase[] {
  if (!Number.isInteger(totalMinutes) || totalMinutes < 1) {
    throw new RangeError('Session duration must be a positive whole number of minutes.');
  }
  const total = totalMinutes * 60;
  if (totalMinutes < 90) {
    const focus = Math.round(total * 5 / 6);
    return [{ type: 'focus', seconds: focus }, { type: 'rest', seconds: total - focus }];
  }

  // The existing 90-minute schedule is two 40-minute focus / 5-minute rest cycles.
  // Balance longer sessions so a short remainder does not create a tiny last cycle.
  const cycles = Math.ceil(total / (45 * 60));
  const base = Math.floor(total / cycles);
  const extra = total % cycles;
  const phases: FocusPhase[] = [];
  for (let i = 0; i < cycles; i++) {
    const duration = base + (i < extra ? 1 : 0);
    const focus = Math.round(duration * 8 / 9);
    phases.push({ type: 'focus', seconds: focus }, { type: 'rest', seconds: duration - focus });
  }
  return phases;
}
