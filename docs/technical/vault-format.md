# Vault File Format Specification (`.vkv`), format version 1

> Matches the Dart code in `app/lib/core/`. **Not independently reviewed.**
> Every implementation must read and write **byte for byte identically** according to this document.

---

## 1. Goals

1. Storage locations (Google Drive, Cloudflare server, disk) **cannot read the content** and cannot modify it without detection.
2. Can be opened in **several ways** (passphrase, recovery key) without re-encrypting the whole vault.
3. **Cheap passphrase change** (only re-wraps the key, does not re-encrypt the data).
4. Has a **version** so it can be upgraded later without breaking old vaults.
5. Can be **merged** between several devices.

Out of scope: hiding the fact that this is a VanKey file (the magic number makes it obvious), hiding the exact number of entries (size padding, see 6.3).

---

## 2. Algorithms

| Purpose | Algorithm | Notes |
|---|---|---|
| Deriving a key from the passphrase | **Argon2id** (libsodium `crypto_pwhash`, `ALG_ARGON2ID13`) | Parameters stored in each key slot |
| Authenticated encryption | **XChaCha20-Poly1305-IETF** (libsodium `crypto_aead_xchacha20poly1305_ietf`) | Random 24-byte nonce, 16-byte tag |
| Deriving a key from the recovery key | **HKDF-SHA256** (RFC 5869) | The recovery key has enough entropy, so Argon2 is not needed |
| Random generation | OS CSPRNG / libsodium (`randombytes_buf`) | Not the language's `Random()` |
| Comparing secrets | Constant-time comparison | |

The app uses the pure Dart `cryptography` package. Any library may be used as long as these algorithms stay the same.

---

## 3. Key hierarchy

```
vault key (32 random bytes, created once)
   │  encrypts all data (XChaCha20-Poly1305)
   │
   └── "wrapped" separately in each key slot:
         ├─ passphrase : KEK = Argon2id(NFKC(passphrase), salt, parameters)
         ├─ recovery   : KEK = HKDF-SHA256(recovery_bytes, salt, "vankey/recovery/v1")
```

- `wrap = AEAD(KEK, nonce, vault_key, aad = vaultId || slotId)`. `vaultId` and `slotId` are bound in the AAD so that a key slot cannot be copied into another vault.
- **Changing the passphrase:** open the vault, compute a new KEK, re-wrap the vault key into the passphrase slot. The data does not change.
- **Rotating the vault key** (when exposure is suspected): generate a new vault key, re-encrypt all data, wrap it into every key slot again. The core has `rotateVaultKey`, but the app has no screen for it yet.

### 3.1 Passphrase normalisation
Before feeding the passphrase to Argon2id: **apply Unicode NFKC normalisation**, then UTF-8. This is required, because Vietnamese has combining characters (for example `ệ` can be one character or `e` plus diacritics), and keyboards and operating systems produce different forms. Without normalisation, the same passphrase could open the vault on one machine but not another.
> The Dart code uses `unorm_dart`, tested with Vietnamese strings.

### 3.2 Biometric unlock is not a key slot
The vault file holds only the `passphrase` and `recovery` slots. Biometric unlock is local to one device: on Android and Windows the vault key is encrypted with a hardware-bound key (Android Keystore, Windows Hello) and kept in the OS secure storage, never in the vault file.

---

## 4. File layout

Multi-byte integers use **big-endian**.

```
offset      size         field
0           4            magic = 0x56 0x4B 0x56 0x31  ("VKV1")
4           2            format_version (u16) = 1
6           2            flags (u16) = 0, reserved
8           4            header_len H (u32)
12          H            header: UTF-8 JSON (see 5)
12+H        24           nonce (XChaCha20-Poly1305)
36+H        C            ciphertext || tag(16)
```

- **AAD of the data encryption step** = all bytes from offset 0 up to the end of the header (`0 .. 12+H`). Changing the magic, version or header makes decryption fail.
- Limits: `H ≤ 64 KiB`, whole file `≤ 16 MiB` (reject if exceeded; protects against malicious files that exhaust memory).
- Readers **reject** a `format_version` higher than they support (the message says the app must be updated), and **never overwrite** a vault with a higher version.

---

## 5. Header (JSON)

```json
{
  "vaultId": "7f3c...-uuid",
  "revision": 42,
  "updatedAt": "2026-11-19T10:15:30Z",
  "cipher": "xchacha20poly1305-ietf",
  "keyslots": [
    {
      "id": "slot-uuid",
      "type": "passphrase",
      "kdf": { "alg": "argon2id13", "opslimit": 3, "memlimit": 67108864, "salt": "<b64 16B>" },
      "wrap": { "nonce": "<b64 24B>", "ct": "<b64 48B>" }
    },
    {
      "id": "slot-uuid",
      "type": "recovery",
      "kdf": { "alg": "hkdf-sha256", "salt": "<b64 16B>", "info": "vankey/recovery/v1" },
      "wrap": { "nonce": "<b64 24B>", "ct": "<b64 48B>" }
    }
  ]
}
```

- Binary values inside the JSON use **standard base64 with padding**.
- `revision` increases by 1 on each write (for diagnostics; **not** used as the sync mechanism, the sync version is managed by the storage location).
- `opslimit`/`memlimit`: the standard is `opslimit=3`, `memlimit=64 MiB`. When creating a vault, the app measures the device and picks the strongest of its presets that opens in about 1.5 seconds. They are stored in each slot, so they can be raised later.
- **Mandatory lower bounds when reading:** reject `memlimit < 32 MiB` or `opslimit < 2` (protects against parameter downgrade). The parameters are part of the AAD of `wrap`, so changing them makes unlocking fail.
- The header contains **no** item names, item counts, or any other information about the data.

### 5.1 Recovery key
- 24 characters from the alphabet `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (32 symbols; `0 O 1 I` are excluded to avoid confusion) → **120 bits of entropy**.
- Displayed in groups: `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`. When entered: spaces and hyphens are removed, and case is ignored.
- `recovery_bytes` = the 24 symbols decoded into 15 bytes. KEK = `HKDF-SHA256(ikm = recovery_bytes, salt, info)`.

### 5.2 AAD of the key wrap
`wrap.ct = XChaCha20-Poly1305(KEK, wrap.nonce, vault_key, aad)` where `aad` is the UTF-8 string:

```
passphrase : vankey/wrap/v1|<vaultId>|<slotId>|passphrase|argon2id13|<opslimit>|<memlimit>|<salt base64>
recovery   : vankey/wrap/v1|<vaultId>|<slotId>|recovery|hkdf-sha256|<salt base64>|<info>
```

This means a slot **cannot be copied into another vault** (different `vaultId`), and **editing the KDF parameters in the header makes unlocking fail**.

### 5.3 Unknown slots
A slot with an unknown `type` (added by a newer app version) is **ignored when opening and preserved when writing back**; it does not need valid `kdf`/`wrap`. Unknown fields at the top level of the header are also preserved.

### 5.4 `slotsMac` (authenticating the key slots)

The server copy of the header is not covered by any encryption, so anyone with an access token can replace it. A device must not take key slots from the server unless whoever wrote them had the vault key; otherwise one bad header could leave the local vault unopenable with the right password.

```
macKey   = HKDF-SHA256(ikm = vault_key, salt = empty, info = "vankey/slots-mac/v1")
message  = UTF-8("vankey/slots/v1|<vaultId>|<slotsRev>|") || canonical(keyslots)
slotsMac = base64(HMAC-SHA256(macKey, message))
```

`canonical` is JSON without whitespace, object keys sorted by code unit, slots (including unknown types) sorted by `type`, then `id`. Test vector: `app/test/core/vault/slots_mac_test.dart`.

The MAC is rewritten on every slot change. Rules for a header taken from the VanKey server (a `.vkv` file from Drive or folder sync is already authenticated by its AAD):

| Server slots | `slotsMac` | Server `slotsRev` | Action |
|---|---|---|---|
| Same as local | Missing or different | Not higher | Push the signed local header |
| Same as local | Valid | Higher | Take the revision and MAC |
| Different | Any | Lower | Keep local slots and push them |
| Different | Valid | Higher | Adopt |
| Different | Valid | Equal | Keep local (two devices changed slots separately) |
| Different | Missing or invalid | Equal or higher | Neither adopt nor overwrite; keep syncing items and warn. The user can repair from a device: it signs its own slots with a higher `slotsRev` |

- A vault read from a local file gets a missing or stale `slotsMac` added when it is opened.
- Opening from a **server** header (new device): an invalid MAC is refused. A missing MAC is accepted, but the device marks the header `slotsUnverified` (local only) and does not sign those slots until it receives a valid MAC or changes the slots itself. Otherwise someone could strip the MAC, damage the recovery slot and have a new device sign it.
- Reconnecting a local vault: an invalid MAC is refused; a missing MAC is accepted only if the recovery slot equals the local one.
- Older apps keep unknown header fields, so after they change a slot the old MAC no longer matches. **All devices must be updated.**

---

## 6. Data inside (after decryption)

### 6.1 Format
UTF-8 JSON:

```json
{
  "schema": 1,
  "groups": ["Personal", "Work"],
  "items": [ /* Item, see 6.2 */ ],
  "tombstones": [ { "id": "item-uuid", "deletedAt": "...", "hlc": "..." } ]
}
```

The unlock history is not part of the vault data ([sync.md](sync.md) section 5). The key `unlockLog` is retired: readers drop it instead of keeping it like other unknown fields.

### 6.2 `Item`
```json
{
  "id": "uuid",
  "type": "login|totp|key|crypto|card|wifi|note",
  "title": "GitHub",
  "fields": [
    { "key": "username", "value": "...", "secret": false, "kind": "text" },
    { "label": "Security question", "value": "...", "secret": true, "kind": "text" }
  ],
  "totp": { "secret": "<base32>", "algo": "SHA1", "digits": 6, "period": 30, "kind": "hotp", "counter": 7 },
  "group": "Dev",
  "favorite": true,
  "pwHistory": [ { "value": "...", "changedAt": "..." } ],
  "reminder": { "months": 3, "noticeDays": 7, "lastChangedAt": "..." },
  "createdAt": "...",
  "updatedAt": "...",
  "deletedAt": null,
  "hlc": "<wallclockMs>:<counter>:<deviceId>"
}
```
- `totp.kind` is `hotp` or `steam`; when absent the code is time based (TOTP). `counter` is only written for `hotp`.
- **Template fields have a stable `key`** (`username`, `password`, `url`, `backupCodes`, `account`, `service`, `key`, `expiry`, `wallet`, `address`, `seedPhrase`, `holder`, `number`, `cvv`, `pin`, `ssid`, `security`, `content`, `notes`), so the UI can translate labels per language; **user-added fields** use `label` instead of `key`. Templates are defined in `ItemTemplates` (`app/lib/core/vault/models.dart`).
- `deletedAt != null` means **in the trash** (restorable for 30 days; after that it is deleted permanently). Permanent deletion → removed from `items` and added to `tombstones` so the deletion spreads to other devices.
- Notes (`content` of a `note` item and the `notes` field of other types) are ordinary text unless the user turns on **Secure note**, which sets `secret: true` on that field. New notes start as ordinary; notes imported from another password manager start as secure. Either way the whole vault, and every synced record, is encrypted: the flag only changes what the interface shows and searches.
- A field with `secret: true` must not be used as a secondary line in a list, must not be included in search, and must not be shown until the user taps.
- Unknown fields in the JSON must be **preserved when writing back** (both at item level and vault level). An unknown `type` is temporarily shown as `note` but is **written back with its original value**.
- A `schema` higher than the app understands → refuse to open (the app must be updated).

### 6.3 Size padding
Before encryption, **pad the JSON with spaces (0x20) up to a multiple of 4096 bytes**. Trailing spaces are valid JSON, so no unpadding mechanism is needed. This reduces exposure of the exact number of items through file size.

### 6.4 Compression
No compression (simpler, avoids compression attacks). The header has room to add `compression` in a later version.

---

## 7. Merge

**Hybrid logical clock (HLC):** `hlc = <wallclockMs>:<counter>:<deviceId>`; `deviceId` contains only letters, digits, `-`, `_`. Comparison is by `(wallclockMs, counter, deviceId)`: a **total order**, so every device picks the same winner regardless of clock skew. Every time an item is edited (including moving to the trash or restoring), the device generates an HLC **greater than** every HLC it has generated or seen. A malformed HLC string is treated as the oldest.

**Three-way merge** `merge(local, remote, base)`: `base` is the latest common version that was successfully synced (saved by the device after each sync; `null` if it has never synced). For each `id` (state: item present / permanently deleted / absent):

| Situation | Result |
|---|---|
| `local` and `remote` are the same version (same `hlc`, or both tombstones) | keep it (two tombstones with different `hlc` → take the larger `hlc`, so the result does not depend on order) |
| `base` exists, only one side changed compared with `base` | take the side that changed, **no conflict** (even if that side changed several times) |
| `base` exists, both sides changed | the version with the larger `hlc` wins; if both are existing items, **record a conflict** so the UI can ask the user |
| No `base`, one side is missing | take the side that has it |
| No `base`, both exist and differ | larger `hlc` wins, record a conflict |
| Tombstone against an edit | larger `hlc` wins (an edit after a deletion keeps the edit), **no** conflict recorded |

- **Resolving a conflict:** the user chooses to keep their own version or the server's. Choosing the version that lost creates a **new version** (HLC greater than both) so that on the next sync every device receives it. Choosing the version that already won only dismisses the conflict, so later edits are not overwritten.
- **Unresolved conflicts are kept** (`pendingConflicts`): later syncs add to the list and never replace it. An entry is dropped only when the item is permanently deleted or its current content equals the losing version. The device that merged stores the list in `conflicts.bin`, encrypted like a vault file with the vault key and without a `.bak` copy. It is not synced; it survives locking and restarts and is deleted with the vault.
- `groups`: union of both sides (deleting groups is not tracked yet).
- **Properties verified by random testing** (500 scenarios, `test/core/vault/merge_test.dart`): commutativity (swapping local/remote gives the same result and the same conflict set), convergence (merging the result again with either side changes nothing), and no item loss when there is no newer tombstone.

---

## 8. Write and read procedures

**Write:**
1. Increase `revision`, set `updatedAt`.
2. Pad the JSON (6.3), generate a **new** random 24-byte nonce.
3. Build the bytes from the magic up to the end of the header, use them as the AAD.
4. Encrypt with the vault key.
5. Write to a **temporary file in the same folder** (`<name>.tmp`), `flush`, keep the previous version as `<name>.bak`, then **rename** over the old file (atomic write; a half-written vault is never left behind). Implementation: `VaultStorage.writeAtomic`.

**Read:**
1. Check magic, version, length (limits in section 4).
2. Parse the header, check the lower bounds of the KDF parameters.
3. Try the key slots in order; opening one slot gives the vault key.
4. Decrypt the data with the AAD; **failure = treat the file as corrupt or tampered**, never return partial data.
5. Erase the intermediate key (KEK) and plaintext from memory as soon as finished (best effort).

---

## 9. Test vectors and testing

Test vectors shared with TypeScript are in `app/test/vectors/`. The Dart tests cover:

- Argon2id: Vietnamese passphrase + salt + parameters → 32-byte key, **checked against libsodium** (`primitives-v0.json`, `test/core/crypto/primitives_test.dart`)
- XChaCha20-Poly1305: official vectors from draft-irtf-cfrg-xchacha A.3.1, and a vector with Vietnamese text checked against libsodium
- HKDF-SHA256: RFC 5869 vectors (test cases 1 and 3)
- NFKC: a Vietnamese passphrase in composed and precomposed form opens the same vault
- Corrupt file: wrong magic, truncated, garbage header JSON → `CorruptVaultException`; flipping individual bytes throughout the file → never opens
- `format_version` higher, or unknown flags → `UnsupportedVersionException`
- KDF parameters too weak or too heavy in the header → `WeakKdfParametersException`
- Copying a slot into another vault (different `vaultId`) → cannot open
- Unknown slot and unknown header fields are preserved when opened and written back
- Size padding: the encrypted part is always a multiple of 4096 (+ 16-byte tag)
- **A fixed complete `.vkv` file** (with passphrase and recovery key) for **cross-reading by TypeScript**: `app/test/vectors/web-v1.json`, created by `app/tool/make_web_vectors.dart`. It also holds the Cloudflare sign-in key and TOTP/HOTP/Steam codes. The web app (`server/web`) reads it in `server/web/test/core.test.ts`. Only reading is cross-checked; the web app does not write vaults yet.

---

## 10. Reference implementation

| Part | File |
|---|---|
| Cryptographic primitives | `lib/core/crypto/{aead,kdf,csprng,passphrase,recovery_key}.dart` |
| Key slots | `lib/core/crypto/keyslot.dart` |
| Vault file, header | `lib/core/vault/vault_file.dart` |
| Session (create, open, change passphrase, rotate key) | `lib/core/vault/vault_session.dart` |
| Data model | `lib/core/vault/models.dart` |
| HLC and merge | `lib/core/vault/{hlc,merge}.dart` |
| Atomic write | `lib/core/vault/vault_storage.dart` |
