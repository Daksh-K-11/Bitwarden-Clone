# Citadel security model

Citadel is a zero-knowledge, end-to-end encrypted password and secrets manager.
This document describes what is protected, how, and — just as importantly —
what is **not** protected.

## 1. Threat model

| Adversary | Protected? |
|---|---|
| Cloud provider / server operator (Firebase, Cloudflare R2, broker API) reading vault data | **Yes** — only ciphertext and minimal sync metadata are ever uploaded. |
| Network attacker | **Yes** — TLS plus end-to-end encryption (HTTPS alone is *not* relied on). |
| Malicious server tampering with ciphertext (swap, move, replay, downgrade) | **Detected** — AAD binding, monotonic `seq`, envelope versioning, KDF bounds. |
| Stolen / lost locked phone | **Yes** — vault data needs the master password (or a hardware-released key). SQLCipher protects metadata at rest. |
| Malware with root on an *unlocked* device, or a compromised OS | **No** — no app can defend against this. |
| Someone who knows your master password | **No.** |
| You forgetting the master password | **No recovery** (see §9). |

## 2. Primitives (all from libsodium 1.0.22, audited, via FFI)

| Purpose | Primitive |
|---|---|
| Password KDF | Argon2id (`crypto_pwhash`, ALG_ARGON2ID13), 16-byte random salt per vault |
| Record encryption | XChaCha20-Poly1305-IETF, 192-bit random nonce per encryption |
| Subkeys | HKDF-SHA-256 expand (`crypto_kdf_hkdf_sha256`) with distinct contexts |
| Files / backups | secretstream XChaCha20-Poly1305 (64 KiB authenticated chunks, FINAL tag) |
| Device identity | Ed25519 (`crypto_sign`) |
| Key delivery to devices | X25519 sealed boxes (`crypto_box_seal`) |
| Randomness | `randombytes_buf` / `randombytes_uniform` (OS CSPRNG, unbiased) |

No primitive is implemented by hand. TOTP uses HMAC-SHA1/256/512 from
`package:crypto` (dart-lang) — TOTP itself is a protocol, not a cipher.

Keys live in `SecureKey` buffers (sodium_malloc: guard pages, mlock,
PROT_NOACCESS while idle, zeroed on dispose). Dart `String`s (e.g. a password
typed into a text field) cannot be wiped; this is a platform limitation.

### Argon2id parameters

Defaults to **64 MiB, 3 iterations** (measured ~420 ms on a Samsung M34).
Presets: 128 MiB/4, 256 MiB/4. OWASP minimums for Argon2id (m=19 MiB/t=2 or
m=46 MiB/t=1) are exceeded. Parameters loaded from storage or the cloud are
validated against hard bounds (ops 2–10, 19 MiB–1 GiB) so a tampered profile
can neither weaken derivation nor exhaust device memory.

## 3. Key hierarchy

```
master password ──Argon2id(salt, ops, mem)──▶ MK (32 B, never stored)
                                             └─HKDF "citadel/v1/kek"──▶ KEK (never stored)
                                                                          │ wraps
CSPRNG ──────────────────────────────────────────────────────────▶ VEK (32 B, stored only wrapped)
                                                                          │ HKDF
          ┌───────────────────┬────────────────────┬───────────────────┬──┴──────────────┐
      records key      attachment wrap key      backup key        conflict key
```

* Stored: `{vaultId, kdf params, salt, wrappedVek, keyGeneration}` (no secrets).
* **Change master password** — new salt, new KEK, re-wrap the same VEK. O(1); no
  item re-encryption. Other devices pick up the new wrapped VEK on next sync.
  Old backups still open with the password that was current when they were made.
* **Rotate vault key** (Settings › Rotate) — new VEK; every record re-encrypted,
  every attachment file key re-wrapped, `keyGeneration` incremented. Other
  devices detect the higher generation and require the master password.
  Biometric/PIN unlock is reset because those wrap the old VEK. Attachment
  *contents* keep their per-file keys (only the wrapping changes); if you
  believe file keys themselves leaked, re-upload those attachments.
* **One password.** There is no account password. Sign-in is passwordless:
  the broker emails a one-time 6-digit code (HMAC-hashed at rest, 10-minute
  expiry, single use, 5 attempts, resend cooldown and hourly cap, identical
  responses for new and existing emails) and returns a Firebase custom token.
  The email code proves *who you are*; the master password - never sent
  anywhere - is what *decrypts* the vault. Neither the master password, KEK
  nor VEK ever leaves the device.

### If someone gets into your email

They can sign in to your account but see only ciphertext: without the master
password nothing can be decrypted, and AEAD + AAD binding means they cannot
forge or move items undetected. What they *could* do is delete or overwrite the
server copy (e.g. tombstone records) - which is why encrypted local backups
exist and run daily. Deleting the account always requires a fresh email code.
Protect the mailbox with 2-step verification.

### Account deletion (30-day grace period)

Deleting requires typing a confirmation word **and** a fresh email code. The
account is then *scheduled*, not erased: a `pendingDeletion` custom claim makes
the security rules lock all of its data, every device's session is revoked, and
an email is sent immediately with a second reminder at day 15. Signing in again
with the same email before day 30 offers **Restore my vault** (data intact) or
**Start fresh** (old data erased immediately, same email continues). At day 30
the broker's job (`run_due`, also runnable as `python -m app.jobs`) permanently
deletes R2 objects, Firestore data and the auth user. Already-issued ID tokens
remain valid for up to an hour after revocation (Firestore cannot check
revocation), but only ciphertext is reachable during that window.

## 4. Record format and AAD

Every encrypted value is an envelope `version(1) | alg(1) | nonce(24) | ct||tag`.
The two header bytes are part of the AAD (no algorithm/version confusion).
Records additionally bind `citadel:v1|record|<kind>|<vaultId>|<recordId>` as AAD,
and the decrypted JSON's `id` is re-checked. Consequences, all covered by tests:

* ciphertext moved to another record id, kind or vault → authentication failure;
* any flipped bit → failure; truncated files/backups → failure;
* a server replaying an *older* valid ciphertext under a new revision is rejected
  via the encrypted monotonic `seq` counter (rollback protection).

What the server can see: record ids (random UUIDs), kind (item/folder/tag),
revision numbers, timestamps, ciphertext sizes, device ids, and the number of
records. Names, URLs, usernames, item types, folders, tags, favourites, trash
state, attachment names/types/sizes are all inside the ciphertext.

## 5. Local storage

* **SQLCipher 4.x** (raw 256-bit key, `cipher_memory_security=ON`,
  `secure_delete=ON`, `temp_store=MEMORY`, WAL pages are encrypted too). The app
  refuses to start on a SQLite build without SQLCipher. The DB key is random per
  install and kept in Keystore-backed secure storage, independent of the VEK, so
  ciphertext can sync while the vault is locked — every sensitive record inside
  is additionally VEK-encrypted.
* `flutter_secure_storage` (Android: AES-GCM, Keystore-wrapped key) holds the
  wrapped VEK material, DB key, PIN/biometric blobs and device identity keys,
  with `resetOnError: false` (the plugin default would silently wipe storage on a
  Keystore error — catastrophic for a vault).
* `android:allowBackup=false` + data-extraction rules: app data is excluded from
  Google cloud backup and device-to-device transfer.
* Decrypted attachment previews are held **in memory**; the only plaintext
  directory (`cache/citadel_previews`) is overwritten and deleted on lock and
  on start. Plaintext exports are written straight to the location you pick via
  the system file dialog and never staged in a temp file.
* The search index exists only in memory while unlocked and never includes
  passwords, card numbers/CVVs, private keys, recovery phrases, TOTP secrets,
  hidden custom fields, or (unless enabled) notes.

## 6. Unlock methods

* **Master password** — always available. Exponential back-off after 5 failures
  (persisted across restarts) on top of Argon2id cost.
* **Biometrics / device credential (Android)** — an AES-256-GCM key in the
  Android Keystore (StrongBox when present) created with
  `setUserAuthenticationRequired(true)`, per-use authentication and
  `setInvalidatedByBiometricEnrollment(true)`. The VEK is wrapped by it and the
  OS only performs the decryption inside a successful `BiometricPrompt` bound to
  a `CryptoObject`. Biometrics therefore *release a key*; patching the app to skip
  the prompt yields nothing. Re-enrolling a fingerprint invalidates the key.
  Only Class 3 ("strong") biometrics can do this — many Samsung face-unlock
  implementations are Class 2 and will not be offered.
* **App PIN** — VEK wrapped by Argon2id(PIN, device salt). The blob never leaves
  the device and is deleted after 5 wrong PINs. New PINs need **6–12 digits**:
  the 5-attempt limit is enforced by the app, so an attacker who extracts the
  blob from a rooted device could guess offline; 10^6 Argon2id guesses take
  days rather than the ~hour 4 digits would. PINs set earlier keep working.
* `local_auth` is used as an extra *UX gate* (re-prompt items, card details,
  revoking devices) on top of an already-unlocked vault.

Auto-lock: inactivity timeout, lock on background (on by default), manual lock.
While the app is not in focus an unlocked vault is covered by a blurred privacy
screen, and the system never captures a recents snapshot (Android 13+).
On lock: all keys disposed (zeroed), decrypted vault/search index dropped,
clipboard cleared if it still holds our value, preview files wiped, breach-check
cache cleared. `FLAG_SECURE` blocks screenshots and the recent-apps thumbnail
(on by default in release builds; debug builds default it off for development).

## 7. Clipboard

Only the requested field is copied. On Android 13+ copies carry
`EXTRA_IS_SENSITIVE`, hiding the value from the clipboard preview overlay.
After the timeout (default 30 s, configurable, can be disabled) the app compares
a SHA-256 of the current clipboard with what it copied and clears **only if it
still matches** — your own copies from other apps are never wiped.
Platform limits: Android 10+ forbids clipboard reads while the app is in the
background, so the check is retried when you return; if the process is killed,
the timer dies (Android 13+ auto-clears the clipboard after ~1 hour). iOS shows
a "pasted from" banner on every read, so on iOS the app clears at the timeout
only if it never left the foreground since copying. Clipboard contents are never
logged or persisted.

## 8. Cloud, sync and devices

* Firestore stores encrypted records under `users/{uid}/…`; security rules
  (`firebase/firestore.rules`, emulator-tested) enforce owner-only access,
  verified email, strict schemas and sizes, server-side revision increments
  (`rev == old + 1`), immutable `kind`/`createdAt`, no key-generation rollback,
  one-way device revocation, and **record writes only from registered,
  non-revoked devices**. Everything else is denied.
* Firestore's own offline cache is disabled; the SQLCipher DB is the offline store.
* R2 objects (attachments, backups) are encrypted before upload. The app never
  holds R2 credentials: the FastAPI broker verifies the Firebase ID token
  (`check_revoked=True`, verified email, optional App Check), derives the object
  key `users/{uid}/{kind}/{uuid}` itself, and returns a presigned URL valid for
  5 minutes for exactly one object, with Content-Length in the signature.
* Each device has an Ed25519 identity and an X25519 key (secret halves in secure
  storage); the device record includes a self-signature proving key possession.

### One entry per physical device

A device id lives in this device's secure storage, so a reinstall, sign-out,
account restore or "start fresh" creates a new one. To keep the device list
honest:

* each registration carries `hwTag` = SHA-256("citadel-device-tag:v1" | uid |
  OS install id) - the raw OS id never leaves the device and the hash matches
  only within one account;
* on registering (and once per app start), the device revokes its own older
  registrations with the same tag - their keys were wiped and can never be used
  again;
* signing out marks the device revoked first (best effort);
* identity creation is single-flight, so concurrent first calls cannot mint two
  ids;
* revoked / signed-out entries are collapsed under "Signed out" in the UI.

The rules allow `hwTag` to be added once and never changed.

### Limits of revocation (important)

Revoking a device marks it revoked; the rules then refuse its record writes, and
the honest client wipes its local vault and signs out on its next sync.
However:

* a device that already downloaded and decrypted the vault **keeps whatever it
  has** if it never reconnects (or is malicious) — remote revocation cannot
  delete data from a device you no longer control;
* clients can never hard-delete cloud data (deletes are tombstones; account
  deletion runs server-side), so a stolen or revoked-but-signed-in device cannot
  wipe the cloud copy;
* **sessions are device-bound**: every sign-in token is minted by our server
  with the device id (`did` claim). The rules refuse every read and write from
  a session whose device is revoked, a device can only register under its own
  session's id, and records must name the writing session's device. Storage
  grants also require an active device. A session is (re)bound only with a
  fresh Ed25519 signature by the device's registered key (`/v1/auth/bind`,
  5-minute window). So revocation cuts off a still-signed-in device at once,
  and it cannot re-register under a new id. If the revoked device had the
  vault key, still change your master password **and rotate the vault key**:
  anything it already downloaded stays on it.

## 9. Forgotten master password

There is **no recovery mechanism**, by design. Nobody — including the
operator — can derive your key. If you forget it:

* an *unlocked* device (or one with biometric/PIN unlock still valid) can still
  open the vault, export it, or set a new master password;
* otherwise all vault data, synced copies and vault-mode backups are permanently
  unreadable. Password-protected exports open with their own export password.

Resetting the Firebase *account* password only restores sign-in, not decryption.

## 10. Backups and exports

* `.citadel` archives: magic + header JSON + secretstream ciphertext of JSON
  lines (folders, tags, items, attachment chunks, `end` record). The stream key
  is `HKDF(baseKey, "citadel/v1/archive|" + SHA-256(header))`, so any header edit
  fails decryption; FINAL tag + `end` counts detect truncation.
* Vault-mode (automatic daily, manual, pre-destructive): restorable with the
  master password current at backup time, on any device.
* Password-mode (encrypted export, default export option): Argon2id(export password).
* Plaintext JSON/CSV exports require typing `EXPORT` after a warning.
  CSV cells starting with `= + - @` are quoted against spreadsheet formula injection.
* A safety backup is taken automatically before restore, empty-trash, folder
  deletion with items, and key rotation — the action aborts if it fails.
* Backups or exports you saved outside the app **cannot be deleted remotely**,
  including by account deletion.

## 11. Payment cards and CVV

Card numbers, CVVs and PINs are encrypted like everything else and require
device re-authentication to reveal or copy (configurable). CVV storage is **off by
default**: PCI DSS forbids merchants from storing card security codes after
authorisation, and keeping number + expiry + CVV together means anyone with your
unlocked vault can make card-not-present purchases. Enabling it shows that
warning. Storing a card PIN carries a similar warning (ATM fraud).

### Card autofill — investigated, not implemented

* Android: possible via a custom `AutofillService`. It would have to decrypt card
  data in a separate service context, ideally behind its own BiometricPrompt, and
  field detection on payment pages is unreliable. Chrome uses its own autofill for
  card fields unless the user switches Chrome to "autofill using another service".
* iOS: third-party apps cannot supply payment-card autofill (credential
  providers only cover passwords/passkeys).

Decision: not shipped in v1, to avoid weakening the security model with a
background decrypt path. Copy-with-re-auth covers the use case. The item model
already contains everything an AutofillService would need.

## 12. Breach checks (Have I Been Pwned)

Opt-in. SHA-1 computed locally; only the first 5 hex chars are sent to
`api.pwnedpasswords.com/range/…` with `Add-Padding: true`; suffixes are compared
locally; results are kept in memory only. The password, the full hash and the
matching suffix never leave the device. Nothing is changed automatically.

## 13. Logging, analytics, crash reports

No analytics or crash-reporting SDKs are included. The app logger is compiled
out of release builds and, by policy, only ever logs static text, record ids and
exception *types* — never values, keys, tokens, clipboard contents or ciphertext.
The broker logs uid, operation and object size only. No favicons are fetched
(that would leak which sites are in your vault); items use letter/type avatars.

## 14. Known limitations / roadmap

* Background sync is Android-only (iOS needs BGTaskScheduler setup).
* Rate limits are per server process; use a shared limiter or edge rate
  limiting when running several instances.
* iOS native biometric key binding (Keychain `.biometryCurrentSet` access
  control) is not implemented yet; iOS builds fall back to master password/PIN.
* Optional Google/Apple sign-in, multi-device enrollment by QR approval
  (X25519 sealed-box VEK hand-off), markdown notes.

## 15. Security review — 2026-12-01

Reviewed: Android build and manifest, on-device storage, crypto, unlock
methods, clipboard, cloud rules, backend broker, email codes, error handling,
user-visible text, dependencies, git history.

Fixed in this review:

* **Clients can no longer hard-delete** anything in the cloud database (anti-
  wipe); rules tests cover it. Unused client delete APIs removed.
* **User-facing errors are sanitised** (`core/util/user_errors.dart`): raw
  exception text, library names, error codes, URLs and hostnames never reach
  the screen.
* **No internal or vendor names in the UI**: crypto and infrastructure are
  described in plain language.
* **Release builds refuse non-HTTPS** server addresses.
* **Release signing** must come from a private upload key (no debug-key
  fallback); **R8** shrinking/obfuscation and resource shrinking enabled; Dart
  built with `--obfuscate --split-debug-info`.
* **PIN minimum raised to 6 digits.**
* **Clipboard auto-clear** now runs natively and works while the app is in the
  background (previously it could silently give up).
* Backend **fails closed** (`ENV` defaults to production), adds `no-store` /
  `nosniff` headers, supports a trusted `X-Forwarded-For` for rate limits behind
  a proxy, and no longer reveals configuration in health checks or errors.

Verified unchanged and sound: libsodium primitives with random 192-bit nonces
and AAD binding; KDF bounds (no downgrade); Keystore-bound biometric key;
random 256-bit database key in Keystore-backed storage; plaintext never written
to disk except wiped previews; no app backup / device transfer; cleartext
blocked in release; logs compiled out of release; OTP hashed with a server
pepper, single use, attempt- and rate-limited, no account enumeration; ID
tokens checked for revocation; presigned URLs single-object, 5 minutes,
size-bound; no secrets in git history; `pip-audit`: no known vulnerabilities.

Open items needing an account owner are tracked in `docs/RELEASE_CHECKLIST.md`
(upload key, HTTPS hosting, App Check enforcement, API-key restriction,
privacy policy, web account-deletion page, Data safety form).

## 16. Background sync, inbox and tombstone collection (2026-12-01)

* **Locked background sync (Android, WorkManager)**: hourly with network and
  battery-not-low constraints, plus one run as soon as the network is
  available after the app closes with edits still queued. It uses only the
  database key and the cloud session, never the vault key. It uploads queued
  (already encrypted) edits and downloads incoming changes into an
  `remote_inbox` table **without decrypting or trusting them**. At the next
  unlock the foreground sync authenticates each staged change, including the
  rollback check, before applying it. Conflicts, key rotation, revoked devices
  and long-offline re-syncs are always left to the unlocked foreground sync.
* **Tombstone GC**: the server deletes tombstones older than 180 days (daily
  job). A device whose last pull is older than 150 days does a full re-sync
  and drops synced records the server no longer has; unsynced local work is
  kept and uploaded.
