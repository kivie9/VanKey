# Per-item sync

> Applies to sync through the **VanKey (Cloudflare) server**. Google Drive and folder sync exchange one `.vkv` file instead ([vault-format.md](vault-format.md)).

Each item is its own encrypted record, so only changed records travel. Merging is the three-way merge described in [vault-format.md](vault-format.md) section 7.

## 1. Server data

`vault_meta` (one row per account): `vault_id`, `header` (JSON header of the `.vkv` format: wrapped key slots), `header_version`, `key_epoch`, `seq` (counter of writes).

`vault_records` (one row per record): `record_id`, `rev` (version of this row), `seq` (value of `vault_meta.seq` at the write), `blob`, `updated_at`.

| Design point | Choice | Why |
|---|---|---|
| Sync cursor | counter `seq` | No clock problems; two rows never share a cursor value, so paging cannot skip one |
| Overwrites | `rev` compare-and-swap per row | A device with an old copy cannot overwrite a newer one |
| Deletion | tombstone **inside the ciphertext** | Content does not tell a deletion from an edit (sizes can still hint) |

A record is `{"item": …}`, `{"tombstone": …}` (permanent deletion), or `{"meta": {schema, groups, …}}` (record ID `meta`). Items keep the format of [vault-format.md](vault-format.md) section 6, including unknown fields.

## 2. Record encryption

- XChaCha20-Poly1305 with a new random 24-byte nonce on every write. Stored as `nonce || ciphertext || tag`.
- Key: `HKDF-SHA256(ikm = vault key, salt = empty, info = "vankey/record/v1")`.
- AAD: `vankey/record/v1|<vaultId>|<recordId>|<keyEpoch>`, so records cannot be swapped between rows or vaults.
- Plaintext: JSON padded with spaces to a multiple of 512 bytes.
- Dart (`record_codec.dart`) and TypeScript (`records.ts`) are cross-checked with `app/test/vectors/records-v2.json` (`app/tool/make_record_vectors.dart`).

## 3. API

All need an access token.

| Request | Does |
|---|---|
| `GET /v2/vault` | `{vaultId, header, headerVersion, keyEpoch, seq}`, or 404 `no_vault` |
| `POST /v2/vault` `{header}` | Creates an empty vault (409 if one exists) |
| `PUT /v2/vault/header` `{header}`, `If-Match: "h<n>"` | New key slots (password or recovery key change). If the recovery slot changes, account recovery by recovery key is turned off (section 6) |
| `GET /v2/changes?since=<seq>` | `{records: [{id, rev, seq, blob}], next, more, headerVersion, keyEpoch}`, ordered by `seq`; a page holds at most 100 records or about 2 MB. Also `resetPending` (section 6) |
| `POST /v2/records` `{keyEpoch, changes: [{id, expectedRev, blob}]}` | `expectedRev` 0 means create. Each change reports `{id, ok, rev}`. A wrong `keyEpoch` rejects the whole request (409 `key_epoch`) |

Writes take a new `seq` and store the row in one `D1.batch` transaction, so a reader that sees a `seq` also sees every lower one. Limits: 20 changes and 2 MB per request, 256 KB per record, 5,000 records and 10 MB per account. The path `/vault` is not used and answers 426.

## 4. Client sync (`RecordSyncService`)

The saved sync state is a snapshot of **the server's data as last seen** (an encrypted `.vkv`), the `rev` of each record, and the cursor `since`.

1. Read the vault info. No vault yet → create it. A different `vaultId` → stop.
2. Download every page after `since`. A record that fails to decrypt **stops the whole sync**.
3. `remote` = snapshot with the changes applied. Run `mergeVaults(local, remote, base: snapshot)`.
4. Send only the records that differ from `remote`, with `expectedRev`.
5. A conflicting row → back to step 1 (at most 5 rounds).
6. The app saves the vault first and the sync state afterwards. If it stops halfway, the next sync downloads and merges again.

Rules:

- **Group order:** if this device did not change its group list, it adopts the server's order. Otherwise two devices with different orders would overwrite each other forever.
- **Server vault recreated** (`seq` lower than the cursor, or no vault): the device starts over and uploads what it has.
- **Snapshots** are encrypted without touching the open session's payload, so a save running at the same time cannot write the wrong data to the vault file.
- **Clock:** the app feeds every loaded or downloaded version into `HlcClock.observe()`, so a device with a slow clock cannot create an edit that looks older than the version it edited.

**Reconnecting a vault that is already on the device** (`VaultController.connectServer`, used by sign-in again, create the account again, and turning server sync on). When a sync is rejected (401/403 after a token refresh) the app only records it and asks the user: sign in again, create the account again, export a backup, use only this device, or later. It never deletes the vault, creates an account, or uploads on its own. Before anything changes:

- An account that holds a different `vaultId` is refused.
- An account with no vault gets the upload only after the user confirms the server and username.
- The account password must open the key slots that will be in effect after the sync: the server's, unless this device has a higher `slotsRev`. Otherwise the app asks for that vault password and changes the account password to it, which signs out other devices. When the server's slots are in effect they must wrap the same vault key, and the device adopts them (also at equal `slotsRev`); the app says so if the recovery key changed.
- The sync state is kept when the account is the same one as before, so the merge stays three-way. Otherwise the merge starts without a base: a permanently deleted item can reappear until the device holding its tombstone connects.
- All unlock history held on the device is marked unsent. The server ignores IDs it already has. With more than 500 rows across devices, re-sent old rows can push newer ones out.

The web app is read-only: it keeps the records encrypted in IndexedDB, downloads only changes, and unlocks offline.

## 5. Unlock history

Stored apart from the vault, so unlocking never rewrites a vault record.

- **Server:** table `unlock_events` (`seq`, `user_id`, `event_id`, `created_at`, `blob`), one row per event, append only. The newest 500 rows per account are kept. It is deleted with the account and is **not** in the R2 backup.
- **Encryption:** the record format of section 2 with its own key, `HKDF-SHA256(ikm = vault key, salt = empty, info = "vankey/unlock/v1")`, and AAD `vankey/unlock/v1|<vaultId>|<eventId>|0`. Plaintext: `{at, device, name, method, ok}`. `method` is `password`, `recovery`, `recoveryReset`, `biometric`, `remembered`, `signIn` or `reauth`; `ok: false` is a wrong entry.
- **API** (access token required): `POST /v2/unlock-events` `{events: [{id, blob}]}` takes 1 to 20 events of at most 1 KB each and answers 204; an ID that already exists is ignored. `GET /v2/unlock-events` returns `{events: [{id, createdAt, blob}]}`, newest first.
- **App:** events and the IDs not yet sent are kept in `unlock_history.bin`, encrypted with the same key. Unsent events go out after a successful vault sync. The history is downloaded only when its screen is opened; a row that does not decrypt is skipped. Wrong entries made while the vault is locked wait in the OS secure storage (time and method only) until the next unlock.
- **Without the VanKey server** (Google Drive or folder sync), each device has only its own history.

## 6. Security trade-offs

The server sees the number of records, their padded sizes, and which record changes when.

A malicious or compromised server cannot read, alter or swap records, but it can **hide a change** or **replay an old record**. The client ignores a record whose `rev` is lower than one it has seen, and never treats a missing record as a deletion. A server that forges a higher `rev` on an old record is **not detected**, and a new device has nothing to compare with. Full protection would need a signed manifest.

The server cannot read or alter unlock events or invent new ones, but it can delete or hide unlock events, and it sees how many arrive and when: **it can infer roughly when the vault is unlocked**, and roughly how many entries (right or wrong) there were.

## 7. Not done

- **Rotating the vault key:** `rotateVaultKey` exists in the core but no screen uses it. `key_epoch` is reserved; rotation would need to replace the header and every record atomically.
- Checking D1's current per-request limits against the chosen 20 changes per request on the real service.

## 6. Forgotten password

Key slots from the server are only adopted when authenticated: see [vault-format.md](vault-format.md) section 5.4. The server never receives a password, recovery key or vault key; it stores PBKDF2 hashes of two values derived on the device.

```
salt            = SHA-256("<label>|<username>")[0..16]
recoveryAuthKey = HKDF-SHA256(ikm = 15 recovery key bytes, salt (label "vankey-recovery-auth-v1"), info = "vankey/recovery-auth/v1")
resetAuthKey    = HKDF-SHA256(ikm = vault key,            salt (label "vankey-vault-reset-auth-v1"), info = "vankey/vault-reset/v1")
```

### Recovery by recovery key (the sign-up form has it ticked; the user can untick it)

| Request | Auth | Does |
|---|---|---|
| `GET /auth/recovery` | token | `{enabled}` |
| `PUT /auth/recovery` `{authKey, recoveryAuthKey, header?, headerVersion?}` | token + password | Turn on or replace. With a header, header and verifier change together or not at all |
| `DELETE /auth/recovery` `{authKey}` | token + password | Turn off |
| `POST /auth/recover/begin` `{username, recoveryAuthKey}` | verifier | `{vaultId, header, headerVersion}` |
| `POST /auth/recover/complete` `{username, recoveryAuthKey, newAuthKey, newRecoveryAuthKey, header, headerVersion, deviceName}` | verifier | In one transaction: new password, verifier and header; every device removed; returns a new session |

Unknown user, feature off and wrong key all answer 401 `invalid_recovery`. `/auth/register` also accepts an optional `recoveryAuthKey`.

### Reset from a device that can still open the vault (on by default)

The app registers `resetAuthKey` whenever it has the password (it needs `authKey`, so a stolen token cannot register its own), unless the user turned the feature off.

| Request | Auth | Does |
|---|---|---|
| `GET /auth/vault-reset` | token | `{registered, off, now, pending}` |
| `PUT` / `DELETE /auth/vault-reset` | token + password | Turn on (register) / turn off |
| `POST /auth/vault-reset/request` `{resetAuthKey}` | token + vault proof | `{readyAt, expiresAt, now}`: 48 hours to wait, then 7 days to finish |
| `POST /auth/vault-reset/cancel` `{authKey}` or `{resetAuthKey}` | token | The password cancels any request; the vault proof only the caller's own |
| `POST /auth/vault-reset/complete` `{resetAuthKey, newAuthKey, header, headerVersion}` | token + vault proof | Only from the requesting device, after `readyAt`: new password and header, other devices removed |

One pending request per account. It is dropped by any successful password check (sign-in included), and is void once the requesting device is removed, signed out or expired. `pending` and `resetPending` are `null` or `{own, deviceName, requestedAt, readyAt, expiresAt}`, so every syncing device can warn the owner. There is no notification outside the app.

Failed verifiers are counted separately from sign-in (`recover:*`, `reset:*`), with the same limits.

