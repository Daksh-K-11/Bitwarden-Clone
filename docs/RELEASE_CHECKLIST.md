# Release checklist (Play Store + production backend)

Everything below needs an account owner and cannot be done from code.
Items marked **blocker** must be done before the first public release.

## 1. Signing (blocker)

1. Create the upload key and keep it (and its passwords) somewhere safe and
   backed up - losing it means you cannot ship updates:

   ```powershell
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v `
     -keystore C:\secure\citadel-upload.jks -alias upload -keyalg RSA -keysize 4096 -validity 10000
   ```

2. Create `frontend/android/key.properties` (git-ignored):

   ```
   storeFile=C:/secure/citadel-upload.jks
   storePassword=...
   keyAlias=upload
   keyPassword=...
   ```

   Without this file a release build **fails** (it no longer falls back to
   the public debug key).
3. In Play Console, enrol in **Play App Signing** and upload with this key.

## 2. Backend in production (blocker)

The development server runs over plain HTTP on the LAN. Release builds refuse
any non-HTTPS server address, so the backend must be hosted with TLS.

- Host it (Cloud Run, Fly.io, a VPS behind Caddy/nginx, ...) on an HTTPS
  domain you own, e.g. `https://api.yourdomain.com`.
- Environment (never commit these):
  - `ENV=production` (also the default; `dev` enables code-in-log fallback)
  - `OTP_PEPPER` - 64 random hex chars (`python -c "import secrets;print(secrets.token_hex(32))"`)
  - `GOOGLE_APPLICATION_CREDENTIALS` - a **separate** production service
    account with only the roles it needs (Firebase Auth admin, Firestore user)
  - `R2_*` - a token scoped to **this bucket only**, object read/write
  - `SMTP_*` - use a transactional email provider with SPF/DKIM/DMARC set up
    on your domain; a personal Gmail App Password will hit sending limits and
    spam folders
  - `REQUIRE_APP_CHECK=true` (the app already sends App Check tokens)
  - `TRUST_FORWARDED_FOR=true` **only** if a proxy/load balancer sets
    `X-Forwarded-For` (otherwise per-IP rate limits can be spoofed)
- Run exactly one instance of the deletion job loop, or set `JOBS_ENABLED=false`
  on all but one instance and schedule `python -m app.jobs` daily.
- Rate limits are in-memory per instance; if you scale out, put a shared
  limiter (or the host's WAF/rate limiting) in front.

## 3. Cloud project hardening (blocker)

- **App Check**: in the console, open App Check and click *Get started* (this
  enables the API). Register the Android app with the **Play Integrity**
  provider using the release (and Play App Signing) certificate SHA-256, add
  debug tokens for development builds, then turn on **enforcement** for
  Firestore. Set `REQUIRE_APP_CHECK=true` on the server: it then checks every
  endpoint, including the email sign-in ones.
- **API key restriction**: in Google Cloud Console > Credentials, restrict the
  Android API key to package `app.citadel.vault` + your signing SHA-1, and to
  the APIs the app uses.
- **Sign-in providers**: leave every provider (Email/Password, Google, ...)
  **disabled**. Citadel signs in only with server-minted custom tokens.
- **Security rules**: deploy with `scripts/deploy_firebase.ps1` (already
  hardened: owner-only, schema-validated, no client hard deletes).
- **Budget alerts** on the cloud project and the object storage account.
- **Project naming**: the current project ID contains "bitwarden" and is
  compiled into the app. Project IDs cannot be renamed; for production create a
  new project with a neutral ID and regenerate `firebase_options.dart` /
  `google-services.json`.
- Object storage bucket: private (no public URL), lifecycle rule for
  incomplete multipart uploads, CORS not needed.

## 4. Build

```powershell
flutter build appbundle --release --obfuscate --split-debug-info=C:\secure\citadel-symbols\<version> `
  --dart-define=CITADEL_API_URL=https://api.yourdomain.com
```

Keep the `split-debug-info` folder privately per version (needed to read
crash stack traces); never upload it publicly.

## 5. Play Console listing (blocker)

- **Privacy policy URL** (required: the app handles email addresses and uses
  the camera). It must describe: email used for sign-in codes; vault content
  is end-to-end encrypted and unreadable by you; breach checks send only a
  5-character hash prefix; camera used only to scan QR codes on-device.
- **Account deletion**: Play requires an in-app path (present: Settings >
  Delete account) **and** a web page where users can request deletion without
  the app. Publish one (e.g. a form that sends the deletion code flow).
- **Data safety form** (suggested answers):
  - Collected: *Email address* (account management, required).
  - Collected: *Device or other IDs* - a one-way hash of the OS install id
    combined with the account id, used only to merge duplicate registrations
    of the same phone in the device list (app functionality, required).
  - *App activity / user content*: stored only end-to-end encrypted; you
    cannot read it. Declare "Files and docs / Other user content" as
    collected, encrypted, for app functionality.
  - Data encrypted in transit: **Yes**. Users can request deletion: **Yes**.
  - No data shared with third parties; no ads; no analytics.
- **Permissions**: Camera (QR codes for 2FA), Biometric (unlock). No others.
- Target API level 36 (met). 64-bit native code (met).
- Use your own app name and icon only - do not reference other password
  managers' names or trademarks in the listing.

## 6. Before each release

- `venv\Scripts\python -m pytest backend` and `pip-audit -r backend/requirements.txt`
- `cd firebase; npm run test:rules`
- `cd frontend; dart analyze lib test integration_test`
- On-device suite: `scripts\run_device.ps1 -Tests`
