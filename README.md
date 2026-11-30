# VanKey

Manage passwords, keys and 2FA (TOTP) codes with end-to-end encryption. Works offline and syncs between devices.
A replacement for Google Authenticator that can import directly from it.

- All documentation: [docs/README.md](docs/README.md)
- Quick user guide (Vietnamese): [docs/guide/user-guide.md](docs/guide/user-guide.md) · Status: [docs/project/STATUS.md](docs/project/STATUS.md)
- How data is protected: [vault format](docs/technical/vault-format.md) · [sync](docs/technical/sync.md) · [threat model](docs/technical/threat-model.md)

## Official downloads

The only official sources are [vankey.onigix.com](https://vankey.onigix.com) and [github.com/kivie9/VanKey](https://github.com/kivie9/VanKey). Do not install builds from anywhere else: a modified password manager can steal everything in your vault.

## Structure

```
app/lib/core/   pure Dart core (crypto, vault, TOTP, import/export, security, sync), no Flutter dependency
app/lib/app/    UI and state (VaultController, screens, Vietnamese/English localization)
app/test/       tests for core, sync, UI and translation strings
app/tool/       command-line tools (import_check: test the importer with real files; interop: cross-check against libsodium)
server/         optional Cloudflare Worker + D1 server: see server/README.md
docs/           documentation
```

## Build and run

You need Flutter (project path: `E:\code\libs\flutter`), the Android SDK, and Windows **Developer Mode** (for plugin symlinks).

```powershell
cd app
flutter test                                   # all tests
flutter analyze                                # must be clean
# end-to-end tests need Node 22.6+ (they start server/dev/serve.ts automatically); without Node they are skipped
flutter run --release -d <device id>           # install on a phone (use release: debug is much slower with Argon2id)
dart run tool/import_check.dart <file> --titles --codes   # test the importer with a real export file, print 2FA codes to compare with the old app
```

**Signing an Android release:** run `app/scripts/create-android-signing-key.cmd` once to create the key (stored in `%USERPROFILE%\vankey-signing`) and `app/android/key.properties`. Without a key, local builds are signed with the debug key (with a warning), and CI stops completely. Keep the `.jks` file and its password somewhere safe: if you lose them, you can no longer publish updates over an installed release.

Note: the project lives on a different drive from the pub cache, so `android/gradle.properties` sets `kotlin.incremental=false`.

## License

Copyright (c) 2026 VanKey.

VanKey is licensed under the [GNU Affero General Public License v3.0](LICENSE), version 3 only (`AGPL-3.0-only`). It comes with no warranty. Third-party components, such as libraries and the bundled fonts, keep their own licenses.

The license does not grant permission to use the VanKey name or logo for other people's versions. If you distribute a modified version or run it as a service, give it a different name and logo.

To contribute, read [CONTRIBUTING.md](CONTRIBUTING.md).
