# Operations Notes

For the people who hold the signing keys and the Cloudflare and Google Cloud accounts. Contains no secrets: all real values are stored only in their separate, secure locations.

## 1. Things that must be stored separately

| Item | Where | If lost | Where to keep it |
|---|---|---|---|
| Android signing key `.jks` and its password | `%USERPROFILE%\vankey-signing` (created by `app/scripts/create-android-signing-key.cmd`) | Updates can no longer be installed over the released app | Two places off the computer: a USB drive in a safe, and an encrypted copy in a private cloud |
| `app/android/key.properties` | On the computer, not committed to git | It has to be recreated from the key | Same place as the key |
| Worker secret `TOKEN_SECRET` | `wrangler secret put` (cannot be read back) | Every device must sign in again | Password manager |
| Worker secret `REGISTER_CODE` (if set) | `wrangler secret put` | Existing accounts are not affected | Password manager |
| Cloudflare and Google Cloud sign-in | The publisher's accounts | Cannot deploy or change OAuth | Two-factor authentication enabled |

Never commit `.jks` files, `key.properties`, vault or backup files (`.vkv`, `.vkbackup`), or CSV exports containing passwords.

## 2. Cloudflare server

- Worker `vankey`, D1 database `vankey` (see `server/wrangler.toml`).
- Update: run `npm run db:migrate` **before** `npm run deploy`, because new migrations must exist before the new code runs.
- Changing `TOKEN_SECRET` invalidates every refresh token. Change it only if you suspect exposure, and warn users in advance.
- Backups: see section 2.1.
- Limit per account: 5,000 records and 10 MB in total, 256 KB per record (`server/src/handler.ts`).
- Keep an eye on the free-plan quotas in the Cloudflare dashboard.

### 2.1 Backup and restore

A Cron Trigger runs every day at 18:00 UTC (01:00 in Vietnam) and writes `d1/vankey-<time>.json` to the private R2 bucket `vankey-backups` (`server/src/backup.ts`). A lifecycle rule deletes files after 30 days. Set up the bucket once with `npm run backup:setup`; never give it public access.

- **Contents:** `users`, `vault_meta`, `vault_records`. Vaults are encrypted, but the file also holds usernames and login-key hashes, so treat it as sensitive. Device sessions and sign-in counters (which hold IP addresses) are left out: after a restore, every device signs in again.
- **Check that it works:** open the bucket in the Cloudflare dashboard and look for a file from the last day. Failures appear in the Worker's logs. A backup that stops running is not reported anywhere else.
- **Limit:** the whole database is serialised in one run. If it grows past the Worker's CPU limit for the plan, the run fails and no file is written.
- **Same account:** R2 and D1 share one Cloudflare account. Download a copy from time to time and keep it somewhere else.

**Restore into a new, empty database** (run in `server/`; the file name comes from the dashboard):

1. `npx wrangler r2 object get vankey-backups/d1/<file> --remote --file backup.json`
2. `node dev/restore-backup.ts backup.json restore.sql`
3. `npx wrangler d1 create vankey-restored`, then put its name and `database_id` in `wrangler.toml`.
4. `npx wrangler d1 migrations apply vankey-restored --remote`
5. `npx wrangler d1 execute vankey-restored --remote --file restore.sql`
6. Delete any account that was deleted after the backup was made, then `npm run deploy`.
7. Delete `backup.json` and `restore.sql`.

Restore into a database that has the same migrations as the backup. To undo a mistake made recently in the live database, D1 Time Travel is the other option (`npx wrangler d1 time-travel --help`).

Apps that synced after the backup was made are ahead of the restored data. They detect the older server data and upload what they have again.

## 3. Google Drive

Follow [google-drive-setup.md](google-drive-setup.md). Key points:
- There are two OAuth clients (Android and Desktop). The Android client is tied to the SHA-1 fingerprint of the release key, so changing the key means adding the new SHA-1.
- The consent screen must be in the "In production" state. If it stays in "Testing", tokens expire after 7 days and only 100 test accounts can be used.
- Each signing key (debug, release, Play App Signing) needs an Android OAuth client with the matching SHA-1.

## 4. Release

- **Android:** run `app/scripts/create-android-signing-key.cmd` once, then build according to `app/README.md`. Without `key.properties`, the build is signed with the debug key and shows a warning; CI stops completely.
- **Windows:** `app/scripts/build-windows.cmd` creates the zip and the installer from `app/installer/vankey.iss` (Inno Setup). The installer has not yet been tested on a clean Windows machine.
- **CI:** `.github/workflows/build.yml` builds Android, Windows and iOS. Pushing a `vX.Y.Z` tag creates a GitHub Release. Before tagging, change "Unreleased" in [CHANGELOG.md](../project/CHANGELOG.md) to the version number and date.
- The "Check for updates" button in the app reads GitHub Releases, so the Release must be named correctly for the app to recognise it.

## 5. Not done yet

See [STATUS.md](../project/STATUS.md). Still to do before a store release: the Play Console Data safety declaration, store listings and Windows code signing.

## 6. Opening registration to others

When public registration is opened, the operator holds other people's data. Complete the steps below before opening.

### 6.1 Before opening
- [ ] Check the legal links in the app open the live pages. The app points to `https://vankey.onigix.com` by default; pass `--dart-define=SITE_URL=...` only for a different address.
- [ ] Deploy the `site/` pages (Cloudflare Pages, build `npm run build`, variable `SITE_URL`). Check that the Privacy, Terms, Delete account and Security pages are current.
- [ ] Set the `REGISTER_CODE` secret if you only want to invite people you know; leave it empty to open to everyone (limited by IP and `MAX_USERS`).
- [ ] Run `npm run db:migrate`.
- [ ] Have a legal professional review the Terms and Policy (especially Decree 13/2023/ND-CP if there are users in Vietnam).

### 6.2 Requests from users
- **Account deletion:** users do it themselves in the app. If no device can still sign in, verify ownership as described on the Delete account page, then delete through Cloudflare D1 (delete the `users` row; the `devices`, `vault_meta` and `vault_records` tables follow through ON DELETE CASCADE). Record the date and the username handled, not the vault contents.
- **Access to data:** the server only holds encrypted data. Tell the user that the server cannot read the content, and list what the server stores (see section 2 of the Privacy page).
- **Response time:** stated on the Privacy page as `5 working days`.

### 6.3 Data breach
1. Define the scope: which data, how many accounts, since when. The server only keeps encrypted data, but usernames and IP addresses are not encrypted.
2. Revoke the exposed access (change `TOKEN_SECRET` if you suspect the token-signing key was exposed; every device must sign in again).
3. Notify the affected users by their registered email or a public channel, within `72 hours`.
4. Record the incident, its cause and the measures taken in the CHANGELOG.

### 6.4 Changing content later
- **Legal page content:** `site/src/pages/…` (Vietnamese: `dieu-khoan`, `quyen-rieng-tu`, `xoa-tai-khoan`, `bao-mat`; English: `en/terms`, `en/privacy`, `en/delete-account`, `en/security`). Edit, then redeploy the site. Update the "Last updated" date on each page.
- **Changing the terms version** (when the terms change and users must agree to the new version): change these three places together:
  1. `server/src/handler.ts`: `TERMS_VERSION`.
  2. `app/lib/core/sync/cloudflare_sync.dart`: `cloudflareTermsVersion`.
  3. The Terms page (both languages): the line "Terms version".
  Then run the server and app tests. Existing accounts keep the version they agreed to; the app does not yet ask users to agree again.
- **Links in the app:** default to `https://vankey.onigix.com`; override with `SITE_URL` at build time, no code change needed. Page paths are in `app/lib/app/legal.dart`; if you change a page path, update it there and in `site/src/pages`.
- **UI strings:** Vietnamese in the code, English in `app/lib/app/i18n_en.dart`. When adding a new string, add both.
- **License:** the source code is `AGPL-3.0-only` (see [LICENSE](../../LICENSE) and the License section of [README.md](../../README.md)).

### 6.5 Known code gaps
- Removed or expired device entries are not cleaned up automatically (the Privacy page states this).
- The app does not ask users to agree again when the terms version changes.
