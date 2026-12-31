# New Relic backend logs

The API sends structured logs directly to the New Relic Log API using the server-only license key. Vercel function console logs remain available as a fallback. No marketplace integration is required.

## Environment variables

Set these in `apps/api/.env.local` for local development and in Vercel Project Settings → Environment Variables for production.

```dotenv
NEW_RELIC_LICENSE_KEY=your_ingest_license_key
NEW_RELIC_APP_NAME=DreamForce
```

Keep the license key secret. Never commit it or include it in the mobile build. The default endpoint is US. For an EU or Japan account, set `NEW_RELIC_REGION` to `EU` or `JP` respectively. Redeploy after changing Vercel variables.

Log delivery runs after the response using Next.js `after` and is best-effort. A delivery failure is reported in Vercel function logs without exposing the key.

## Investigate sign-in

In New Relic's query builder, use

```sql
SELECT * FROM Log
WHERE service = 'dream-force-api' AND route = '/v1/auth/google'
SINCE 30 minutes ago
```

Filter by `code`, `status`, or `requestId`. Common codes include `GOOGLE_AUDIENCE_MISMATCH`, `GOOGLE_ISSUER_MISMATCH`, `GOOGLE_TOKEN_INVALID`, and `ACCOUNT_NOT_FOUND`. A request that fails in the Google SDK before reaching the API has no backend log.

The API returns the generated request ID in `x-request-id`. Logs contain route templates, methods, status codes and duration. Request bodies, authorization headers, query strings, account identifiers and raw exception messages are excluded.

See the [New Relic Log API documentation](https://docs.newrelic.com/docs/logs/log-api/introduction-log-api/).