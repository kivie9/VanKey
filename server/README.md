# VanKey Server (Cloudflare Worker + D1)

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/kivie9/VanKey/tree/main/server)

Click the button above to create the Worker and the D1 database in your Cloudflare account. It asks for `TOKEN_SECRET` and `REGISTER_CODE` (see `.dev.vars.example`). After deploying, run `npx wrangler d1 migrations apply vankey --remote` to create the tables.

This button has not been tested end to end. The Worker also needs the R2 bucket for [daily backups](#daily-backup): if deployment fails on R2, follow [the manual steps](#deploying-to-cloudflare-one-time-setup) instead. If it succeeds, check in the dashboard that `database_id` points to your own database and that the bucket exists, then add the 30-day expiry rule (`npx wrangler r2 bucket lifecycle add vankey-backups expire-30-days d1/ --expire-days 30`).

The server **only stores the encrypted vault** and sign-in information. It can never read your passwords, 2FA codes or vault content.
Runs for free on Cloudflare's free plan. One server can serve many users (200 accounts by default).

## How it works

- Sign in with a **username + password**. New usernames are 6 to 32 characters (sign-in still accepts older 3 to 5 character names): lowercase letters, digits, dots, underscores, hyphens. The app derives a key from the password with Argon2id and sends only that key; the server hashes it again with PBKDF2 before storing it. The original password never leaves the device.
- **One password for both the account and the vault.** The key that opens the vault is derived separately on the app side (different salt, stored in the vault file), so the sign-in key kept by the server cannot open the vault.
- **Open registration:** anyone can create an account, with limits to protect the free quota: up to `MAX_USERS` accounts (default 200), each IP can register up to 10 times (then locked for 1 hour), each account can have up to 20 devices (the least recently used device is removed).
- **Invite code (optional):** set the `REGISTER_CODE` secret (at least 12 characters) and account creation requires the exact code. Use it to invite people privately, or to close registration temporarily (set a code nobody knows). A code shorter than 12 characters closes registration.
- Access tokens last 15 minutes; refresh tokens **rotate** on every use, and the server stores only their hashes. Each token lasts 90 days from sign-in and is **not extended** on rotation. Removing a device takes effect immediately.
- **Detecting a leaked token:** if an old refresh token (already replaced) is used **more than 60 seconds** later, the server removes that device and the real device must sign in again. During the first 60 seconds, a just-replaced token is still issued once more: this covers a device that resends because a network response was lost, or two parallel refresh requests, so the user is not signed out.
- After 5 consecutive failed sign-ins (or wrong invite codes) from one IP, the IP is locked with increasing delays (30 seconds, doubling each time, up to 15 minutes); IPv6 is grouped by /64. Per-account limits are higher (20 attempts), but an account lock lasts at most 1 minute. Counters are updated atomically, non-existent usernames do not create new database rows, and old rows are cleaned up.
- **A real IP is required:** the server takes the IP from the `cf-connecting-ip` header. If the header is missing, registration, sign-in and password change return a 500 `misconfigured` error instead of putting everyone into one shared lock. On Cloudflare this header is always present. If you run the server behind another proxy, that proxy must set this header (and only from the outside, so clients cannot send it themselves). The local test server `dev/serve.ts` takes the IP from the socket.
- **Per-item sync** (`/v2`, see [sync.md](../docs/technical/sync.md)): every item is its own encrypted row. Devices download only the rows changed since their last sync, and a row is written only if the device knows its current revision. If another device wrote first, that row reports a conflict and the app merges and retries.

- **Unlock history** (`/v2/unlock-events`): the apps send one encrypted row per unlock to its own table; see [sync.md](../docs/technical/sync.md) section 5. It is not part of the backup. Needs migration `0009`.

## Web app (read-only)

The same Worker serves a small web app at **`/app/`** (opening the server address in a browser redirects there). Sign in with the same username and password as the app; the vault is downloaded and decrypted in the browser. It can search, show and copy passwords and 2FA codes, and works offline after the first visit (service worker). It **never uploads** a vault: add and edit items in the app. The sidebar also shows the unlock history (the encrypted rows from `/v2/unlock-events`, decrypted in the browser) and the sign-in history: the account's sessions from `GET /devices`, which leaves out signed-out and removed sessions and failed sign-ins. Devices are removed in the app. Two tools run only in the browser and save nothing: a password generator (same rules as the app) and a quick 2FA code from a pasted Base32 key or `otpauth://` link.

- Source: `web/` (TypeScript + Preact, about 35 KB gzip in total). `wrangler deploy` and `wrangler dev` build it into `public/` automatically (`npm run build:web`).
- Crypto: Argon2id from `hash-wasm` in a Web Worker (about 0.3 s on a PC), XChaCha20-Poly1305 from `@noble/ciphers`, HKDF/HMAC from WebCrypto. Checked against vectors produced by the Dart core (`app/test/vectors/web-v1.json`, made by `app/tool/make_web_vectors.dart`).
- Security headers (strict CSP, no third-party code, `frame-ancestors 'none'`) are written to `public/_headers` by `web/build.mjs`. Scripts carry Subresource Integrity hashes.
- Updates: a new version waits until you press **Update** in the page, or until every VanKey tab is closed (standard service worker behavior), so an open page is not reloaded while you use it. This is not a security control: the browser fetches `sw.js` from the server, and a malicious one can activate itself (see A14 in the [threat model](../docs/technical/threat-model.md)).
- Reloading the page keeps the vault open in that tab. It locks when the tab is closed, after 15 minutes without use, or with the Lock button. The tab keeps the vault key encrypted in `sessionStorage` with a non-extractable AES key in IndexedDB (`web/src/app/tab-session.ts`).
- Showing or copying a secret field asks for the password again if it was last entered more than 2 minutes ago. 2FA codes are shown without asking.
- Type check: `npm run check:web`. Tests: `npm test`.

## Local testing (no Cloudflare needed)

You only need Node 22.6+ (no packages to install) for the API. The web app needs `npm install` once:

```powershell
cd server
npm run build:web              # optional: build the web app so the local server also serves /app/
node dev/serve.ts 8787          # stored in memory, lost when stopped
npm test                        # server tests (including real SQL on SQLite) and web crypto tests
```

To use this server from the app, choose **Host it yourself (self-host)** and enter `http://127.0.0.1:8787` (or `http://10.0.2.2:8787` from the Android emulator). The `http://` address is only accepted for local machines.
The test server allows open registration. To test with an invite code, set the `REGISTER_CODE` environment variable (at least 12 characters).

## Deploying to Cloudflare (one-time setup)

You need a Cloudflare account (free), [Git](https://git-scm.com/) and [Node.js](https://nodejs.org/) 22.6 or newer. Get the code first:

```powershell
git clone https://github.com/kivie9/VanKey.git
```

1. Install the tools and sign in:
   ```powershell
   cd server
   npm install
   npx wrangler login
   ```
2. Create your database:
   ```powershell
   npx wrangler d1 create vankey
   ```
   In `wrangler.toml`, **replace** the existing `database_id` with the one just printed. The value in the repository belongs to the official server and does not work in your account.
3. Decide about [daily backups](#daily-backup). `wrangler.toml` has them **on**, so do one of these before deploying:
   - Keep them: turn on R2 in the Cloudflare dashboard, then create the bucket:
     ```powershell
     npm run backup:setup
     ```
   - Skip them: delete the `[triggers]` and `[[r2_buckets]]` blocks from `wrangler.toml`.
4. Create the tables (run again after each server update that includes a new migration, **before** deploying):
   ```powershell
   npm run db:migrate
   ```
5. Set the token signing secret (a random string of at least 32 characters; **store it somewhere safe**; changing it makes every device sign in again):
   ```powershell
   npx wrangler secret put TOKEN_SECRET
   ```
6. (Optional) set an invite code to restrict registration:
   ```powershell
   npx wrangler secret put REGISTER_CODE
   ```
7. Deploy:
   ```powershell
   npm run deploy
   ```
   Wrangler prints an address like `https://vankey.<your-account>.workers.dev`. Opening it in a browser should show `{"ok":true,"service":"vankey"}`.
8. [Install the app](../README.md#install). On the first screen choose **Host it yourself (self-host)** (Vietnamese: **Tự dựng máy chủ (self-host)**), enter the address from step 7, then choose *Create account* (enter the invite code if you set one).
9. On a second device: choose **Host it yourself (self-host)** again, enter the address and *Sign in* with the same username and password. The vault opens automatically.

The official apps still link to the official Terms and Privacy pages and check the official GitHub repository for updates. To change that, see [Run your own version](../README.md#run-your-own-version).

### Alternative: deploy through Git (Workers Builds in the Cloudflare dashboard)

Use this when you want Cloudflare to build and deploy automatically on every push to GitHub, instead of running `wrangler` on your computer. Fork the repository first, so that you can commit your own settings.

**Preparation (before clicking Deploy):**

1. Dashboard → Storage & Databases → D1 → *Create database*, name it `vankey`, copy the `database_id`.
2. In your fork, edit `server/wrangler.toml`: replace the existing `database_id` with the id you copied.
3. Backups: either turn on R2 and create a bucket named `vankey-backups` in the dashboard, with a lifecycle rule that deletes objects under `d1/` after 30 days, or delete the `[triggers]` and `[[r2_buckets]]` blocks from `server/wrangler.toml`.
4. Commit and push.

**"Set up your application" screen:**

| Field | Value |
|---|---|
| Project name | `vankey` (must match `name` in `wrangler.toml`) |
| Root directory (under Advanced settings) | `server` (the Worker is in a subfolder, not the repo root) |
| Build command | leave empty |
| Deploy command | `npx wrangler d1 migrations apply vankey --remote && npx wrangler deploy` |
| Preview command | leave as `npx wrangler preview` |

The deploy command above creates the tables and then deploys; migrations that were already applied are skipped, so running it again is safe.

**After the first deployment:**

1. Workers & Pages → `vankey` → Settings → Variables and Secrets → Add, type **Secret**, name `TOKEN_SECRET`, value a random string of at least 32 characters (store it safely), then Deploy to apply. Without this secret, the server cannot sign anyone in. To use invite codes, add the `REGISTER_CODE` secret in the same way.
2. Open `https://vankey.<your-account>.workers.dev`; it should show `{"ok":true,"service":"vankey"}`.
3. Connect the app as in step 8 above.

**Common errors:** no `wrangler.toml` found means the Root directory is not set to `server`; a `database_id` error means your own id was not pasted and pushed; an R2 or bucket error means step 3 was skipped.

### Account API

- Forgotten password (`/auth/recovery`, `/auth/recover/*`, `/auth/vault-reset*`): see [sync.md](../docs/technical/sync.md) section 6. **Needs migration `0010`, which must be applied before the new code is deployed**: the new code reads the new columns on every signed-in request, so without them all of those requests fail. With Git deploys, check that the deploy command applies migrations first (as in the table above). `RESET_DELAY` (seconds) shortens the 48-hour wait on the local test server only.
- `POST /auth/password` `{authKey, newAuthKey}` (token required): changes the account password. The correct current password is required; wrong attempts are counted and locked like sign-in. All other devices of the account are removed. The app calls this when you change the password in Settings, before changing it on the device.
- `DELETE /account` `{authKey}` (token required): permanently deletes the account, the vault and all devices. Cannot be undone.
- The authKey has already been through Argon2id on the device. The server hashes it again with PBKDF2 at 5,000 iterations, to stay within the free plan's CPU limit.

## Daily backup

A Cron Trigger copies accounts and encrypted vaults to the R2 bucket `vankey-backups` every day. Create the bucket and its 30-day expiry rule once with `npm run backup:setup` **before** deploying (step 3 of the setup); this needs R2 turned on in your Cloudflare account. If you do not want backups, delete the `[triggers]` and `[[r2_buckets]]` blocks in `wrangler.toml`. Restore steps: [operations notes](../docs/operations/operations-notes.md), section 2.1.

## Known limitations

- Per account: at most 5,000 records and 10 MB in total; 256 KB per record. Beyond that, the server returns 413. Each write request carries at most 20 records, to stay within D1's per-request query limit.
- Rate limits are stored in D1 (per IP and per account); Cloudflare's rate limiting feature is not used. On the `workers.dev` domain, WAF rules are not available.
- Because registration is open, strangers can create accounts until `MAX_USERS` is reached. To block it completely, set `REGISTER_CODE`.
- Automated tests run the D1 code on SQLite with the real migration files. Large syncs have not been checked against Cloudflare D1's limits.
