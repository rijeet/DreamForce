import { createDatabaseClient } from '../../infrastructure/database/neon';
import { logEvent, safeErrorType } from '../../infrastructure/observability/logger';
import { createQStashClient } from '../../infrastructure/jobs/qstash';
import { HttpProblem } from '../../interfaces/http/auth';

const sql = createDatabaseClient;

type DeletionSchedule = {
  accountStatus: string;
  deletionDueAt: string | Date;
};

/**
 * Deletes the account and all its data if its waiting time is over.
 * Plans are removed first: a plan entry blocks the deletion of the activity it uses.
 */
export async function finalizeDueAccountDeletion(userId: string) {
  const rows = await sql()`
    WITH due AS (
      SELECT id FROM users
      WHERE id=${userId}::uuid
        AND status='deletion_pending'
        AND deletion_due_at IS NOT NULL
        AND deletion_due_at <= now()
      FOR UPDATE
    ), removed_plans AS (
      DELETE FROM weekly_plans p USING due WHERE p.user_id=due.id RETURNING p.id
    ), plan_barrier AS (
      SELECT count(*) AS removed_count FROM removed_plans
    )
    DELETE FROM users u USING due, plan_barrier WHERE u.id=due.id
    RETURNING u.id
  `;
  return Boolean(rows[0]);
}

/** Daily safety net for deletions whose QStash callback never arrived. One failure does not stop the rest. */
export async function finalizeAllDueAccountDeletions() {
  const due = await sql()`
    SELECT id FROM users
    WHERE status='deletion_pending' AND deletion_due_at IS NOT NULL AND deletion_due_at <= now()
    ORDER BY deletion_due_at
  `;
  let deleted = 0;
  for (const { id } of due) {
    try {
      if (await finalizeDueAccountDeletion(id as string)) deleted += 1;
    } catch (error) {
      logEvent('error', 'account.deletion_failed', { errorType: safeErrorType(error) });
    }
  }
  return deleted;
}

export async function removeExpiredIdempotencyRecords() {
  await sql()`DELETE FROM idempotency_records WHERE expires_at <= now()`;
}

export async function requestAccountDeletion(userId: string) {
  if (await finalizeDueAccountDeletion(userId)) throw new HttpProblem(401, 'ACCOUNT_DELETED');
  const rows = (await sql()`
    UPDATE users
    SET status='deletion_pending',
        deletion_due_at=COALESCE(deletion_due_at, now() + interval '30 days')
    WHERE id=${userId}::uuid AND status IN ('active', 'deletion_pending')
    RETURNING status AS "accountStatus", deletion_due_at AS "deletionDueAt"
  `) as DeletionSchedule[];
  const schedule = rows[0];
  if (!schedule) throw new HttpProblem(409, 'ACCOUNT_UNAVAILABLE');
  const dueAt = new Date(schedule.deletionDueAt);
  // Awaited because Vercel can stop the function once the response is sent.
  await scheduleAccountDeletion(userId, dueAt);
  return { accountStatus: schedule.accountStatus, deletionDueAt: dueAt.toISOString() };
}

export async function cancelAccountDeletion(userId: string) {
  if (await finalizeDueAccountDeletion(userId)) throw new HttpProblem(401, 'ACCOUNT_DELETED');
  const rows = await sql()`
    UPDATE users
    SET status='active', deletion_due_at=NULL
    WHERE id=${userId}::uuid AND status='deletion_pending'
    RETURNING id
  `;
  if (!rows[0]) throw new HttpProblem(409, 'ACCOUNT_DELETION_NOT_PENDING');
}

function publicApiOrigin() {
  const configured = process.env.API_PUBLIC_URL?.replace(/\/$/, '');
  if (configured) return configured;
  const production = process.env.VERCEL_PROJECT_PRODUCTION_URL;
  if (production) return `https://${production.replace(/^https?:\/\//, '')}`;
  const deployment = process.env.VERCEL_URL;
  if (deployment) return `https://${deployment.replace(/^https?:\/\//, '')}`;
  return null;
}

async function scheduleAccountDeletion(userId: string, dueAt: Date) {
  try {
    const origin = publicApiOrigin();
    if (!origin || Number.isNaN(dueAt.getTime())) return;
    await createQStashClient().publishJSON({
      url: `${origin}/v1/jobs/account-deletions`,
      body: { userId },
      notBefore: Math.floor(dueAt.getTime() / 1000),
    });
  } catch (error) {
    logEvent('error', 'account.deletion_schedule_failed', { errorType: safeErrorType(error) });
  }
}
