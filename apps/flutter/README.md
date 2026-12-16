# Exponential App for Flutter

One code base for iOS, Android, macOS, Windows, Linux and the web, built to the product specification
[`docs/spec.md`](../../docs/spec.md). The core content REST API is read through
[`exponentialcms_client`](https://pub.dev/packages/exponentialcms_client). Writes go through GraphQL with the
documents of [`contract/graphql`](../../contract/graphql), and admin data through the kernel's feature sets.

## Build

```bash
cd apps/flutter
flutter pub get
flutter test
flutter run -d chrome            # or: -d macos, -d windows, -d linux, an emulator or a device
flutter build apk                # appbundle, ios, macos, windows, linux, web
```

CI (`.github/workflows/flutter.yml`) runs analyze, the tests and every build on GitHub-hosted runners. A tag
`v<version>` (equal to `version:` in `pubspec.yaml`) builds the release artifacts and attaches them to a GitHub
release. A pushed tag is permanent: fix a mistake with the next version.

## Layout

| Path | What |
|---|---|
| `lib/config/` | white-label configuration (spec 14) |
| `lib/design/` | theme from the tokens, the contrast rule (spec 11) |
| `lib/core/api/` | core contract, GraphQL, feature sets, errors (spec 5, 15) |
| `lib/core/auth/` | PKCE, OAuth sign-in, sessions in secure storage (spec 6) |
| `lib/core/http/`, `lib/core/storage/` | ETag cache, offline store (spec 8) |
| `lib/features/reader/` | R1–R5 |
| `lib/features/editor/` | E1–E7, field editors (spec 9) |
| `lib/features/admin/` | A1–A6 |
| `lib/features/settings/` | S1, sites, sign-in |
| `lib/l10n/` | `app_en.arb`, `app_de.arb` (generated from `tool/l10n_source.py`; copies in `/l10n`) |
| `test/` | unit and widget tests on the recorded answers of `contract/fixtures` |

## Rebranding

Edit `config/app.config.json` (schema: `config/app.config.schema.json`) and copy it to
`apps/flutter/assets/config/`. Replace `assets/brand/*`. For a web build, replacing `app.config.json` next to
`index.html` is enough. The platform ids (Android `applicationId`, iOS/macOS bundle id, URL scheme) are set in the
platform folders. `python3 tool/rebrand.py` writes them, and the launcher icons, from the configuration.

## Deviations from the spec (0.1.0)

- **Preview** (E3) renders the form's current values locally instead of fetching them with a preview token. It
  works offline and shows exactly what will be sent.
- **Web sign-in** keeps tokens in memory only, so a reload signs out. The spec allows `sessionStorage` behind a
  "keep me signed in" choice, which is planned.
- **Desktop sign-in** (Windows, Linux) redirects to `http://localhost:47913/oauth/callback`, because the kernel
  matches exactly one redirect URI per client (spec G2).
- **Alt text of an image already stored** cannot be changed without uploading a new file (gap G10). A new upload
  carries its alt text (`FieldInput.value`).
- **Push notifications** wait for gap G7. Notifications refresh while the app is open.
- **Data saver** hides images everywhere, because the app does not read the connection type.
