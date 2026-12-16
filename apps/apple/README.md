# Exponential for iPhone, iPad and Mac

The native Apple app of the Exponential App ([specification](../../docs/spec.md)): SwiftUI for iOS 17, iPadOS 17
and macOS 14 and later. One code base, a sidebar and two panes on iPad and Mac, tabs on iPhone.

## Build

```bash
brew install xcodegen
cd apps/apple
xcodegen generate          # writes Exponential.xcodeproj from project.yml
open Exponential.xcodeproj # schemes Exponential_iOS and Exponential_macOS
```

Signing is automatic with your own team for running on a device; CI builds without signing.

Tests:

```bash
cd apps/apple/Packages/ExponentialKit && swift test      # unit tests, also on Linux (ExpCore)
xcodebuild test -project Exponential.xcodeproj -scheme Exponential_iOS \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' CODE_SIGNING_ALLOWED=NO
```

The UI tests start the app with `-ui-testing`: a debug build then reads the recorded answers of the demo site
(`Packages/ExponentialKit/Tests/ExpCoreTests/Fixtures`) instead of the network. Release builds carry no fixtures.

## Layout

| Path | What |
|---|---|
| `App/` | the app target: `@main`, the asset catalog (icons from `design/brand`), entitlements |
| `Packages/ExponentialKit/Sources/ExpCore` | Foundation only, builds and tests on Linux: white-label configuration, sites, OAuth 2 with PKCE, Keychain, the content service over [exponentialcms-client-swift](https://github.com/se7enxweb/exponentialcms-client-swift) with its ETag offline cache, field interpretation, the rich text parser, the GraphQL client with the shared documents of `contract/graphql`, capabilities and modes, routes |
| `Packages/ExponentialKit/Sources/ExpUI` | SwiftUI: design tokens, components, the screens, the string catalogs (en, de) |
| `UITests/` | XCUITest, including the store screenshots |
| `Config/` | `WhiteLabel.xcconfig` (generated from `config/app.config.json`: native bundle id, name, scheme), `Version.xcconfig` |
| `scripts/` | `apply-config.py` (white-label), `sync-contract.sh` (GraphQL documents), screenshot export, simulator pick |
| `fastlane/` | tests, screenshots, TestFlight uploads; the listing of "Exponential Native" in `fastlane/metadata` (EN, DE) |
| `docs/APP-STORE.md` | the owner's checklist for the App Store (account, certificates, App Store Connect, GPL) |

## Releases

Tags of the Apple app: `apple-v<version>` (`apple-v0.1.0`), equal to `MARKETING_VERSION` in `Config/Version.xcconfig`.
`.github/workflows/apple-release.yml` runs only for them and publishes the unsigned macOS and iOS Simulator builds;
`v*` tags belong to the Flutter app.

## Store identity

The native app is its own App Store record next to the Flutter app: bundle id `earth.exponential.app.native`,
store name "Exponential Native", deep-link scheme `earth.exponential.app.native:` (both from `apple.*` of
`config/app.config.json`, defaults derived from `app.*`). Its listing is in `fastlane/metadata`.

## White label

Change `config/app.config.json` at the root (name, bundle id, URL scheme, colours, preset sites, modes), replace
`design/brand/app-icon-1024.png` and regenerate the icons, then run `scripts/apply-config.py`. The configuration is
copied into the app bundle and read at start; nothing in the code changes.

## Status against the parity matrix (spec section 17)

| Feature | State |
|---|---|
| R1 Home, R2 Browse, R3 Content (field renderers, gallery with zoom, maps, relations, tags) | done |
| Rich text native renderer (paragraphs, headings, lists, quotes, code, tables, figures, links) | done |
| R4 Search (core, debounced, recent searches), R5 Bookmarks (local) and offline list | done |
| Offline cache (ETag, stale answers when offline, LRU, pin) | done |
| Multiple sites, add-site check (spec section 7), OAuth PKCE sign-in, API key sign-in | done |
| Share link, open in browser, deep links of spec 3.3 (`earth.exponential.app.native:/browse/97`, `/signin`, `/add-site?url=`, `/edit/{id}/current`, `/edit/{id}/locations` ...) | done |
| S2 About (build info, documentation at doc.exponential.earth directly under the version, try it online, bundled GPL text, credits, components, support; macOS app menu) | done |
| Documentation in three places: About, Settings (Help & Documentation), the Help menu on macOS (⌘?) and the overflow menu on iPhone | done |
| E1 drafts on the device with autosave, E2 create, E3 form with the Core field editors, save, publish, conflict, discard | done |
| E4 image upload (several at once, alternative text required) | done |
| E5 locations (all of them, hide, reveal, move, trash, add), E6, E7 as tabs of one object screen | done |
| Edit locks, scheduling | later (need the `editorial` set) |
| A1 Dashboard, A2 Approvals, A3 Notifications, A4 Users, A5 Cache, A6 System | done; each shows how to switch its feature set on when it is off |
| Light/dark, Dynamic Type, VoiceOver labels and headings, EN + DE | done |
| Media playback, search facets, server bookmarks, push (G7), widgets | later |

## Deviations from the spec

- **String keys**: the catalog uses `screen_element_meaning` keys (spec section 13); the shared `l10n/*.arb` of the
  Flutter app uses camelCase keys. A converter from the shared catalog follows, so the wording is the same on every
  platform.
- **Field names for anonymous readers**: sites with `SchemaAccess` for signed-in users only (as the demo site)
  answer `GET /classes` with 403, so Reader shows humanised field identifiers and the order of the answer, not the
  class's field names (reported to the spec as part of gap G6).
- **Mac Catalyst**: not built; the native macOS target is the Mac app.
- **Rich text editing** uses a plain-text markup (`## heading`, `**bold**`, `*italic*`, `[link](url)`, `- list`,
  `1. list`, `> quote`) with a toolbar and a live preview through the reading renderer, sent as simple HTML; a
  WYSIWYG editor needs the attributed-text editing of iOS 26 / macOS 26 and follows when those are the minimum.
- **Editing an existing object** starts from its published version (the core contract reads no drafts; gap G1
  "Read a draft"); a draft the app saved earlier is resumed from the device.
- **Fields are not grouped by category**: the class contract has no category (gap G6).

## License

GPL-2.0-or-later, as the repository. App Store considerations: [docs/APP-STORE.md](docs/APP-STORE.md).
