# Dream Force bug report

Date: 31 December 2026, updated after all listed bugs were fixed. Covers the API (`apps/api`) and the Android app (`apps/mobile`).

- **Fixed**: corrected in the code. Not live until the API is deployed and a new app build is released.

"Confirmed" says how each bug was checked. *Run* means the real code ran against a local Postgres. *Read* means it was found by reading the code.

## Summary

| # | Severity | Bug | Status |
| --- | --- | --- | --- |
| 1 | Critical | Every token refresh logs the user out | Fixed |
| 2 | High | A lost refresh response logs the user out | Fixed |
| 3 | High | Plan reminders stop if the app is not opened that day | Fixed |
| 4 | High | No focus/rest alert when the app is closed | Fixed |
| 5 | High | Terms had to be accepted at every login and could not be read | Fixed |
| 6 | Medium | Login problems: storage errors, wrong messages, app left open after expiry | Fixed |
| 7 | Medium | Smaller notification problems | Fixed |
| 8 | High | Delete session can fail silently and block new sessions | Fixed |
| 9 | High | Cancelling a session loses the focus time | Fixed |
| 10 | High | Session changes are not atomic | Fixed |
| 11 | Medium | Retrying "start session" returns an error | Fixed |
| 12 | Medium | Account-deletion job may not be scheduled | Fixed |
| 13 | Medium | No rate limiting on sign-in | Fixed |
| 14 | Medium | Invalid input returns 500 instead of 400 | Fixed |
| 15 | Medium | Archived activities stay in plans and block saving | Fixed |
| 16 | Medium | Durations in seconds do not match the server | Fixed |
| 17 | Medium | Notification, sound and haptics preferences do nothing | Fixed |
| 18 | Low | Save activity hides errors | Fixed |
| 19 | Low | Display name cannot be cleared | Fixed |
| 20 | Low | Unrelated errors say "Sign-in failed" | Fixed |
| 21 | Low | Session complete text is wrong for 90 minutes | Fixed |
| 22 | High | Editing a plan resets today's finished activities | Fixed |
| 23 | Critical | Account deletion fails if a plan uses the user's own activity | Fixed |

## Fixed

### 1. Every token refresh logs the user out (Critical)
- **Where:** `rotateRefreshToken` in `apps/api/src/application/auth/auth-service.ts`
- **What happened:** access tokens last 15 minutes by default. The next refresh failed, so users had to log in again each time they came back.
- **Cause:** one SQL statement updated the same `auth_sessions` row twice. Postgres skips the second update, so the API revoked the old token and then reported `REFRESH_TOKEN_REPLAYED`.
- **Fix:** the row is updated once.
- **Confirmed:** Run. The old SQL returned no rows after revoking the token. The new code passed 10 rotations in a row, each with a new 30-day expiry.

### 2. A lost refresh response logs the user out (High)
- **Where:** same function, and `_performRefresh` in `apps/mobile/lib/features/auth/data/dream_force_auth_api.dart`
- **Cause:** if the connection dropped after the server replaced the token, the phone kept a revoked one.
- **Fix:** the phone saves its next token before sending it, and a repeated request returns the same session.
- **Confirmed:** Run, including overlapping requests, logged-out tokens and expired tokens.

### 3. Plan reminders stop if the app is not opened that day (High)
- **Where:** `plan_reminder.dart`, `plan_screen.dart`
- **Cause:** only today's reminders were set, and editing another day did not update them.
- **Fix:** 14 days are scheduled, in `Asia/Dhaka` time, and updated after every plan change.
- **Confirmed:** Read, with new unit tests.

### 4. No focus/rest alert when the app is closed (High)
- **Where:** `app_shell.dart`, `SessionForegroundService.kt`
- **Cause:** alerts came only from the in-app timer. The service also stops when the app is swiped away.
- **Fix:** Android alarms for every remaining block end (`SessionAlerts.kt`).
- **Confirmed:** Read, with unit tests for the times. Not yet checked on a phone.

### 5. Terms had to be accepted at every login and could not be read (High)
- **Where:** `auth_gate.dart`, Google sign-in contract
- **Cause:** one screen served both login and sign-up, and the text was not in the app. A version change also logged the user out.
- **Fix:** separate Login and Create account flows, in-app text, and a one-time agreement for updated Terms.

### 6. Login problems (Medium)
- **Where:** `auth_gate.dart`, `dream_force_auth_api.dart`
- A secure-storage read error looked like being logged out. It now offers Retry.
- When a session ended during use, the app stayed open and every screen showed errors. It now returns to Login.
- `ACCOUNT_DELETED` was hidden by a refresh attempt. It is now reported correctly.

### 7. Smaller notification problems (Medium)
- **Where:** `SessionForegroundService.kt`, `PlanReminderReceiver.kt`, `AndroidManifest.xml`
- The sound played even when notifications were blocked, and did not follow notification-channel settings.
- Reminders stayed on the phone after logout, so the next user could see them.
- Reminders were not restored after an app update.
- Users who only used plans were never asked for notification permission.
- The reminder receiver was open to other apps, which could have shown fake reminders.
- After the phone slept through a block end, the next block started late on the phone.

### 8. Delete session can fail silently and block new sessions (High)
- **Where:** `_deleteSession` in `apps/mobile/lib/app/app_shell.dart`
- **What happens:** the screen clears at once, but the cancel request is not awaited. If it fails, the session stays open on the server and the next start returns `OPEN_SESSION_EXISTS`.
- **Fix:** the app waits for the server. If it fails, the session stays on screen with an error and **Retry**. If the session changed in the meantime, the app gets the latest version and tries again.
- **Confirmed:** Tested in the app tests.

### 9. Cancelling a session loses the focus time (High)
- **Where:** `submitSessionEvent` in `apps/api/src/application/mvp/mvp-service.ts`
- **What happens:** the dialog says elapsed time is kept, and the session specification requires it. A session cancelled after 10 minutes stored 0 seconds.
- **Fix:** cancelling saves the active time of the current block and the session totals, without paused time.
- **Confirmed:** Run, before and after the fix.

### 10. Session changes are not atomic (High)
- **Where:** `createFocusSession`, `advanceDueSession` and `submitSessionEvent` in `mvp-service.ts`
- **What happens:** each change uses several separate SQL statements. A failure partway can leave a session without phases. Two overlapping pauses both returned success and stored two pause events.
- **Fix:** each change is one SQL statement, so everything is saved or nothing is. Of two overlapping pauses, one succeeds and the other gets `412`.
- **Confirmed:** Run, before and after the fix.

### 11. Retrying "start session" returns an error (Medium)
- **Where:** `apps/api/app/v1/sessions/route.ts`
- **What happens:** `Idempotency-Key` is required but never used. After a lost response, a retry gets `OPEN_SESSION_EXISTS` instead of the session. The `idempotency_records` table is unused.
- **Fix:** the server remembers the key and returns the session it already started. The app reuses the key when a start got no reply.
- **Confirmed:** Run, before and after the fix.

### 12. Account-deletion job may not be scheduled (Medium)
- **Where:** `requestAccountDeletion` in `apps/api/src/application/account/account-deletion.ts`
- **What happens:** the QStash request is not awaited, and Vercel can stop the function once it has responded. The account is then deleted only when the user next connects, which may be never.
- **Fix:** the request is awaited, and a daily clean-up job (`/v1/jobs/cleanup`) deletes overdue accounts. **The job needs `CRON_SECRET` in Vercel**; without it every call is rejected.
- **Confirmed:** Run, after the fix.

### 13. No rate limiting on sign-in (Medium)
- **Where:** `apps/api/app/v1/auth/*`
- **What happens:** `Plan/TECHNICAL_REQUIREMENTS.md` requires limits, but none exist. Admin email and password login can be guessed without a limit.
- **Fix:** limits use Upstash Redis. Admin login: 10 attempts per address and 20 per email in 15 minutes. Google login: 120 per address in 10 minutes. Token refresh: 600 per address in 10 minutes. If Redis is down, requests are allowed.
- **Confirmed:** Run, after the fix.

### 14. Invalid input returns 500 instead of 400 (Medium)
- **Where:** `PATCH` in `apps/api/app/v1/me/route.ts`; `localDate` in `apps/api/app/v1/daily-reviews/[localDate]/route.ts`
- **What happens:** an invalid gender or date is reported as a server failure.
- **Fix:** both return 400. The same check was added for dates and ids in the plan, activity and session routes.
- **Confirmed:** Run, before and after the fix.

### 15. Archived activities stay in plans and block saving (Medium)
- **Where:** `listPlanOccurrences`, `queryCurrentPlanDay` and `updatePlan` in `mvp-service.ts`
- **What happens:** an archived activity still creates planned items. Any later plan save then fails with `PLAN_ACTIVITY_NOT_AVAILABLE` until it is removed. The app has no archive button yet, so this needed a direct API call.
- **Fix:** archiving removes the activity from plans and from upcoming items. Items that already have a session are kept.
- **Confirmed:** Run, before and after the fix.

### 16. Durations in seconds do not match the server (Medium)
- **Where:** `create_activity_screen.dart`, `activity_draft.dart`
- **What happens:** the app allows 10-second steps, but the server stores whole minutes. A 90-second activity becomes 2 minutes on the server, so its block times change after a sync.
- **Fix:** the seconds option is removed. The shortest activity is 1 minute.
- **Confirmed:** Tested in the app tests.

### 17. Notification, sound and haptics preferences do nothing (Medium)
- **Where:** `user_settings`
- **What happens:** the API stores these preferences, but the app has no screen for them and does not read them. Android settings still work.
- **Fix:** Profile has a Notifications section with switches for focus and rest alerts, sound, and vibration. They also apply when the app is closed.
- **Confirmed:** Tested in the app tests. Sound and vibration not yet checked on a phone.

### 18. Save activity hides errors (Low)
- **Where:** `create_activity_screen.dart`, `_saveActivity` in `app_shell.dart`
- **What happens:** if saving fails, nothing is shown. Repeated taps can create duplicates.
- **Fix:** the button waits for the save and shows any error. Choosing an activity to start now shows errors too.
- **Confirmed:** Tested in the app tests.

### 19. Display name cannot be cleared (Low)
- **Where:** `updateProfile` in `mvp-service.ts`
- **What happens:** an empty name is accepted, but the old name comes back.
- **Fix:** an empty name is saved as empty.
- **Confirmed:** Run, before and after the fix.

### 20. Unrelated errors say "Sign-in failed" (Low)
- **Where:** `_message` in `dream_force_auth_api.dart`
- **What happens:** for example, starting a second session shows "Sign-in failed with HTTP 409".
- **Fix:** the default message is neutral, and common cases have their own text.
- **Confirmed:** Read.

### 21. Session complete text is wrong for 90 minutes (Low)
- **Where:** `session_complete_screen.dart`
- **What happens:** it always says "One focus block and one break", but 90 minutes has two of each. The totals also show 75 and 15 minutes instead of 80 and 10.
- **Fix:** the text and totals come from the session's real blocks.
- **Confirmed:** Tested in the app tests.

### 22. Editing a plan resets today's finished activities (High)
- **Where:** `updatePlan` in `apps/api/src/application/mvp/mvp-service.ts`
- **What happened:** saving any plan change made activities finished or running today show as not done. Skipped activities, and activities on past days, appeared twice. Focus session history was not affected.
- **Cause:** saving deleted today's planned items without checking for sessions. It also replaced every plan entry, so the items that were kept lost their link and were created again.
- **Fix:** items that were started, finished or skipped are kept, as are past items. Each is linked to the matching new entry. An activity whose only session was cancelled can still be moved to a new time today.
- **Limit:** duplicates created before this fix are not removed.
- **Confirmed:** Run, before and after the fix.

### 23. Account deletion fails if a plan uses the user's own activity (Critical)
- **Where:** `apps/api/src/application/account/account-deletion.ts`
- **What happened:** after the 30-day wait, the account and its data were not deleted if the user's weekly plan included an activity they had created. One such account also stopped the daily clean-up job from deleting any other due account.
- **Cause:** the database does not allow an activity to be deleted while a plan uses it. Deleting the user tried to remove the activities before the plans.
- **Fix:** plans are deleted first, in the same SQL statement as the account, so either everything is deleted or nothing is. The daily job handles each account separately, so one failure no longer stops the others.
- **Confirmed:** Run, before and after the fix.
