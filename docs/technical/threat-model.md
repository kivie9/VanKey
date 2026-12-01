# Threat Model

> What VanKey protects against and what it does not. **Not independently reviewed.**

---

## 1. Assets to protect

| Asset | Sensitivity |
|---|---|
| Passwords, API keys, crypto wallet recovery phrases, card numbers | Very high |
| **2FA keys (TOTP secrets)** | Very high (anyone who has them can generate your 2FA codes) |
| Vault passphrase, recovery key | Very high (opens the whole vault) |
| Recovery codes / backup codes for other services | Very high |
| Service names, number of entries, edit times (metadata) | Low to medium |

---

## 2. Attackers and protection level

| # | Attacker / situation | Protected? | How |
|---|---|---|---|
| A1 | **Network eavesdropping** (public Wi-Fi, MITM) | Yes | HTTPS; data is encrypted before it leaves the device |
| A2 | **Storage compromised** (Google Drive, Cloudflare D1, database leak) | Yes | Only encrypted blobs are stored; no keys on the server |
| A3 | **Server or Google administrators read the data** | Yes | As A2 (zero-knowledge) |
| A4 | **Your Google account or login is taken over** | Partly | The attacker gets the encrypted blob but cannot decrypt it. They can **delete or corrupt** the blob; each device keeps a full copy, which reduces the loss |
| A5 | **Offline guessing of the passphrase** (with the vault file) | Depends on the passphrase | Argon2id makes mass guessing hard. **A weak passphrase can still be guessed.** The app rejects new passwords that are too short or too easy to guess |
| A6 | **Phone or laptop lost (locked)** | Yes | Screen lock + app lock; with biometric unlock, the vault key is protected by a hardware-bound key |
| A7 | **Device taken while unlocked** | Limited | Auto-lock after N minutes; keys removed from RAM on lock. Cannot stop someone holding an unlocked device |
| A8 | **Shoulder surfing, screenshots, screen recording** | Partly | `FLAG_SECURE` (Android), hide when switching apps, passwords hidden by default |
| A9 | **Clipboard read by another app** | Reduced | Cleared automatically after 30 seconds; marked sensitive (Android) |
| A10 | **Notifications or logs leak secrets** | Yes | Notifications only show service name and due date; no sensitive data logged |
| A11 | **Malware in a third-party library** (supply chain) | Reduced | Pinned versions, few dependencies, review on update, prefer widely used libraries |
| A12 | **Phishing / social engineering** (fake page asking for the passphrase) | Partly | The passphrase is only entered in the app and in the read-only web app served by your own server at `/app/`. Check the address before typing it |
| A14 | **Server or deploy pipeline (Cloudflare, GitHub) compromised and serves malicious web code** | Installed apps: not affected. Web app: **No** | The web app runs whatever the server sends. The **Update** button does not stop this: a malicious `sw.js` can call `skipWaiting()` by itself, and a browser with no service worker yet has no earlier version. Subresource Integrity and the strict CSP (`connect-src 'self'`, no third-party code) are also set by the same server, so whoever controls it can change them. Protect the Cloudflare and GitHub accounts with strong 2FA |
| A13 | **User loses both the passphrase and the recovery key** | **No**, unless a signed-in device can still open the vault (A17) or an old backup can be opened | Must be stated clearly; the recovery key must be saved when created |
| A15 | **Someone with only an access or refresh token** rewrites the key slots on the server | Devices that have the vault: yes. Server copy: no | `slotsMac` (vault-format.md 5.4): other devices do not adopt the slots and warn. A new device cannot open the damaged header until a device repairs it |
| A16 | **Someone who has both the username and the recovery key** | **No** when account recovery is on (ticked by default on the sign-up form; off for older accounts) | They can take over the account and read the vault. The choice is explained when it is turned on |
| A17 | **Someone holding a signed-in device who can open the vault** (for example knows the PIN) uses "reset from a device" | Partly | They can already read the vault. Taking over the account takes 48 hours, every syncing device warns, and the owner can cancel with the password or remove the device. The feature can be turned off. No notification reaches an owner who does not open another device in time |

---

## 3. Out of scope (cannot be protected)

- **Devices already infected with malware, keyloggers, screen recorders, or deliberately rooted/jailbroken devices.** High-privilege malware can read memory while the vault is open.
- **An attacker holding an unlocked device who understands the app.**
- **Legal compulsion or coercion of the user.**
- **Hardware side-channel attacks** (power, heat measurements, etc.).
- **Weak passphrases or passphrases reused elsewhere.**

---

## 4. Required security properties

1. **Zero-knowledge:** the passphrase, recovery key, vault key or plaintext never leave the device.
2. **Integrity:** changing any byte of the vault file makes decryption fail; wrong data is never returned.
3. **No downgrade:** weaker KDF parameters than the minimum are rejected; an older file version cannot overwrite a newer vault.
4. **Separate login from keys:** what the server uses to sign you in, or a Google sign-in for Drive, is not enough to decrypt.
5. **Device revocation:** removing a device from the account stops it from downloading or uploading on the server. (It cannot delete data already downloaded to that device; see section 5.)

---

## 5. Assumptions and limitations to state plainly to users

- Forgetting both the passphrase and the recovery key = **permanent data loss**, once no device can open the vault any more.
- Removing a device does **not** revoke copies of data already on that device. If you suspect a device was exposed, change the vault password, then change the passwords and 2FA keys of important services. Changing the password does not change the vault key, and the app cannot rotate it yet.
- Metadata that is visible: size (a `.vkv` file is padded to multiples of 4 KiB; server records to 512 bytes), number of server records and when each changes, number of unlock events and when they arrive (which reveals roughly when the vault is unlocked), number of devices, IP addresses used to connect to the server.
- Google Drive or Cloudflare may **delete or fail to return** your files. Each device keeps a full copy, and encrypted export is available to reduce the risk.

---

## 6. Attack surface by component

| Component | Main risk | Mitigation |
|---|---|---|
| App (Dart) | Data still in RAM after locking; the GC cannot erase it immediately | Erase/overwrite key buffers on lock; keep plaintext lifetime as short as possible (**known limit**: Dart does not guarantee complete erasure) |
| Web app (`server/web`, read-only) | Malicious code served by a compromised server; browser extensions read the page; keys left in browser memory; the browser deletes stored data | Read-only (never uploads a vault); Argon2id in a Web Worker; vault key in memory while open; reloading keeps it for that tab only (encrypted in sessionStorage with a non-extractable AES key in IndexedDB, which a copy of the whole browser profile could still use while the session lasts); locks on tab close, after 15 minutes idle or with the Lock button; showing or copying a secret field asks for the password again after 2 minutes (protects an unattended open screen, not against malware); IndexedDB holds only the encrypted vault and a refresh token sealed with a key derived from the vault key; clipboard cleared after 30 seconds when the page has focus; only http(s) links are opened. Extensions with page access are out of scope (like malware) |
| Local storage | Files read directly | Vault and history files are always encrypted. Wrong entries made while locked wait in the OS secure storage (time and method only) until the next unlock |
| Unlock history | Someone else unlocks or guesses on a device | Shown in Settings with a notice after unlocking, and in the web app. Encrypted on the device, stored apart from the vault, append only on the server. It is a hint, not evidence: anyone who can open the vault or modify a device can add false events, and the server can drop them |
| Drive sync | OAuth token stolen | Token stored in the OS secure store; minimum scope `drive.appdata` |
| Cloudflare server | Sign-in attacks, spam, filling storage slots; per-item sync reveals the number of records, their padded sizes and which one changes when; a malicious server can hide a change or replay an old copy of a record (it still cannot read, alter or swap records) | Records padded to 512 bytes; AAD binds each record to its vault, ID and key epoch; deletions are encrypted like any other record; a lower revision than already seen is ignored; a missing record is never treated as a deletion; per-account storage quota; rate limits per IP and per account, limits on number of accounts, registrations per IP and devices, optional invite code, two-layer password hashing, refresh tokens stored hashed and revocable |
| Import/export | Unencrypted CSV/JSON files left on disk | Clear warnings, passphrase required, reminder to delete the file after use |
| Breach check (HIBP) | Sending passwords out | Only the **first 5 characters of the SHA-1 hash** are sent (k-anonymity); the password is never sent |
| Notifications | Secrets shown on the lock screen | Only service name and due date are shown |
| App updates | Replaced installer | Official downloads only from the VanKey website and GitHub repository. The Windows installer is not code-signed yet |

---

## 7. Review again when

- A browser extension or Autofill is added (new surface: malicious websites, fake apps).
- Sharing between users or emergency access is added (the key model changes significantly).
- Server push is added (more metadata disclosed through Google FCM / Microsoft WNS).
- The server gets many more users (more abuse, more storage responsibility).
