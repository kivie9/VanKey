# VanKey

Manage passwords, keys and 2FA (TOTP) codes with end-to-end encryption. Works offline and syncs between devices.
A replacement for Google Authenticator that can import directly from it.

## Where to start

| I want to | Go to |
|---|---|
| Use VanKey | [Install](#install), then the [quick user guide](docs/guide/user-guide.md) (Vietnamese) |
| Run my own sync server | [Server setup](server/README.md#deploying-to-cloudflare-one-time-setup) |
| Build or change the code | [Build and run](#build-and-run) |
| Publish my own version | [Run your own version](#run-your-own-version) |

By default the app syncs through the official server, `vankeyapp.onigix.com`. The vault is encrypted on your device before it is sent. On the first screen you can choose your own server instead.

- All documentation: [docs/README.md](docs/README.md)
- Quick user guide (Vietnamese): [docs/guide/user-guide.md](docs/guide/user-guide.md) · Status: [docs/project/STATUS.md](docs/project/STATUS.md)
- How data is protected: [vault format](docs/technical/vault-format.md) · [sync](docs/technical/sync.md) · [threat model](docs/technical/threat-model.md)

## Official downloads

The only official sources are [vankey.onigix.com](https://vankey.onigix.com) and [github.com/kivie9/VanKey](https://github.com/kivie9/VanKey). Do not install builds from anywhere else: a modified password manager can steal everything in your vault.

## Install

Download from the [latest release](https://github.com/kivie9/VanKey/releases/latest).

| System | File | How to install |
|---|---|---|
| Android 7.0 or newer | `vankey-<version>-android.apk` | Open the file on the phone. When asked, allow your browser or file manager to install apps |
| Windows | `vankey-<version>-windows-setup.exe` | Run it; no administrator rights needed. The installer is not code-signed, so SmartScreen warns: check that the file came from the release page above, then choose **More info → Run anyway** |
| Windows, without installing | `vankey-<version>-windows-portable.zip` | Unzip and run `vankey.exe` |

There is no iOS download. After installing, create an account or sign in. **Save the recovery key** when it is shown: if you lose both it and your password, and no signed-in device can still open the vault, nobody can open it.

The server also has a read-only web app at `/app/` for viewing and copying. Create the account and add items in the installed app.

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

### Requirements

| For | You need |
|---|---|
| Everything in `app/` | [Git](https://git-scm.com/) and [Flutter](https://docs.flutter.dev/get-started/install) stable (developed with 3.50.0; `app/pubspec.yaml` requires Dart 3.14 or newer) |
| Android builds | Android SDK and JDK 21 |
| Windows builds | Windows with **Developer Mode** on (for plugin symlinks) and Visual Studio with the **Desktop development with C++** workload |
| Windows installer | [Inno Setup 6](https://jrsoftware.org/isinfo.php) |
| Server, web app and end-to-end tests | [Node.js](https://nodejs.org/) 22.6 or newer |
| Website (`site/`) | Node.js 22.22 or newer, see [site/README.md](site/README.md) |

Run `flutter doctor` to check your setup.

### Commands

```powershell
git clone https://github.com/kivie9/VanKey.git
```

```powershell
cd VanKey/app
```

```powershell
flutter pub get
```

```powershell
flutter test                                   # all tests
flutter analyze                                # must be clean
# end-to-end tests need Node 22.6+ (they start server/dev/serve.ts automatically); without Node they are skipped
flutter run --release -d <device id>           # install on a phone (use release: debug is much slower with Argon2id)
dart run tool/import_check.dart <file> --titles --codes   # test the importer with a real export file, print 2FA codes to compare with the old app
```

**Signing an Android release:** run `app/scripts/create-android-signing-key.cmd` once to create the key (stored in `%USERPROFILE%\vankey-signing`) and `app/android/key.properties`. Without a key, local builds are signed with the debug key (with a warning), and CI stops completely. Keep the `.jks` file and its password somewhere safe: if you lose them, you can no longer publish updates over an installed release.

Note: `android/gradle.properties` sets `kotlin.incremental=false` so that builds work when the project and the pub cache are on different drives.

The server and web app have their own commands: see [server/README.md](server/README.md).

## Run your own version

To use only your own server with the official apps, [set up the server](server/README.md#deploying-to-cloudflare-one-time-setup) and enter its address in the app. Nothing below is needed.

To distribute your own build, change these. The license requires the source of your version to stay available under `AGPL-3.0-only`, including to users of a server you modify, and does not cover the VanKey name or logo (see [License](#license)).

| What | Where |
|---|---|
| Name and logo | `app/android/app/src/main/AndroidManifest.xml`, the UI strings in `app/lib/` (search for `VanKey`), `app/installer/vankey.iss`, `app/windows/runner/Runner.rc`, icons (`docs/brand/`, `app/tool/make_icon.dart`), `server/web/`, `site/` |
| App identity, so your app does not replace the official one | `applicationId` in `app/android/app/build.gradle.kts`, `AppId` in `app/installer/vankey.iss`, `CompanyName` and `ProductName` in `app/windows/runner/Runner.rc` (they also choose the vault folder; change them before the first release), the bundle identifier in `app/ios/` |
| Default sync server | `ServerPolicy` in `app/lib/app/constants.dart`: `defaultUrl`, `backupUrl` and `officialName` |
| Terms and Privacy links | Build with `--dart-define=SITE_URL=https://your-site`; set the `SITE_URL` variable when building `site/` |
| Legal pages and contact address | `site/src/pages/` and [docs/SECURITY.md](docs/SECURITY.md). They name the official operator and email, so rewrite them |
| Repository and download links | `releasesRepo` in `app/lib/app/update_check.dart`, `AppUrl` in `app/installer/vankey.iss`, `REPO` and `WEB_APP` in `site/src/config.ts`, the "official sources" text in `site/src/i18n/`, the links in `server/web/src/app/brand.tsx` and `vault-view.tsx`, the Deploy button in `server/README.md` |
| Cloudflare database and backups | `server/wrangler.toml` |
| Android signing in CI | Repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_ALIAS`. `app/scripts/create-android-signing-key.cmd` creates the key and prints the commands |

Before letting other people register on your server, read section 6 of the [operations notes](docs/operations/operations-notes.md).

## License

Copyright (c) 2026 VanKey.

VanKey is licensed under the [GNU Affero General Public License v3.0](LICENSE), version 3 only (`AGPL-3.0-only`). It comes with no warranty. Third-party components, such as libraries and the bundled fonts, keep their own licenses.

The license does not grant permission to use the VanKey name or logo for other people's versions. If you distribute a modified version or run it as a service, give it a different name and logo.

To contribute, read [CONTRIBUTING.md](CONTRIBUTING.md).
