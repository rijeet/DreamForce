# Dream Force

Flutter Android client and Next.js API hosted on Vercel.

## Repository

- `apps/mobile` — Flutter application
- `apps/api` — Next.js API and database migrations
- `packages/api-contract` — shared API schemas

## Backend

Install Node.js 22+ and npm 10+, then run from the repository root.

```powershell
npm install
Copy-Item .env.example apps/api/.env.local
npm run dev:api
```

Fill the local environment file before starting the API. Keep secrets out of Git. The health endpoint is `/v1/health` and API documentation is at `/swagger`.

Apply migrations with the protected unpooled database connection and verify the schema.

```powershell
npm run db:migrate --workspace=@dream-force/api
npm run db:verify --workspace=@dream-force/api
```

## Production configuration

The Vercel project uses `apps/api` as its root. Configure the environment variables from `.env.example` in the appropriate Vercel environment. Use the pooled database URL for runtime traffic and the unpooled URL only for protected migration tooling.

Set `GOOGLE_CLIENT_ID` to the Google Web OAuth client ID. Register the Android package `com.dreamforce.dream_force` and its signing certificate SHA-1 in the same Google Cloud project.

For New Relic log forwarding, set `NEW_RELIC_LICENSE_KEY` as a secret and `NEW_RELIC_APP_NAME` to `DreamForce`. The default ingestion region is US. Set `NEW_RELIC_REGION` to `EU` or `JP` if applicable. Redeploy after changing Vercel variables.

The production API is https://dream-force-backend.vercel.app. Query logs in New Relic with:

```sql
SELECT * FROM Log WHERE service = 'dream-force-api' SINCE 30 minutes ago
```

## Android release

Install the Flutter SDK and configure the Android release signing key locally. From `apps/mobile`, build using the same Google Web client ID as the backend.

```powershell
flutter pub get
flutter build apk --release --dart-define=GOOGLE_SERVER_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com
```

The client defaults to the production API. Use `API_BASE_URL` at build time to select another HTTPS deployment.

## Validation

```powershell
npm run typecheck
npm run test --workspace=@dream-force/api
npm run build
```

From `apps/mobile`, run `flutter analyze` and `flutter test`.
