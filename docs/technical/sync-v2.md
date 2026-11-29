# Per-item sync (v2)

> Status: **implemented and deployed** (2026-11-28). Applies to sync through the **VanKey (Cloudflare) server** only.
> Google Drive and folder sync still exchange one `.vkv` file, and the vault file format ([vault-format.md](vault-format.md)) is unchanged.

## 1. Why

The first version stored the whole encrypted vault in one database row: every edit uploaded everything, and a D1 row capped the vault at 1.5 MB. Now each item is its own encrypted record, and only changed records travel. Merging is still the three-way merge of `merge.dart`.

There is **no data conversion** (at deployment the server held two old-style vaults, copied to `vaults_backup_0008`; drop that table once sync is confirmed, because account deletion does not reach it): migration `0008` drops the old `vaults` table, and every signed-in device uploads its local vault at its next sync.

## 2. Server data

`vault_meta` (one row per account): `vault_id`, `header` (JSON header of the `.vkv` file: wrapped key slots), `header_version`, `key_epoch`, `seq` (counter of writes).

`vault_records` (one row per record): `record_id`, `rev` (version of this row), `seq` (value of `vault_meta.seq` at the write), `blob`, `updated_at`.

Compared with Ente Auth, which also stores one row per entry:

| | Ente Auth | VanKey | Why |
|---|---|---|---|
| Sync cursor | `updated_at` time | counter `seq` | No clock problems; two rows never share a cursor value, so paging cannot skip one |
| Overwrites | last write wins | `rev` compare-and-swap per row | A device with an old copy cannot overwrite a newer one |
| Deletion | visible `is_deleted` flag | tombstone **inside the ciphertext** | Content does not tell a deletion from an edit (sizes can still hint) |

A record is `{"item": …}`, `{"tombstone": …}` (permanent deletion), or `{"meta": {schema, groups, …}}` (record ID `meta`). Items keep the format of `vault-format.md` section 6, including unknown fields.

## 3. Record encryption

- XChaCha20-Poly1305 with a new random 24-byte nonce on every write. Stored as `nonce || ciphertext || tag`.
- Key: `HKDF-SHA256(ikm = vault key, salt = empty, info = "vankey/record/v1")`.
- AAD: `vankey/record/v1|<vaultId>|<recordId>|<keyEpoch>`, so records cannot be swapped between rows or vaults.
- Plaintext: JSON padded with spaces to a multiple of 512 bytes.
- Dart (`record_codec.dart`) and TypeScript (`records.ts`) are cross-checked with `app/test/vectors/records-v2.json` (`app/tool/make_record_vectors.dart`).

## 4. API

All need an access token.

| Request | Does |
|---|---|
| `GET /v2/vault` | `{vaultId, header, headerVersion, keyEpoch, seq}`, or 404 `no_vault` |
| `POST /v2/vault` `{header}` | Creates an empty vault (409 if one exists) |
| `PUT /v2/vault/header` `{header}`, `If-Match: "h<n>"` | New key slots (password or recovery key change) |
| `GET /v2/changes?since=<seq>` | `{records: [{id, rev, seq, blob}], next, more, headerVersion, keyEpoch}`, ordered by `seq`; a page holds at most 100 records or about 2 MB |
| `POST /v2/records` `{keyEpoch, changes: [{id, expectedRev, blob}]}` | `expectedRev` 0 means create. Each change reports `{id, ok, rev}`. A wrong `keyEpoch` rejects the whole request (409 `key_epoch`) |

Writes take a new `seq` and store the row in one `D1.batch` transaction, so a reader that sees a `seq` also sees every lower one. Limits: 20 changes and 2 MB per request, 256 KB per record, 5,000 records and 10 MB per account. The old `/vault` path answers 426.

## 5. Client sync (`RecordSyncService`)

The saved sync state is a snapshot of **the server's data as last seen** (an encrypted `.vkv`), the `rev` of each record, and the cursor `since`.

1. Read the vault info. No vault yet → create it. A different `vaultId` → stop.
2. Download every page after `since`. A record that fails to decrypt **stops the whole sync**.
3. `remote` = snapshot with the changes applied. Run `mergeVaults(local, remote, base: snapshot)`.
4. Send only the records that differ from `remote`, with `expectedRev`.
5. A conflicting row → back to step 1 (at most 5 rounds).
6. The app saves the vault first and the sync state afterwards. If it stops halfway, the next sync downloads and merges again.

Rules found while building it:

- **Group order:** if this device did not change its group list, it adopts the server's order. Otherwise two devices with different orders would overwrite each other forever.
- **Server vault recreated** (`seq` lower than the cursor, or no vault): the device starts over and uploads what it has.
- **Snapshots** are encrypted without touching the open session's payload, so a save running at the same time cannot write the wrong data to the vault file.
- **Clock:** the app now feeds every loaded or downloaded version into `HlcClock.observe()`. Before this, a device with a slow clock could create an edit that looked older than the version it edited.

The web app is read-only: it keeps the records encrypted in IndexedDB, downloads only changes, and unlocks offline.

## 6. Security trade-offs

The server now sees the number of records, their padded sizes, and which record changes when.

A malicious or compromised server cannot read, alter or swap records, but it can **hide a change** or **replay an old record**. The client ignores a record whose `rev` is lower than one it has seen, and never treats a missing record as a deletion. A server that forges a higher `rev` on an old record is **not detected**, and a new device has nothing to compare with. The old method could not detect a replayed whole vault either; per-item sync additionally allows old and new records to be mixed. Full protection would need a signed manifest.

## 7. Not done

- **Rotating the vault key:** `rotateVaultKey` exists in the core but no screen uses it. `key_epoch` is reserved; rotation would need to replace the header and every record atomically.
- Checking D1's current per-request limits against the chosen 20 changes per request on the real service.
