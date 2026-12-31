import { createHash, randomUUID } from 'node:crypto';

import type { z } from 'zod';

import {
  fixedProfileCountry,
  fixedProfileTimezone,
} from '@dream-force/api-contract';
import type {
  activityTemplateSchema,
  createSessionSchema,
  dailyReviewSchema,
  patchActivityTemplateSchema,
  sessionEventSchema,
  updateProfileSchema,
  updateSettingsSchema,
  updateWeeklyPlanSchema,
  weeklyPlanSchema,
} from '@dream-force/api-contract';

import { finalizeDueAccountDeletion } from '../account/account-deletion';
import { invalidatePlanDayCache, readCachedPlanDay, writeCachedPlanDay } from '../../infrastructure/cache/plan-day-cache';
import { createDatabaseClient } from '../../infrastructure/database/neon';
import { HttpProblem } from '../../interfaces/http/auth';

type ProfileInput = z.infer<typeof updateProfileSchema>;
type SettingsInput = z.infer<typeof updateSettingsSchema>;
type ActivityInput = z.infer<typeof activityTemplateSchema>;
type ActivityPatch = z.infer<typeof patchActivityTemplateSchema>;
type SessionInput = z.infer<typeof createSessionSchema>;
type SessionEventInput = z.infer<typeof sessionEventSchema>;
type PlanInput = z.infer<typeof weeklyPlanSchema>;
type UpdatePlanInput = z.infer<typeof updateWeeklyPlanSchema>;
type ReviewInput = z.infer<typeof dailyReviewSchema>;
const sql = createDatabaseClient;

function conflict(code: string): never { throw new HttpProblem(409, code); }
function notFound(code: string): never { throw new HttpProblem(404, code); }
function stale(): never { throw new HttpProblem(412, 'VERSION_STALE'); }

export async function getProfile(userId: string) {
  if (await finalizeDueAccountDeletion(userId)) throw new HttpProblem(401, 'ACCOUNT_DELETED');
  const rows = await sql()`SELECT u.id, u.email, u.display_name AS "displayName", u.avatar_url AS "avatarUrl", u.locale, u.status AS "accountStatus", u.deletion_due_at AS "deletionDueAt",
    p.gender, p.date_of_birth AS "dateOfBirth", p.country, p.city, p.profession, p.timezone,
    s.theme_preference AS "themePreference", s.phase_notifications_enabled AS "phaseNotificationsEnabled",
    s.sound_enabled AS "soundEnabled", s.haptics_enabled AS "hapticsEnabled", s.analytics_app_usage_opt_in AS "analyticsAppUsageOptIn", s.week_starts_on AS "weekStartsOn",
    s.screen_time_sync_enabled AS "screenTimeSyncEnabled", s.screen_time_consent_version AS "screenTimeConsentVersion", s.terms_accepted_version AS "termsAcceptedVersion"
    FROM users u JOIN user_profiles p ON p.user_id = u.id JOIN user_settings s ON s.user_id = u.id WHERE u.id = ${userId}::uuid`;
  if (!rows[0]) notFound('PROFILE_NOT_FOUND');
  return rows[0];
}

export async function updateProfile(userId: string, input: ProfileInput) {
  const current = await getProfile(userId);
  const profile = {
    displayName: input.displayName === undefined ? current.displayName : input.displayName,
    avatarUrl: input.avatarUrl === undefined ? current.avatarUrl : input.avatarUrl,
    locale: input.locale ?? current.locale,
    gender: input.gender === undefined ? current.gender : input.gender,
    dateOfBirth: input.dateOfBirth === undefined ? current.dateOfBirth : input.dateOfBirth,
    country: fixedProfileCountry,
    city: input.city === undefined ? current.city : input.city,
    profession: input.profession === undefined ? current.profession : input.profession,
    timezone: fixedProfileTimezone,
  };
  await sql()`UPDATE users SET display_name=${profile.displayName}, avatar_url=${profile.avatarUrl}, locale=${profile.locale} WHERE id=${userId}::uuid`;
  await sql()`UPDATE user_profiles SET gender=${profile.gender}, date_of_birth=${profile.dateOfBirth}, country=${profile.country}, city=${profile.city}, profession=${profile.profession}, timezone=${profile.timezone} WHERE user_id=${userId}::uuid`;
  return getProfile(userId);
}

export async function updateSettings(userId: string, input: SettingsInput) {
  const current = await getProfile(userId);
  const enablingScreenTimeSync = input.screenTimeSyncEnabled === true;
  const revokingScreenTimeSync = input.screenTimeSyncEnabled === false;
  await sql()`
    WITH changed AS (
      UPDATE user_settings SET
        theme_preference=${input.themePreference ?? current.themePreference},
        phase_notifications_enabled=${input.phaseNotificationsEnabled ?? current.phaseNotificationsEnabled},
        sound_enabled=${input.soundEnabled ?? current.soundEnabled},
        haptics_enabled=${input.hapticsEnabled ?? current.hapticsEnabled},
        analytics_app_usage_opt_in=${input.analyticsAppUsageOptIn ?? current.analyticsAppUsageOptIn},
        week_starts_on=${input.weekStartsOn ?? current.weekStartsOn},
        screen_time_sync_enabled=${input.screenTimeSyncEnabled ?? current.screenTimeSyncEnabled},
        screen_time_consent_version=CASE WHEN ${enablingScreenTimeSync} THEN ${input.screenTimeConsentVersion ?? null} ELSE screen_time_consent_version END,
        screen_time_consent_at=CASE WHEN ${enablingScreenTimeSync} THEN now() ELSE screen_time_consent_at END,
        screen_time_sync_revoked_at=CASE WHEN ${revokingScreenTimeSync} THEN now() WHEN ${enablingScreenTimeSync} THEN NULL ELSE screen_time_sync_revoked_at END,
        terms_accepted_version=COALESCE(${input.termsAcceptedVersion ?? null}, terms_accepted_version),
        terms_accepted_at=CASE WHEN ${input.termsAcceptedVersion !== undefined} THEN now() ELSE terms_accepted_at END
      WHERE user_id=${userId}::uuid
      RETURNING user_id
    ), removed AS (
      DELETE FROM user_app_usage_daily USING changed
      WHERE user_app_usage_daily.user_id=changed.user_id AND ${revokingScreenTimeSync}
      RETURNING user_app_usage_daily.user_id
    )
    SELECT user_id FROM changed
  `;
  return getProfile(userId);
}

export async function uploadScreenTimeUsage(userId: string, input: { queriedAt: string; rows: Array<{ localDate: string; timezoneId: string; packageName: string; appLabel: string; usageSeconds: number }> }) {
  const settings = await sql()`SELECT screen_time_sync_enabled AS enabled FROM user_settings WHERE user_id=${userId}::uuid`;
  if (settings[0]?.enabled !== true) throw new HttpProblem(403, 'SCREEN_TIME_SYNC_CONSENT_REQUIRED');
  const payload = JSON.stringify(input.rows.map((row) => ({
    local_date: row.localDate,
    timezone_id: row.timezoneId,
    package_name: row.packageName,
    app_label: row.appLabel,
    usage_seconds: row.usageSeconds,
  })));
  const result = await sql()`
    WITH consent AS (
      SELECT user_id FROM user_settings
      WHERE user_id=${userId}::uuid AND screen_time_sync_enabled=true
      FOR SHARE
    ), incoming AS (
      SELECT local_date::date, timezone_id, package_name, app_label, usage_seconds::integer
      FROM jsonb_to_recordset(${payload}::jsonb)
        AS usage(local_date text, timezone_id text, package_name text, app_label text, usage_seconds integer)
    ), written AS (
      INSERT INTO user_app_usage_daily (user_id, local_date, timezone_id, package_name, app_label, usage_seconds, queried_at)
      SELECT consent.user_id, incoming.local_date, incoming.timezone_id, incoming.package_name, incoming.app_label, incoming.usage_seconds, ${input.queriedAt}::timestamptz
      FROM consent CROSS JOIN incoming
      ON CONFLICT (user_id, local_date, timezone_id, package_name)
      DO UPDATE SET app_label=EXCLUDED.app_label, usage_seconds=EXCLUDED.usage_seconds, queried_at=EXCLUDED.queried_at, updated_at=now()
      RETURNING 1
    )
    SELECT count(*)::int AS "uploadedRows" FROM written
  `;
  const uploadedRows = Number(result[0]?.uploadedRows ?? 0);
  if (uploadedRows === 0) throw new HttpProblem(403, 'SCREEN_TIME_SYNC_CONSENT_REQUIRED');
  return { uploadedRows, queriedAt: input.queriedAt };
}

export async function getScreenTimeInsights(userId: string, period: 'day' | 'week' | 'month' | 'year', timezone: string, year?: number) {
  const settings = await sql()`SELECT screen_time_sync_enabled AS enabled FROM user_settings WHERE user_id=${userId}::uuid`;
  if (settings[0]?.enabled !== true) throw new HttpProblem(403, 'SCREEN_TIME_SYNC_CONSENT_REQUIRED');
  const bounds = await sql()`
    WITH start_bound AS (
      SELECT CASE WHEN ${period}='year'
        THEN make_date(COALESCE(${year ?? null}::int, EXTRACT(YEAR FROM now() AT TIME ZONE ${timezone})::int), 1, 1)
        ELSE date_trunc(${period === 'day' ? 'day' : period}, now() AT TIME ZONE ${timezone})::date
      END AS start_date
    ), local_bounds AS (
      SELECT start_date,
        (start_date + CASE ${period} WHEN 'day' THEN interval '1 day' WHEN 'week' THEN interval '1 week' WHEN 'month' THEN interval '1 month' ELSE interval '1 year' END)::date AS end_date
      FROM start_bound
    )
    SELECT start_date::text AS "startDate", end_date::text AS "endDate" FROM local_bounds
  `;
  const startDate = String(bounds[0].startDate);
  const endDate = String(bounds[0].endDate);
  const apps = await sql()`
    SELECT package_name AS "packageName", (array_agg(app_label ORDER BY queried_at DESC))[1] AS "appLabel", sum(usage_seconds)::bigint AS "usageSeconds", max(queried_at) AS "queriedAt"
    FROM user_app_usage_daily
    WHERE user_id=${userId}::uuid AND timezone_id=${timezone} AND local_date >= ${startDate}::date AND local_date < ${endDate}::date
    GROUP BY package_name ORDER BY sum(usage_seconds) DESC
  `;
  const days = await sql()`
    SELECT local_date::text AS date, sum(usage_seconds)::int AS "usageSeconds"
    FROM user_app_usage_daily
    WHERE user_id=${userId}::uuid AND timezone_id=${timezone} AND local_date >= ${startDate}::date AND local_date < ${endDate}::date
    GROUP BY local_date ORDER BY local_date
  `;
  return {
    period, timezone, year: period === 'year' ? Number(startDate.slice(0, 4)) : null, startDate, endDate,
    totalUsageSeconds: apps.reduce((sum, app) => sum + Number(app.usageSeconds), 0),
    days: days.map((day) => ({ ...day, usageSeconds: Number(day.usageSeconds) })),
    updatedAt: apps.reduce<string | null>((latest, app) => {
      const value = app.queriedAt instanceof Date ? app.queriedAt.toISOString() : String(app.queriedAt);
      return latest === null || value > latest ? value : latest;
    }, null),
    apps: apps.map((app) => ({
      ...app,
      usageSeconds: Number(app.usageSeconds),
      queriedAt: app.queriedAt instanceof Date ? app.queriedAt.toISOString() : String(app.queriedAt),
    })),
  };
}

export async function getActivityInsights(userId: string, period: 'day' | 'week' | 'month' | 'year', year?: number) {
  const profiles = await sql()`SELECT timezone FROM user_profiles WHERE user_id=${userId}::uuid`;
  const timezone = String(profiles[0]?.timezone ?? 'UTC');
  // The selected period is evaluated in the user's IANA timezone, then converted
  // to instants by PostgreSQL. The DB/server timezone therefore cannot shift days.
  const rows = await sql()`
    WITH start_bound AS (
      SELECT ${timezone}::text AS tz,
        CASE WHEN ${period}='year'
          THEN make_date(COALESCE(${year ?? null}::int, EXTRACT(YEAR FROM now() AT TIME ZONE ${timezone})::int), 1, 1)::timestamp
          ELSE date_trunc(${period === 'day' ? 'day' : period}, now() AT TIME ZONE ${timezone}) END AS local_start
    ), bounds AS (
      SELECT tz, local_start,
        local_start + CASE ${period} WHEN 'day' THEN interval '1 day' WHEN 'week' THEN interval '1 week' WHEN 'month' THEN interval '1 month' ELSE interval '1 year' END AS local_end
      FROM start_bound
    ), bucketed AS (
      SELECT date_trunc('day', f.ended_at AT TIME ZONE b.tz)::date AS local_date,
        COALESCE(sum(f.actual_focus_seconds), 0)::int AS focus_seconds,
        count(*)::int AS completed_sessions
      FROM focus_sessions f CROSS JOIN bounds b
      WHERE f.user_id=${userId}::uuid AND f.status='completed'
        AND f.ended_at >= (b.local_start AT TIME ZONE b.tz)
        AND f.ended_at < (b.local_end AT TIME ZONE b.tz)
      GROUP BY local_date
    ), date_buckets AS (
      SELECT generate_series(
        local_start,
        local_end - interval '1 day',
        interval '1 day'
      )::date AS local_date
      FROM bounds
    )
    SELECT d.local_date::text AS date,
      COALESCE(b.focus_seconds, 0)::int AS "focusSeconds",
      COALESCE(b.completed_sessions, 0)::int AS "completedSessions"
    FROM date_buckets d LEFT JOIN bucketed b USING (local_date) ORDER BY d.local_date
  `;
  const categories = await sql()`
    WITH start_bound AS (
      SELECT ${timezone}::text AS tz,
        CASE WHEN ${period}='year'
          THEN make_date(COALESCE(${year ?? null}::int, EXTRACT(YEAR FROM now() AT TIME ZONE ${timezone})::int), 1, 1)::timestamp
          ELSE date_trunc(${period === 'day' ? 'day' : period}, now() AT TIME ZONE ${timezone}) END AS local_start
    ), bounds AS (
      SELECT tz, local_start,
        local_start + CASE ${period} WHEN 'day' THEN interval '1 day' WHEN 'week' THEN interval '1 week' WHEN 'month' THEN interval '1 month' ELSE interval '1 year' END AS local_end
      FROM start_bound
    )
    SELECT COALESCE(NULLIF(trim(f.category_snapshot), ''), NULLIF(trim(f.name_snapshot), ''), 'Uncategorized') AS name,
      sum(f.actual_focus_seconds)::int AS "focusSeconds", count(*)::int AS "completedSessions"
    FROM focus_sessions f CROSS JOIN bounds b
    WHERE f.user_id=${userId}::uuid AND f.status='completed'
      AND f.ended_at >= (b.local_start AT TIME ZONE b.tz)
      AND f.ended_at < (b.local_end AT TIME ZONE b.tz)
    GROUP BY name ORDER BY sum(f.actual_focus_seconds) DESC
  `;
  const totalSeconds = rows.reduce((total, row) => total + Number(row.focusSeconds), 0);
  const totalSessions = rows.reduce((total, row) => total + Number(row.completedSessions), 0);
  return { period, timezone, year: period === 'year' ? Number(rows[0]?.date?.slice(0, 4) ?? year ?? new Date().getFullYear()) : null, totalFocusSeconds: totalSeconds, completedSessions: totalSessions, days: rows, categories: categories.map((row) => ({ ...row, focusSeconds: Number(row.focusSeconds), completedSessions: Number(row.completedSessions) })) };
}

export async function listActivities(userId: string) {
  return sql()`SELECT id, name, icon_key AS "iconKey", category, planned_minutes AS "plannedMinutes", is_builtin AS "isBuiltin", version, updated_at AS "updatedAt" FROM activity_templates WHERE archived_at IS NULL AND (owner_user_id=${userId}::uuid OR is_builtin=true) ORDER BY is_builtin DESC, updated_at DESC`;
}

export async function createActivity(userId: string, input: ActivityInput) {
  const rows = await sql()`INSERT INTO activity_templates (owner_user_id, name, icon_key, category, planned_minutes) VALUES (${userId}::uuid, ${input.name}, ${input.iconKey}, ${input.category ?? null}, ${input.plannedMinutes}) RETURNING id, name, icon_key AS "iconKey", category, planned_minutes AS "plannedMinutes", version`;
  await invalidatePlanDayCache(userId);
  return rows[0];
}

export async function patchActivity(userId: string, id: string, input: ActivityPatch) {
  const rows = await sql()`SELECT * FROM activity_templates WHERE id=${id}::uuid AND owner_user_id=${userId}::uuid AND archived_at IS NULL`;
  const current = rows[0] as Record<string, unknown> | undefined;
  if (!current) notFound('ACTIVITY_NOT_FOUND');
  if (Number(current.version) !== input.version) stale();
  const changed = await sql()`UPDATE activity_templates SET name=${input.name ?? current.name as string}, icon_key=${input.iconKey ?? current.icon_key as string}, category=${input.category ?? current.category as string | null}, planned_minutes=${input.plannedMinutes ?? Number(current.planned_minutes)}, version=version+1 WHERE id=${id}::uuid AND owner_user_id=${userId}::uuid AND version=${input.version} RETURNING id, name, icon_key AS "iconKey", category, planned_minutes AS "plannedMinutes", version`;
  if (!changed[0]) stale();
  await invalidatePlanDayCache(userId);
  return changed[0];
}

export async function archiveActivity(userId: string, id: string) {
  // Planned items that already have a session stay as history.
  const rows = await sql()`
    WITH archived AS (
      UPDATE activity_templates SET archived_at=now(), version=version+1
      WHERE id=${id}::uuid AND owner_user_id=${userId}::uuid AND archived_at IS NULL
      RETURNING id
    ), removed_occurrences AS (
      DELETE FROM plan_occurrences o USING archived a
      WHERE o.template_id=a.id AND o.user_id=${userId}::uuid AND o.state IN ('scheduled','unstarted')
        AND o.local_date >= (now() AT TIME ZONE o.timezone)::date
        AND NOT EXISTS (SELECT 1 FROM focus_sessions f WHERE f.plan_occurrence_id=o.id)
      RETURNING o.id
    ), occurrence_barrier AS (
      SELECT count(*) AS removed_count FROM removed_occurrences
    ), removed_entries AS (
      DELETE FROM weekly_plan_entries e USING archived a, weekly_plans p, occurrence_barrier
      WHERE e.template_id=a.id AND p.id=e.plan_id AND p.user_id=${userId}::uuid
      RETURNING e.plan_id
    ), changed_plans AS (
      UPDATE weekly_plans SET version=version+1
      WHERE id IN (SELECT plan_id FROM removed_entries)
      RETURNING id
    )
    SELECT id FROM archived
  `;
  if (!rows[0]) notFound('ACTIVITY_NOT_FOUND');
  await invalidatePlanDayCache(userId);
}

function schedule(totalMinutes: number) {
  if (totalMinutes === 90) return [{ type: 'focus', seconds: 2400 }, { type: 'rest', seconds: 300 }, { type: 'focus', seconds: 2400 }, { type: 'rest', seconds: 300 }];
  const totalSeconds = totalMinutes * 60;
  const focusSeconds = Math.round(totalSeconds * 5 / 6);
  return [{ type: 'focus', seconds: focusSeconds }, { type: 'rest', seconds: totalSeconds - focusSeconds }];
}

const CREATE_SESSION_ENDPOINT = 'POST /v1/sessions';

/** Returns the session an earlier request with this key created, if any. */
async function findIdempotentSession(userId: string, key: string, hash: string) {
  const rows = await sql()`
    SELECT encode(request_hash, 'hex') AS hash, response_body->>'id' AS id
    FROM idempotency_records
    WHERE user_id=${userId}::uuid AND endpoint_key=${CREATE_SESSION_ENDPOINT} AND idempotency_key=${key}
  `;
  const record = rows[0];
  if (!record) return null;
  if (record.hash !== hash) throw new HttpProblem(422, 'IDEMPOTENCY_KEY_REUSED');
  return record.id as string;
}

export async function createFocusSession(userId: string, input: SessionInput, idempotencyKey: string) {
  const hash = requestHash(input);
  const earlier = await findIdempotentSession(userId, idempotencyKey, hash);
  if (earlier) return getFocusSession(userId, earlier);
  if (input.planOccurrenceId) {
    const occurrence = await sql()`
      SELECT o.template_id FROM plan_occurrences o
      WHERE o.id=${input.planOccurrenceId}::uuid AND o.user_id=${userId}::uuid
        AND o.state IN ('scheduled','unstarted')
        AND NOT EXISTS (
          SELECT 1 FROM focus_sessions s
          WHERE s.plan_occurrence_id=o.id AND s.status <> 'cancelled'
        )
      LIMIT 1
    `;
    if (!occurrence[0]) conflict('PLAN_OCCURRENCE_UNAVAILABLE');
    if (occurrence[0].template_id !== (input.templateId ?? null)) {
      conflict('PLAN_OCCURRENCE_TEMPLATE_MISMATCH');
    }
  }
  const phases = schedule(input.plannedMinutes).map((phase, position) => ({ position, ...phase }));
  const now = new Date();
  const target = new Date(now.getTime() + phases[0].seconds * 1000);
  const sessionId = randomUUID();
  try {
    // One statement: the session, its phases, its event and the retry record
    // are all stored or none are.
    await sql()`
      WITH session AS (
        INSERT INTO focus_sessions (id, user_id, template_id, plan_occurrence_id, name_snapshot, icon_key_snapshot, category_snapshot, planned_minutes, schedule_version, status, current_phase, current_phase_index, started_at, phase_started_at, phase_target_end_at, client_timezone)
        VALUES (${sessionId}::uuid, ${userId}::uuid, ${input.templateId ?? null}::uuid, ${input.planOccurrenceId ?? null}::uuid, ${input.name}, ${input.iconKey}, ${input.category ?? null}, ${input.plannedMinutes}, 1, 'running', 'focus', 0, ${now}, ${now}, ${target}, ${input.timezone})
        RETURNING id
      ), phases AS (
        INSERT INTO session_phases (session_id, position, phase_type, planned_seconds, started_at)
        SELECT session.id, p.position, p.type, p.seconds, CASE WHEN p.position=0 THEN ${now}::timestamptz END
        FROM session CROSS JOIN jsonb_to_recordset(${JSON.stringify(phases)}::jsonb) AS p(position smallint, type text, seconds integer)
      ), event AS (
        INSERT INTO session_events (session_id, user_id, client_event_id, event_type, occurred_at)
        SELECT session.id, ${userId}::uuid, gen_random_uuid(), 'started', ${now}::timestamptz FROM session
      )
      INSERT INTO idempotency_records (user_id, endpoint_key, idempotency_key, request_hash, response_status, response_body, expires_at)
      SELECT ${userId}::uuid, ${CREATE_SESSION_ENDPOINT}, ${idempotencyKey}, decode(${hash}, 'hex'), 201, jsonb_build_object('id', session.id), now() + interval '1 day'
      FROM session
    `;
  } catch (error) {
    // The same request may have finished on another connection first.
    const raced = await findIdempotentSession(userId, idempotencyKey, hash);
    if (raced) return getFocusSession(userId, raced);
    if (String(error).includes('focus_sessions_one_open_per_user_idx')) conflict('OPEN_SESSION_EXISTS');
    throw error;
  }
  if (input.planOccurrenceId) await invalidatePlanDayCache(userId);
  return getFocusSession(userId, sessionId);
}

export async function getFocusSession(userId: string, id: string) {
  await advanceDueSession(userId, id);
  const rows = await sql()`SELECT id, name_snapshot AS "name", icon_key_snapshot AS "iconKey", planned_minutes AS "plannedMinutes", status, current_phase AS "currentPhase", current_phase_index AS "currentPhaseIndex", phase_target_end_at AS "phaseTargetEndAt", paused_at AS "pausedAt", total_paused_seconds AS "totalPausedSeconds", actual_focus_seconds AS "actualFocusSeconds", actual_rest_seconds AS "actualRestSeconds", version, started_at AS "startedAt", ended_at AS "endedAt" FROM focus_sessions WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  if (!rows[0]) notFound('SESSION_NOT_FOUND');
  const phases = await sql()`SELECT position, phase_type AS "phaseType", planned_seconds AS "plannedSeconds", started_at AS "startedAt", ended_at AS "endedAt", actual_seconds AS "actualSeconds" FROM session_phases WHERE session_id=${id}::uuid ORDER BY position`;
  return { ...rows[0], phases };
}

export async function getCurrentFocusSession(userId: string) {
  const rows = await sql()`SELECT id FROM focus_sessions WHERE user_id=${userId}::uuid AND status IN ('running', 'paused') ORDER BY started_at DESC LIMIT 1`;
  const id = rows[0]?.id as string | undefined;
  return id ? getFocusSession(userId, id) : null;
}

async function advanceDueSession(userId: string, id: string) {
  // A delayed client can miss more than one boundary. Catch up from each
  // persisted target instant until the active phase is current or complete.
  while (true) {
    const sessions = await sql()`SELECT version, current_phase_index, phase_target_end_at, plan_occurrence_id FROM focus_sessions WHERE id=${id}::uuid AND user_id=${userId}::uuid AND status='running' AND phase_target_end_at <= now()`;
    const session = sessions[0] as Record<string, unknown> | undefined;
    if (!session) return;
    const index = Number(session.current_phase_index);
    const version = Number(session.version);
    const phaseRows = await sql()`SELECT phase_type, planned_seconds FROM session_phases WHERE session_id=${id}::uuid ORDER BY position`;
    if (!phaseRows[index]) return;
    const phaseEnd = new Date(session.phase_target_end_at as string);
    const next = phaseRows[index + 1] as Record<string, unknown> | undefined;

    // The version predicate lets only one concurrent reader advance, and the
    // phase and event rows are written only by the statement that did.
    if (!next) {
      const completed = await sql()`
        WITH changed AS (
          UPDATE focus_sessions SET status='completed', current_phase='finished', phase_target_end_at=null, phase_started_at=null, ended_at=${phaseEnd},
            actual_focus_seconds=(SELECT COALESCE(sum(planned_seconds),0) FROM session_phases WHERE session_id=${id}::uuid AND phase_type='focus'),
            actual_rest_seconds=(SELECT COALESCE(sum(planned_seconds),0) FROM session_phases WHERE session_id=${id}::uuid AND phase_type='rest'),
            version=version+1
          WHERE id=${id}::uuid AND user_id=${userId}::uuid AND status='running' AND version=${version}
          RETURNING id
        ), phase AS (
          UPDATE session_phases p SET ended_at=${phaseEnd}, actual_seconds=p.planned_seconds
          FROM changed WHERE p.session_id=changed.id AND p.position=${index}
        ), event AS (
          INSERT INTO session_events (session_id, user_id, client_event_id, event_type, occurred_at)
          SELECT changed.id, ${userId}::uuid, gen_random_uuid(), 'completed', ${phaseEnd}::timestamptz FROM changed
        )
        SELECT id FROM changed
      `;
      if (!completed[0]) continue;
      if (session.plan_occurrence_id) await invalidatePlanDayCache(userId);
      return;
    }
    const nextType = next.phase_type as string;
    const nextEnd = new Date(phaseEnd.getTime() + Number(next.planned_seconds) * 1000);
    await sql()`
      WITH changed AS (
        UPDATE focus_sessions SET current_phase=${nextType}, current_phase_index=${index + 1}, phase_started_at=${phaseEnd}, phase_target_end_at=${nextEnd}, version=version+1
        WHERE id=${id}::uuid AND user_id=${userId}::uuid AND status='running' AND version=${version}
        RETURNING id
      ), phase AS (
        UPDATE session_phases p SET
          ended_at=CASE WHEN p.position=${index} THEN ${phaseEnd}::timestamptz ELSE p.ended_at END,
          actual_seconds=CASE WHEN p.position=${index} THEN p.planned_seconds ELSE p.actual_seconds END,
          started_at=CASE WHEN p.position=${index} THEN p.started_at ELSE ${phaseEnd}::timestamptz END
        FROM changed WHERE p.session_id=changed.id AND p.position IN (${index}, ${index + 1})
      )
      INSERT INTO session_events (session_id, user_id, client_event_id, event_type, occurred_at)
      SELECT changed.id, ${userId}::uuid, gen_random_uuid(), ${nextType === 'focus' ? 'focus_started' : 'rest_started'}, ${phaseEnd}::timestamptz FROM changed
    `;
  }
}

/** Changes the session and records its event together. Empty when the version moved on. */
async function applySessionEvent(userId: string, id: string, input: SessionEventInput, now: Date) {
  const { clientEventId, expectedVersion } = input;
  if (input.eventType === 'pause') {
    return sql()`
      WITH changed AS (
        UPDATE focus_sessions SET status='paused', paused_at=${now}, version=version+1
        WHERE id=${id}::uuid AND user_id=${userId}::uuid AND version=${expectedVersion} AND status='running'
        RETURNING id
      )
      INSERT INTO session_events (session_id, user_id, client_event_id, event_type, occurred_at)
      SELECT changed.id, ${userId}::uuid, ${clientEventId}::uuid, 'pause', ${now}::timestamptz FROM changed
      RETURNING id
    `;
  }
  if (input.eventType === 'resume') {
    return sql()`
      WITH changed AS (
        UPDATE focus_sessions SET status='running', paused_at=null,
          phase_target_end_at=phase_target_end_at + GREATEST(interval '0', ${now}::timestamptz - paused_at),
          total_paused_seconds=total_paused_seconds + GREATEST(0, round(extract(epoch FROM ${now}::timestamptz - paused_at)))::int,
          version=version+1
        WHERE id=${id}::uuid AND user_id=${userId}::uuid AND version=${expectedVersion} AND status='paused'
        RETURNING id
      )
      INSERT INTO session_events (session_id, user_id, client_event_id, event_type, occurred_at)
      SELECT changed.id, ${userId}::uuid, ${clientEventId}::uuid, 'resume', ${now}::timestamptz FROM changed
      RETURNING id
    `;
  }
  // Resuming shifts the target end by the paused time, so planned time minus the
  // time left is the active time of the current phase, without pauses.
  return sql()`
    WITH active AS (
      SELECT s.id, s.current_phase_index AS position, p.phase_type,
        LEAST(p.planned_seconds, GREATEST(0, round(p.planned_seconds - extract(epoch FROM s.phase_target_end_at - COALESCE(s.paused_at, ${now}::timestamptz)))))::int AS elapsed
      FROM focus_sessions s
      LEFT JOIN session_phases p ON p.session_id=s.id AND p.position=s.current_phase_index
      WHERE s.id=${id}::uuid AND s.user_id=${userId}::uuid AND s.version=${expectedVersion}
    ), finished AS (
      SELECT COALESCE(sum(p.actual_seconds) FILTER (WHERE p.phase_type='focus'), 0)::int AS focus,
        COALESCE(sum(p.actual_seconds) FILTER (WHERE p.phase_type='rest'), 0)::int AS rest
      FROM session_phases p JOIN active ON p.session_id=active.id AND p.position < active.position
    ), changed AS (
      UPDATE focus_sessions s SET status='cancelled', current_phase='finished', paused_at=null, phase_target_end_at=null, phase_started_at=null, ended_at=${now},
        actual_focus_seconds=finished.focus + CASE WHEN active.phase_type='focus' THEN active.elapsed ELSE 0 END,
        actual_rest_seconds=finished.rest + CASE WHEN active.phase_type='rest' THEN active.elapsed ELSE 0 END,
        total_paused_seconds=s.total_paused_seconds + GREATEST(0, COALESCE(round(extract(epoch FROM ${now}::timestamptz - s.paused_at)), 0))::int,
        version=s.version+1
      FROM active CROSS JOIN finished
      WHERE s.id=active.id AND s.version=${expectedVersion} AND s.status IN ('running','paused')
      RETURNING s.id
    ), phase AS (
      UPDATE session_phases p SET ended_at=${now}, actual_seconds=active.elapsed
      FROM active JOIN changed ON changed.id=active.id
      WHERE p.session_id=active.id AND p.position=active.position
    )
    INSERT INTO session_events (session_id, user_id, client_event_id, event_type, occurred_at)
    SELECT changed.id, ${userId}::uuid, ${clientEventId}::uuid, 'cancel', ${now}::timestamptz FROM changed
    RETURNING id
  `;
}

export async function submitSessionEvent(userId: string, id: string, input: SessionEventInput) {
  const alreadyApplied = async () => Boolean((await sql()`SELECT id FROM session_events WHERE user_id=${userId}::uuid AND client_event_id=${input.clientEventId}::uuid`)[0]);
  if (await alreadyApplied()) return getFocusSession(userId, id);
  await advanceDueSession(userId, id);
  const rows = await sql()`SELECT status, version, plan_occurrence_id FROM focus_sessions WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  const session = rows[0] as Record<string, unknown> | undefined;
  if (!session) notFound('SESSION_NOT_FOUND');
  if (Number(session.version) !== input.expectedVersion) {
    // The first copy of this event may have been applied since the check above.
    if (await alreadyApplied()) return getFocusSession(userId, id);
    stale();
  }
  if (input.eventType === 'pause' && session.status !== 'running') conflict('SESSION_NOT_RUNNING');
  if (input.eventType === 'resume' && session.status !== 'paused') conflict('SESSION_NOT_PAUSED');
  if (input.eventType === 'cancel' && !['running', 'paused'].includes(session.status as string)) conflict('SESSION_TERMINAL');
  const applied = await applySessionEvent(userId, id, input, new Date());
  if (!applied[0] && !(await alreadyApplied())) stale();
  if (input.eventType === 'cancel' && session.plan_occurrence_id) await invalidatePlanDayCache(userId);
  return getFocusSession(userId, id);
}

export async function listPlans(userId: string) {
  return sql()`SELECT id, name, timezone, is_active AS "isActive", version, updated_at AS "updatedAt" FROM weekly_plans WHERE user_id=${userId}::uuid ORDER BY updated_at DESC`;
}

export async function createPlan(userId: string, input: PlanInput) {
  const entryJson = JSON.stringify(input.entries);
  const rows = await sql()`
    WITH supplied AS (
      SELECT * FROM jsonb_to_recordset(${entryJson}::jsonb) AS e(
        "templateId" uuid, weekday smallint, position smallint,
        "localStartTime" time, "plannedMinutesOverride" smallint
      )
    ), allowed AS (
      SELECT supplied.* FROM supplied
      JOIN activity_templates a ON a.id=supplied."templateId"
      WHERE a.archived_at IS NULL AND (a.owner_user_id=${userId}::uuid OR a.is_builtin=true)
    ), created AS (
      INSERT INTO weekly_plans (user_id, name, timezone)
      SELECT ${userId}::uuid, ${input.name}, ${input.timezone}
      WHERE (SELECT count(*) FROM supplied)=(SELECT count(*) FROM allowed)
      RETURNING id
    ), inserted AS (
      INSERT INTO weekly_plan_entries (plan_id, template_id, weekday, position, local_start_time, planned_minutes_override)
      SELECT created.id, allowed."templateId", allowed.weekday, allowed.position,
        allowed."localStartTime", allowed."plannedMinutesOverride"
      FROM created CROSS JOIN allowed
      RETURNING id
    )
    SELECT id FROM created
  `;
  if (!rows[0]) throw new HttpProblem(400, 'PLAN_ACTIVITY_NOT_AVAILABLE');
  await invalidatePlanDayCache(userId);
  return getPlan(userId, rows[0].id as string);
}

/**
 * Replaces the plan's entries. Today's and later untouched items are rebuilt from the new entries.
 * Items that were started, finished or skipped, and past items, are kept and linked to the matching
 * new entry, so they are not created a second time.
 */
export async function updatePlan(userId: string, id: string, input: UpdatePlanInput) {
  const entryJson = JSON.stringify(input.entries);
  const rows = await sql()`
    WITH supplied AS (
      SELECT * FROM jsonb_to_recordset(${entryJson}::jsonb) AS e(
        "templateId" uuid, weekday smallint, position smallint,
        "localStartTime" time, "plannedMinutesOverride" smallint
      )
    ), allowed AS (
      SELECT supplied.* FROM supplied
      JOIN activity_templates a ON a.id=supplied."templateId"
      WHERE a.archived_at IS NULL AND (a.owner_user_id=${userId}::uuid OR a.is_builtin=true)
    ), changed AS (
      UPDATE weekly_plans SET name=${input.name}, timezone=${input.timezone}, version=version+1
      WHERE id=${id}::uuid AND user_id=${userId}::uuid AND version=${input.version}
        AND (SELECT count(*) FROM supplied)=(SELECT count(*) FROM allowed)
      RETURNING id
    ), replaceable AS (
      SELECT o.id FROM plan_occurrences o JOIN changed c ON c.id=o.plan_id
      WHERE o.state IN ('scheduled','unstarted')
        AND o.local_date >= (now() AT TIME ZONE ${input.timezone})::date
        AND NOT EXISTS (
          SELECT 1 FROM focus_sessions f WHERE f.plan_occurrence_id=o.id AND f.status<>'cancelled'
        )
    ), purged_occurrences AS (
      DELETE FROM plan_occurrences o USING replaceable r WHERE o.id=r.id
      RETURNING o.id
    ), occurrence_barrier AS (
      SELECT count(*) AS purged_count FROM purged_occurrences
    ), deleted AS (
      DELETE FROM weekly_plan_entries e USING changed c, occurrence_barrier WHERE e.plan_id=c.id
      RETURNING e.id, e.template_id, e.weekday, e.position, e.local_start_time
    ), delete_barrier AS (
      SELECT count(*) AS deleted_count FROM deleted
    ), inserted AS (
      INSERT INTO weekly_plan_entries (plan_id, template_id, weekday, position, local_start_time, planned_minutes_override)
      SELECT changed.id, allowed."templateId", allowed.weekday, allowed.position,
        allowed."localStartTime", allowed."plannedMinutesOverride"
      FROM changed CROSS JOIN delete_barrier CROSS JOIN allowed
      RETURNING id, template_id, weekday, position, local_start_time
    ), same_time AS (
      -- Same activity, weekday and start time.
      SELECT d.id AS old_id, i.id AS new_id
      FROM (SELECT *, row_number() OVER (PARTITION BY template_id, weekday, local_start_time ORDER BY position, id) AS n FROM deleted) d
      JOIN (SELECT *, row_number() OVER (PARTITION BY template_id, weekday, local_start_time ORDER BY position, id) AS n FROM inserted) i
        ON i.template_id=d.template_id AND i.weekday=d.weekday AND i.n=d.n
        AND i.local_start_time IS NOT DISTINCT FROM d.local_start_time
    ), new_time AS (
      -- The rest: same activity and weekday, moved to another time. Paired in order.
      SELECT d.id AS old_id, i.id AS new_id
      FROM (SELECT *, row_number() OVER (PARTITION BY template_id, weekday ORDER BY local_start_time, position, id) AS n
        FROM deleted WHERE id NOT IN (SELECT old_id FROM same_time)) d
      JOIN (SELECT *, row_number() OVER (PARTITION BY template_id, weekday ORDER BY local_start_time, position, id) AS n
        FROM inserted WHERE id NOT IN (SELECT new_id FROM same_time)) i
        ON i.template_id=d.template_id AND i.weekday=d.weekday AND i.n=d.n
    ), relinked AS (
      UPDATE plan_occurrences o SET plan_entry_id=m.new_id
      FROM (SELECT * FROM same_time UNION ALL SELECT * FROM new_time) m
      WHERE o.plan_entry_id=m.old_id AND o.id NOT IN (SELECT id FROM replaceable)
      RETURNING o.id
    )
    SELECT id FROM changed
  `;
  if (!rows[0]) {
    const existing = await sql()`SELECT version FROM weekly_plans WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
    if (!existing[0]) notFound('PLAN_NOT_FOUND');
    const allowed = await sql()`
      WITH supplied AS (SELECT * FROM jsonb_to_recordset(${entryJson}::jsonb) AS e("templateId" uuid))
      SELECT count(*)::int AS count FROM supplied JOIN activity_templates a ON a.id=supplied."templateId"
      WHERE a.archived_at IS NULL AND (a.owner_user_id=${userId}::uuid OR a.is_builtin=true)
    `;
    if (Number(allowed[0]?.count) !== input.entries.length) throw new HttpProblem(400, 'PLAN_ACTIVITY_NOT_AVAILABLE');
    stale();
  }
  await invalidatePlanDayCache(userId);
  return getPlan(userId, id);
}

export async function getPlan(userId: string, id: string) {
  const plans = await sql()`SELECT id, name, timezone, is_active AS "isActive", version FROM weekly_plans WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  if (!plans[0]) notFound('PLAN_NOT_FOUND');
  const entries = await sql()`SELECT e.id, e.template_id AS "templateId", e.weekday, e.position, e.local_start_time AS "localStartTime", e.planned_minutes_override AS "plannedMinutesOverride" FROM weekly_plan_entries e JOIN activity_templates t ON t.id=e.template_id AND t.archived_at IS NULL WHERE e.plan_id=${id}::uuid ORDER BY e.weekday, e.position`;
  return { ...plans[0], entries };
}

export async function listPlanOccurrences(userId: string, localDate: string) {
  await sql()`
    INSERT INTO plan_occurrences (
      user_id, plan_id, plan_entry_id, template_id, local_date, timezone,
      local_start_time, planned_minutes, name_snapshot, icon_key_snapshot
    )
    SELECT ${userId}::uuid, p.id, e.id, a.id, ${localDate}::date, p.timezone,
      e.local_start_time, COALESCE(e.planned_minutes_override, a.planned_minutes), a.name, a.icon_key
    FROM weekly_plans p
    JOIN weekly_plan_entries e ON e.plan_id=p.id
    JOIN activity_templates a ON a.id=e.template_id
    WHERE p.user_id=${userId}::uuid AND p.is_active
      AND e.weekday=EXTRACT(ISODOW FROM ${localDate}::date)::smallint
      AND a.archived_at IS NULL AND (a.owner_user_id=${userId}::uuid OR a.is_builtin=true)
    ON CONFLICT (plan_entry_id, local_date) WHERE plan_entry_id IS NOT NULL DO NOTHING
  `;
  return sql()`
    SELECT o.id, o.local_date AS "localDate", o.timezone, o.local_start_time AS "localStartTime",
      o.planned_minutes AS "plannedMinutes", o.name_snapshot AS name,
      o.icon_key_snapshot AS "iconKey", o.state,
      CASE WHEN s.status='completed' THEN 'completed'
           WHEN s.status IN ('running','paused') THEN 'started'
           WHEN s.status='cancelled' THEN 'unstarted'
           ELSE o.state END AS "displayState",
      o.template_id AS "templateId"
    FROM plan_occurrences o
    LEFT JOIN LATERAL (
      SELECT status FROM focus_sessions WHERE plan_occurrence_id=o.id AND user_id=${userId}::uuid
      ORDER BY created_at DESC LIMIT 1
    ) s ON true
    WHERE o.user_id=${userId}::uuid AND o.local_date=${localDate}::date
    ORDER BY o.local_start_time NULLS LAST, o.created_at
  `;
}

function jsonRecord(value: unknown) {
  const parsed = typeof value === 'string' ? JSON.parse(value) as unknown : value;
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null;
  return parsed as Record<string, unknown>;
}

function jsonList(value: unknown) {
  const parsed = typeof value === 'string' ? JSON.parse(value) as unknown : value;
  return Array.isArray(parsed) ? parsed : [];
}

async function queryCurrentPlanDay(userId: string, localDate: string) {
  const rows = await sql()`
    WITH active AS (
      SELECT id, name, timezone, is_active AS "isActive", version
      FROM weekly_plans
      WHERE user_id=${userId}::uuid AND is_active
      ORDER BY updated_at DESC
      LIMIT 1
    ), inserted AS (
      INSERT INTO plan_occurrences (
        user_id, plan_id, plan_entry_id, template_id, local_date, timezone,
        local_start_time, planned_minutes, name_snapshot, icon_key_snapshot
      )
      SELECT ${userId}::uuid, p.id, e.id, a.id, ${localDate}::date, p.timezone,
        e.local_start_time, COALESCE(e.planned_minutes_override, a.planned_minutes), a.name, a.icon_key
      FROM active p
      JOIN weekly_plan_entries e ON e.plan_id=p.id
      JOIN activity_templates a ON a.id=e.template_id
      WHERE e.weekday=EXTRACT(ISODOW FROM ${localDate}::date)::smallint
        AND a.archived_at IS NULL AND (a.owner_user_id=${userId}::uuid OR a.is_builtin=true)
      ON CONFLICT (plan_entry_id, local_date) WHERE plan_entry_id IS NOT NULL DO NOTHING
      RETURNING id, local_date, timezone, local_start_time, planned_minutes,
        name_snapshot, icon_key_snapshot, state, template_id, created_at
    ), occurrence_rows AS (
      SELECT o.id, o.local_date, o.timezone, o.local_start_time, o.planned_minutes,
        o.name_snapshot, o.icon_key_snapshot, o.state, o.template_id, o.created_at,
        CASE WHEN s.status='completed' THEN 'completed'
             WHEN s.status IN ('running','paused') THEN 'started'
             WHEN s.status='cancelled' THEN 'unstarted'
             ELSE o.state END AS display_state,
        a.category
      FROM plan_occurrences o
      LEFT JOIN activity_templates a ON a.id=o.template_id
      LEFT JOIN LATERAL (
        SELECT status FROM focus_sessions
        WHERE plan_occurrence_id=o.id AND user_id=${userId}::uuid
        ORDER BY created_at DESC LIMIT 1
      ) s ON true
      WHERE o.user_id=${userId}::uuid AND o.local_date=${localDate}::date
        AND NOT EXISTS (SELECT 1 FROM inserted i WHERE i.id=o.id)
      UNION ALL
      SELECT i.id, i.local_date, i.timezone, i.local_start_time, i.planned_minutes,
        i.name_snapshot, i.icon_key_snapshot, i.state, i.template_id, i.created_at,
        i.state::text AS display_state, a.category
      FROM inserted i
      LEFT JOIN activity_templates a ON a.id=i.template_id
    )
    SELECT
      (SELECT row_to_json(active_row) FROM active active_row) AS plan,
      COALESCE((
        SELECT json_agg(json_build_object(
          'id', e.id,
          'templateId', e.template_id,
          'weekday', e.weekday,
          'position', e.position,
          'localStartTime', CASE WHEN e.local_start_time IS NULL THEN NULL ELSE to_char(e.local_start_time, 'HH24:MI:SS') END,
          'plannedMinutesOverride', e.planned_minutes_override
        ) ORDER BY e.weekday, e.position)
        FROM weekly_plan_entries e
        JOIN active p ON p.id=e.plan_id
        JOIN activity_templates t ON t.id=e.template_id AND t.archived_at IS NULL
      ), '[]'::json) AS entries,
      COALESCE((
        SELECT json_agg(json_build_object(
          'id', t.id,
          'name', t.name,
          'iconKey', t.icon_key,
          'category', t.category,
          'plannedMinutes', t.planned_minutes,
          'isBuiltin', t.is_builtin
        ) ORDER BY t.is_builtin DESC, t.updated_at DESC)
        FROM activity_templates t
        WHERE t.archived_at IS NULL AND (t.owner_user_id=${userId}::uuid OR t.is_builtin=true)
      ), '[]'::json) AS templates,
      COALESCE((
        SELECT json_agg(json_build_object(
          'id', o.id,
          'localDate', o.local_date::text,
          'timezone', o.timezone,
          'localStartTime', CASE WHEN o.local_start_time IS NULL THEN NULL ELSE to_char(o.local_start_time, 'HH24:MI:SS') END,
          'plannedMinutes', o.planned_minutes,
          'name', o.name_snapshot,
          'iconKey', o.icon_key_snapshot,
          'state', o.state,
          'displayState', o.display_state,
          'templateId', o.template_id,
          'category', o.category
        ) ORDER BY o.local_start_time NULLS LAST, o.created_at)
        FROM occurrence_rows o
      ), '[]'::json) AS occurrences
  `;
  const row = (rows[0] ?? {}) as Record<string, unknown>;
  const plan = jsonRecord(row.plan);
  return {
    plan: plan ? { ...plan, entries: jsonList(row.entries) } : null,
    templates: jsonList(row.templates),
    occurrences: jsonList(row.occurrences),
  };
}

export async function getCurrentPlanDay(userId: string, localDate: string) {
  const cached = await readCachedPlanDay(userId, localDate);
  if (cached) return cached;
  const fresh = await queryCurrentPlanDay(userId, localDate);
  await writeCachedPlanDay(userId, localDate, fresh);
  return fresh;
}

export async function skipPlanOccurrence(userId: string, id: string) {
  const rows = await sql()`UPDATE plan_occurrences SET state='skipped'
    WHERE id=${id}::uuid AND user_id=${userId}::uuid AND state IN ('scheduled','unstarted')
    RETURNING id`;
  if (!rows[0]) notFound('PLAN_OCCURRENCE_NOT_FOUND_OR_STARTED');
  await invalidatePlanDayCache(userId);
}

export async function getDailyReview(userId: string, localDate: string) {
  const rows = await sql()`SELECT local_date AS "localDate", timezone, mood, summary, reflection, reason_tags AS "reasonTags", version, updated_at AS "updatedAt" FROM daily_reviews WHERE user_id=${userId}::uuid AND local_date=${localDate}::date`;
  return rows[0] ?? null;
}

export async function deleteDailyReview(userId: string, localDate: string) {
  await sql()`DELETE FROM daily_reviews WHERE user_id=${userId}::uuid AND local_date=${localDate}::date`;
}

export async function upsertDailyReview(userId: string, localDate: string, input: ReviewInput) {
  const current = await getDailyReview(userId, localDate);
  if (current && input.version !== current.version) stale();
  const rows = await sql()`INSERT INTO daily_reviews (user_id, local_date, timezone, mood, summary, reflection, reason_tags) VALUES (${userId}::uuid, ${localDate}::date, ${input.timezone}, ${input.mood ?? null}, ${input.summary ?? null}, ${input.reflection ?? null}, ${input.reasonTags ?? []}) ON CONFLICT (user_id, local_date) DO UPDATE SET timezone=EXCLUDED.timezone, mood=EXCLUDED.mood, summary=EXCLUDED.summary, reflection=EXCLUDED.reflection, reason_tags=EXCLUDED.reason_tags, version=daily_reviews.version+1 RETURNING local_date AS "localDate", timezone, mood, summary, reflection, reason_tags AS "reasonTags", version`;
  return rows[0];
}

// Hex, because Neon's HTTP driver does not round-trip a Buffer into bytea reliably.
function requestHash(value: unknown) { return createHash('sha256').update(JSON.stringify(value)).digest('hex'); }
