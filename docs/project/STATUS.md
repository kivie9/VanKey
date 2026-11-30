# Status

What VanKey does today and what has not been verified. There is no public release yet.

## Features

- **Vault:** login, 2FA, API key, crypto wallet, card, Wi-Fi and note items; custom fields; secure notes; password history; tags; trash; search ignoring Vietnamese diacritics; duplicate finder.
- **2FA:** TOTP, HOTP, Steam Guard; QR scanning by camera and from images; QR display and export to Google Authenticator.
- **Import:** Google Authenticator, Aegis, 2FAS, Bitwarden, KeePass XML, 1Password `.1pux`, CSV, `otpauth` links.
- **Export:** encrypted backup, CSV, `otpauth` links, by tag.
- **Restore:** an encrypted backup can be merged into the current vault with its password or recovery key. It only adds: missing items come back, items in the trash are taken out, and an item that differs is added as a separate copy.
- **Protection:** auto-lock, slower retries after wrong passwords, password asked again before sensitive actions, biometric unlock (Android Keystore, Windows Hello), screenshot blocking (Android), clipboard clearing, security check with HIBP, local reminders.
- **Unlock history:** each unlock (method and device) and wrong password or recovery code, encrypted and stored apart from the vault. With the VanKey server, the history of all devices is collected (latest 500 entries). After unlocking, the app says how many wrong entries came before. The web app shows the history but records nothing.
- **Sync:** VanKey server or a self-hosted one (per-item sync, conflict screen, device list, password change, account deletion). The code also supports Google Drive (Android) and a folder (desktop); the first-run screen offers only the server (`Mvp.serverOnly`).
- **Web app:** read-only, served by the server at `/app/`. It shows the unlock history and the account's signed-in sessions (sign-in and last-activity time).
- **Interface:** Android and Windows layouts, light/dark/black themes, 6 accent colours, Vietnamese and English.

## Testing

Automated tests cover the core, the app, end-to-end sync against the local test server, the server (including SQL on SQLite) and the web crypto. The cryptography is cross-checked against libsodium and shared test vectors.

## Not verified yet

- Import with **real export files** from other applications.
- Restoring a backup on a real device.
- On real devices: QR scanning, scheduled notifications, screenshot blocking, fingerprint unlock, Windows Hello unlock.
- HOTP and Steam Guard against real services; QR export scanned with the real Google Authenticator.
- Google Drive sign-in (needs Google Cloud setup, see [google-drive-setup.md](../operations/google-drive-setup.md)).
- Breach check over a real network.
- Large syncs on Cloudflare D1 (per-request limits).
- The Windows installer on a clean machine; creating a GitHub Release from a tag.
- The website in Firefox and Safari on iOS; the 3D hero on a real phone.
- **No independent review** of the file format or the cryptographic code.

## Known limitations

- Cryptography runs in pure Dart: no side-channel guarantees, and erasing keys from memory is best effort.
- The vault key cannot be rotated from the app.
- iOS and macOS: biometrics is only an app-level lock, not bound to a hardware key. CI builds iOS unsigned.
- Folder sync works on desktop only.
- The slow-down after wrong passwords only protects the app itself (the counter survives a restart). Someone holding a copy of the vault file bypasses it; the real protection is Argon2id.
- The unlock history is not tamper-proof: anyone who can open the vault or modify a device can add false entries, the server can drop entries, and it cannot be cleared from the app. Cancelled or rejected biometric prompts are not recorded. With Google Drive or folder sync, each device has only its own history.
- Argon2id parameters are measured on the device when a vault is created; slower machines take longer to unlock.
- The server limits each account to 5,000 records and 10 MB.
- The app does not ask users to agree again when the terms version changes.
- The Windows installer is not code-signed, so SmartScreen warns.
