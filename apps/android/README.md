# Exponential for Android (native)

The native Android app of Exponential: Kotlin and Jetpack Compose (Material 3), built to
[docs/spec.md](../../docs/spec.md). It is a separate Google Play app from the Flutter build:
package `earth.exponential.app.android`, listing "Exponential for Android" / "Exponential für Android".

## Build

Requirements: JDK 17, the Android SDK (compileSdk 36), Python 3 (the build writes `build_info.json`).

```bash
cd apps/android
./gradlew testDebugUnitTest          # unit tests (JVM)
./gradlew lintDebug
./gradlew assembleDebug              # app/build/outputs/apk/debug/app-debug.apk
./gradlew assembleRelease bundleRelease
./gradlew connectedDebugAndroidTest  # Compose UI tests on a device or emulator
```

Release builds are signed only when the upload key is given in the environment (`ANDROID_KEYSTORE_PATH`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`); otherwise they are unsigned.

CI: `.github/workflows/android.yml` (GitHub-hosted runners: checks, unit tests, lint, debug and release builds, the
Compose UI tests on an emulator). Releases: tag line `android-v<version>` (`.github/workflows/android-release.yml`),
which must match `versionName` in `version.properties`; `v*` belongs to the Flutter app.

## What is shared, what is generated

| Source | In the app | How |
|---|---|---|
| `config/app.config.json` | assets `app.config.json`, application id, schemes, launcher name | Gradle (`sharedAssets`, `defaultConfig`) |
| `contract/graphql/*.graphql` | assets `graphql/` | Gradle (`sharedAssets`); every write sends these documents by name |
| `LICENSE` | assets `LICENSE.txt`, shown in full in About | Gradle |
| git, `version.properties`, `gradle/libs.versions.toml` | assets `build_info.json` (spec S2) | `tools/build_info.py`, run by Gradle before every build |
| `l10n/app_{en,de}.arb` + `l10n/android_{en,de}.arb` | `res/values{,-de}/strings.xml` | `python3 tools/arb_to_strings.py` (CI: `--check`) |
| `design/tokens.json` | `ui/theme/Tokens.kt` | `python3 tools/gen_tokens.py` (CI: `--check`) |
| `design/icons.json` + Lucide | `ui/icons/ExpIcons.kt` (24 dp, stroke 1.75) | `python3 tools/gen_icons.py <lucide-static/package>` |

White label: edit `config/app.config.json` (optional object `android`: `applicationId`, `deepLinkScheme`,
`displayName`) and rebuild. The launcher icon is `app/src/main/res/drawable/ic_launcher_foreground.xml`, drawn from
`design/brand/mark.svg`; a rebrand replaces that file with its own mark.

## Architecture

- `core/`: pure Kotlin, unit tested: configuration, build info, routes of spec 3.3, PKCE, error mapping (spec 15),
  field value formats per datatype (spec 9), the native rich text model and the editor markup (spec 10).
- `data/`: the per-site API (`SiteApi`): reads through the Kotlin client `earth.exponential:exponentialcms-client`
  (Maven Central), writes through GraphQL (`GraphQLClient`, the shared documents), feature sets as plain HTTP
  (`OperationsClient`, `AdminService`, `EditorialService` ...). One OkHttp client per site carries the ETag cache
  (`HttpCache`: Room rows plus body files; If-None-Match, 304 reuse, offline answers, LRU eviction, pins) and the
  bearer (`SessionManager`: PKCE through a Custom Tab, refresh 60 s before expiry and once after a 401). Tokens are
  in EncryptedSharedPreferences backed by the Android Keystore. Drafts, bookmarks and the upload queue are in Room.
- `ui/`: Compose screens: Reader R1–R5, Editor E1–E7, Admin A1–A6, Settings S1, About S2.

Sign-in: the site's page opens in a Custom Tab; the shared redirect `earth.exponential.app:/oauth/callback`
(spec 6, G2) arrives at `OAuthRedirectActivity`. The verified https redirect `{webOrigin}/android/oauth/callback` is
declared for when `assetlinks.json` is published (G9). Deep links use the app's own scheme
`earth.exponential.app.android://` with the routes of spec 3.3.

## Parity (spec 17)

| Feature | Status |
|---|---|
| R1 Home, R2 Browse (breadcrumb, sort, paging, list/detail on wide screens), R3 Content | done |
| Rich text native renderer, image gallery with zoom, media playback (platform player) | done |
| R4 Search (as you type, class filters, sort, recent, offline search of the cache), suggestions with set `search` | done |
| R5 Bookmarks (local, merged with set `bookmarks`), offline pins with sizes, Refresh all | done |
| Offline cache (ETag, stale-while-revalidate, "Updated …", offline banner), limit 50 MB–2 GB | done |
| Several sites, add with the checks of spec 7, default, order | done |
| OAuth PKCE sign-in, API key sign-in, sign-out with session revoke (set `account`) | done |
| E1 drafts (local + editorial), E2 create (access.capabilities), E3 edit with Core and Extended editors, autosave, preview, publish, conflict dialog, edit locks | done |
| E4 image upload (camera, library, files) with alt text and a retry queue | done |
| E5 Locations, E6 Translations, E7 Versions with word diff and restore | done |
| A1 Dashboard (60 s refresh), A2 Approvals, A3 Notifications (+ preferences, 5 min polling), A4 Users, A5 Cache, A6 System | done |
| Light, dark, high contrast, dynamic color; text to 200 %; EN and DE; TalkBack names and headings | done |
| S2 About with Documentation, Try it online; doc.exponential.earth in About, Settings and the overflow menu; the S2 test | done |
| Push notifications (G7), App Links (G9), widgets | later |

## Deviations from the spec

- **Typography**: the token type scale is mapped onto the Material 3 type roles (display, headline, title, body,
  label). Sizes follow the system font size and the in-app override (85–200 %).
- **Dynamic color**: with "Use wallpaper colors" (on by default, Android 12+) the neutral surfaces follow the
  wallpaper; primary and secondary stay the brand's, shifted for contrast. High contrast always uses the tokens.
- **eztags**: edited with the Generic editor ("Edit on the website"): the core contract delivers the raw serialized
  value (G11), and writing a tag list needs tag ids the app cannot look up yet.
- **ezgmaplocation**: latitude, longitude and address fields plus "Open in maps" instead of a map pin (no map SDK).
- **Preview**: E3 previews the form through the reader's renderers in the app; the site configuration has no preview
  URL, so there is no "Open preview in browser".
- **E5 Section and States** (set `objects`) and **E7 Schedule** are not offered yet: there are no shared GraphQL
  documents for them in `contract/graphql/`.
- **Crop and rotate** in E4 (optional in the spec) are not offered.
