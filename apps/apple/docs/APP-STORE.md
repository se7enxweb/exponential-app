# App Store: the owner's checklist for the native Apple app

What has to happen in Apple's systems before the SwiftUI app (apps/apple) can be on the App Store and the Mac App
Store. The repository is ready for each step; none of them can be done from CI or by a contributor, because they
need the owner's Apple account. **Nothing in this repository submits anything for review.**

## 1. Two App Store records

The owner decided (2026-12-16) that both apps go to the App Store, each under its own record:

| App | Bundle id | Store name | Listing texts |
|---|---|---|---|
| Flutter app (`apps/flutter`) | `earth.exponential.app` | Exponential | `store/fastlane/metadata/ios` |
| Native SwiftUI app (`apps/apple`) | `earth.exponential.app.native` | Exponential Native | `apps/apple/fastlane/metadata` |

Both show "Exponential" under the icon on the device; store names must be unique, hence "Exponential Native",
subtitle "Built for iPhone, iPad and Mac" / "Für iPhone, iPad und Mac". The native app's id and deep-link scheme come
from `apple.nativeBundleId` / `apple.nativeUrlScheme` of `config/app.config.json` (default: the Flutter values plus
`.native`), so the two apps never claim the same links. Sign-in uses the same OAuth client and redirect URI
(`earth.exponential.app:/oauth/callback`) in both: ASWebAuthenticationSession receives the redirect itself.

Everything below is done **once per record** where it says App ID or App Store Connect app; the account,
certificates and API key are shared.

Before the first submission, check that the description lists only what that build offers (Editor and Admin
arrive in later versions of the native app).

## 2. Apple Developer Program

1. Enrol the organisation (not a person) in the Apple Developer Program: <https://developer.apple.com/programs/>
   (99 USD a year; the D-U-N-S number of the organisation is needed, which takes a few days if it has none).
2. Note the **Team ID** (Membership details). CI and fastlane read it from `FASTLANE_TEAM_ID`.
3. Add the people who release as App Manager in App Store Connect, Users and Access.

## 3. Identifiers and capabilities

In Certificates, Identifiers & Profiles:

1. App IDs `earth.exponential.app` (Flutter) and `earth.exponential.app.native` (SwiftUI), platforms iOS and macOS,
   no extra capabilities for 1.0. (Associated Domains
   comes later, with universal links: spec gap G9.)
2. The UI test runner needs no App ID for store builds.

## 4. Certificates (once, then every year)

| Certificate | For |
|---|---|
| Apple Distribution | signing the iOS and Mac App Store builds |
| Mac Installer Distribution | signing the Mac `.pkg` for upload (`MAC_INSTALLER_CERT_NAME`) |
| Developer ID Application (optional) | a notarised Mac build outside the store (the release zip of spec section 20) |

Keep the private keys in the owner's keychain and in the CI secret store only. Never commit a `.p12` or a profile
(the repository's `.gitignore` refuses them).

## 5. App Store Connect

1. Two new apps, platforms iOS and macOS, primary language English (U.S.):
   "Exponential" with `earth.exponential.app`, SKU `exponential-app`, and "Exponential Native" with
   `earth.exponential.app.native`, SKU `exponential-app-native`. (If a name is taken on the store, choose
   "Exponential CMS" / "Exponential CMS Native".)
2. An API key (Users and Access, Integrations, App Store Connect API, role App Manager). Save the `.p8` and write
   the JSON key file that fastlane reads to a private path; set `APP_STORE_CONNECT_API_KEY_PATH` to it.
3. **App Privacy:** "Data Not Collected" (spec section 16; `docs/privacy.md`). Privacy policy URL:
   <https://exponential.earth/privacy>.
4. **Age rating:** the app shows content of any site a person adds, which the developer does not control, so
   "Unrestricted Web Access" is answered **Yes**, which gives 17+ (18+ in the 2025 scheme). A white-label build
   locked to one site (`sites.allowUserSites: false`) can answer No and get 4+.
5. **Export compliance:** the app uses only the system's HTTPS; `ITSAppUsesNonExemptEncryption` is `false` in the
   Info.plist, so no question per build.
6. **App Review information:** a sign-in for the reviewer on a demo site (a read-only editor account of
   `demo.exponential.earth`) and a note: "The app reads any Exponential site; the demo site is preset. Editing needs
   an account of that site; use the account given." Without it, review rejects apps whose features need a login.
7. **Categories:** Productivity (primary), News (secondary), as the listing files say.

## 6. GPL-2.0-or-later and the App Store

The app is GPL-2.0-or-later. The App Store's terms (the Usage Rules of the Apple Media Services Terms) add
restrictions on the people who download an app — a limited number of devices, no redistribution — that the GPL
(section 6 of GPLv2: "You may not impose any further restrictions on the recipients' exercise of the rights
granted herein") does not allow a distributor to add to someone else's GPL code. In practice:

- **The copyright holders can do it.** A distributor that owns the copyright in all of the code may publish its
  own work on the App Store under any terms, because it does not need the GPL's permission to do so. The owner
  must therefore hold the copyright (or a licence beyond the GPL) for **every** line in the app:
  - this repository's code: written for the owner; contributions need a contributor agreement that grants the
    owner the right to distribute through app stores (or assign copyright) — add one before accepting outside
    pull requests to `apps/apple`;
  - `exponentialcms-client-swift`: offered under MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later — choose **MIT** for
    the App Store build, which has no such conflict;
  - no other third-party code is linked (the app uses only Apple's frameworks).
- Keep the **source of every store build public** (the tag of the version, spec section 20) and say so in the app
  (Settings, About, Licenses, which links the source).
- Optionally add an App Store exception to the licence notice (as some GPL apps do): "As a special exception, the
  copyright holders give permission to distribute this program through the Apple App Store." It helps third parties
  who fork and publish a white-label build; it only covers code by the holders who agreed to it.
- This is a note for the owner, not legal advice; have it confirmed once before the first submission.

## 7. Build, check, upload (no submission)

```bash
cd apps/apple
bundle install
bundle exec fastlane tests                # unit + UI tests, iOS Simulator and macOS
bundle exec fastlane screenshots          # store screenshots, EN and DE, from recorded answers
bundle exec fastlane ios beta             # signed IPA to TestFlight (internal testing)
bundle exec fastlane mac beta             # signed pkg to TestFlight for Mac
bundle exec fastlane ios metadata         # texts and screenshots to App Store Connect, no submission
bundle exec fastlane mac metadata
```

Then, in App Store Connect, by hand: test the TestFlight build, pick it in the version, answer the review
questions, and press **Submit for Review**. That button is the owner's.

## 8. Every release

1. Raise `MARKETING_VERSION` (SemVer, the app's tag) and `CURRENT_PROJECT_VERSION` (build number, always up) in
   `Config/Version.xcconfig`.
2. Release notes in `store/metadata/*/listing.json`, then `fastlane metadata` (the shared lane in `store/`).
3. Tag only after CI is green, with the Apple tag line: `apple-v<version>` (`apple-v0.1.0`); `v*` belongs to the
   Flutter app. The tag must equal `MARKETING_VERSION`. The workflow "Apple release" then builds the unsigned macOS
   and iOS Simulator apps with checksums and publishes them as the GitHub release of the tag. A pushed tag is
   permanent (spec section 20).
