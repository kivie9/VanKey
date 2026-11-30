# Design Decisions

The decisions VanKey is built on, and why.

| Topic | Decision | Reason |
|---|---|---|
| App | **Flutter** (Dart), one codebase for Android and Windows | Less work, identical UI, small platform-specific parts |
| Zero-knowledge | End-to-end encryption; storage cannot read the data | Core requirement of a password manager |
| Key slots | A random vault key, wrapped separately by the password and the recovery key | Changing the password does not re-encrypt the data; several ways to open |
| Cryptography | **Argon2id + XChaCha20-Poly1305**, using the pure Dart `cryptography` package behind the project's `Kdf`/`Aead` interfaces | Results match an independent libsodium byte for byte (`app/tool/interop/`). Native libsodium can replace it later without changing the format |
| Password normalisation | **NFKC** before hashing | Vietnamese has combining characters; the same password must open the vault on every machine |
| One password | The same password signs in to the server and opens the vault; the two keys are derived separately | One thing to remember; the sign-in key held by the server cannot open the vault |
| Server accounts | Username, no email; open registration with limits and an optional invite code | No email handling; limits protect the free quota |
| Merge | **Three-way merge** (local, remote, last synced version) with a hybrid logical clock | Comparing only parent versions reports false conflicts after several edits |
| Server sync | One encrypted record per item ([sync.md](sync.md)) | Only changes travel; one database row cannot hold a large vault |
| Item fields | Template fields have a stable `key`; `label` only for user-added fields | Labels can be translated |
| Deleting | 30-day trash; permanent deletion leaves a tombstone | Deleting a 2FA item by mistake can lock the user out of an account |
| Reminders | Local notifications only | The server cannot know expiry dates because the data is encrypted |
| Languages | Vietnamese strings in the code are the keys; English in `i18n_en.dart` | The first users are Vietnamese |
| Settings | Theme, language and similar settings stay on the device | Each device has different needs |
| Search | Never searches secret fields; ignores Vietnamese diacritics | Matches must not reveal secrets |
| Google Authenticator | The two small protobuf messages are parsed by hand | Fewer dependencies, bounds checked |
| CSV export | Data is written unchanged, with a warning that the file is not encrypted | Guarding against spreadsheet formulas would change passwords |
| Names | App **VanKey**, package `com.vankey.vankey`, extension `.vkv`, magic `VKV1` | The package id cannot change after a store release |
| Website | Static Astro site, deployed separately from the server | Editing the website does not touch the server that holds the vaults |
| License | `AGPL-3.0-only` | Public source; distributed modifications must stay open. It does not forbid commercial use |
