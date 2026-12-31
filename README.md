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

Configure the Android release signing key in `apps/mobile/android/key.properties` locally. Never commit the key or passwords.

From the repository root, build a versioned Pro APK with Flutter on PATH.

```powershell
.\scripts\build-android-release.ps1
```

The script increments the patch and build numbers in `apps/mobile/pubspec.yaml` and writes the APK under `apps/mobile/build/releases`. To choose a version, pass `-ReleaseVersion 1.0.2+3` with a build number greater than the current one. Commit the updated pubspec version for each release.

## Pro Android bundle

The `pro` branch uses Android application ID `com.dreamforce.dream_force.pro`, display name `Dream Force Pro`, and the customized launcher logo. The package ID allows the Pro app to coexist with Dream Force.

Pro opens directly into the app without an account. Activities, plans, reviews, sessions and screen-time history are stored on the device. Usage Access is required to collect screen time. The app saves observed usage so it remains visible after an app is uninstalled. Android may not expose all past usage, and Pro captures usage while open and when resumed.

In Profile, create an encrypted backup with a password of at least 12 characters. Choose a destination using the Android file picker. To restore after reinstalling or moving phones, select the backup and enter its password. Restoring replaces current local data. Keep the password safe because it cannot be recovered. Uninstalling Pro removes its local data unless you saved a backup elsewhere.

From the repository root, build the signed bundle with

```powershell
.\scripts\build-pro-bundle.ps1
```

The bundle is copied to `apps/mobile/build/releases/app-paid-release.aab`. The script accepts `-Flutter` when needed. Pro requires no Google OAuth or backend URL.

## Validation

```powershell
npm run typecheck
npm run test --workspace=@dream-force/api
npm run build
```

From `apps/mobile`, run `flutter analyze` and `flutter test`.
