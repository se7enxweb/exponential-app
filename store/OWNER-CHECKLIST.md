# Owner checklist: accounts, signing and store listings

Everything in the stores needs an account that belongs to the project owner. Nothing has been submitted, and nothing
is submitted until you decide to. The steps are numbered so you can answer by number.

Prepared in this repository: listing texts in English and German (`store/metadata/*/listing.json`, written to the
fastlane folders by `tool/store_metadata.py`), the icon (`design/brand/`), the privacy policy (`docs/privacy.md`),
fastlane lanes that upload only as drafts or to internal testing (`store/fastlane`), and the Flathub, Snap and MSIX
configurations. CI builds every platform. A release tag attaches APK, AAB, the desktop bundles and the web zip.

## A. Decisions first

1. **Identifiers.** The defaults are bundle and application id `earth.exponential.app`, Flathub id
   `earth.exponential.app`, Snap name `exponential-app` and display name **Exponential**. They are permanent in every
   store once used. Change them in `config/app.config.json` and run `python3 apps/flutter/tool/rebrand.py` before
   the first upload.
2. **Publisher name** shown in the stores. Proposal: "Exponential" or the company name. Apple and Google show the
   legal entity of the developer account.
3. **Web demo hosting (decided 2026-12-16).** The web build stays on GitHub Pages
   (`https://se7enxweb.github.io/exponential-app/`). The kernel gets an allowed-origins setting, and
   demo.exponential.earth then allows the origin `https://se7enxweb.github.io` (spec G12).
4. **OAuth clients on each site** that the app signs in to (spec G2). The kernel matches one redirect URI per
   client, so each site needs:
   - a public client `exponential-app` (no secret) with redirect `earth.exponential.app:/oauth/callback` (iOS,
     Android, macOS);
   - a second public client for desktop with `http://127.0.0.1:47913/oauth/callback` (exactly this string: the kernel compares redirect URIs character by character) (Windows, Linux);
   - a third for the web demo with `https://<web origin>/auth.html`.
   The admin UI only creates confidential clients, so this needs a console step or a kernel change (spec G2).

## B. Apple App Store (iOS and macOS)

5. (Decided 2026-12-16: the Flutter app keeps `earth.exponential.app`. The SwiftUI app is a separate App Store
   app with `earth.exponential.app.native`, so it needs its own app record.) Enroll in the **Apple Developer Program** (organization: D-U-N-S number required; USD 99 a year).
6. In App Store Connect create the app record **Exponential** with bundle id `earth.exponential.app` (iOS and
   macOS can share one record as a universal purchase).
7. Create an **App Store Connect API key** (Users and Access > Integrations, role App Manager). Store its JSON file as
   a GitHub secret `APP_STORE_CONNECT_API_KEY_JSON`. Never put it in the repository.
8. Signing: let Xcode or fastlane `match` manage an **Apple Distribution** certificate and the provisioning
   profiles. Give the team id as secret `APPLE_TEAM_ID`. Until then CI builds iOS without signing and macOS
   unsigned.
9. Fill in **App Privacy** with "Data Not Collected" (the app has no analytics, see `docs/privacy.md`), the age
   rating questionnaire (4+), and the export compliance answer: uses only standard HTTPS, exempt. The Info.plist
   already says `ITSAppUsesNonExemptEncryption = false`.
10. **Screenshots**: 6.9" and 6.5" iPhone, 13" iPad, macOS 1280×800 or larger. The capture script is planned for the
    next wave (`store/screenshots/`).
11. Upload with `bundle exec fastlane ios testflight ipa=...` (TestFlight only). You submit for review in App Store
    Connect.

## C. Google Play

12. Create a **Google Play Console** developer account (USD 25 once; an organization needs a D-U-N-S number).
    New personal accounts must run a closed test with 12 testers for 14 days before production.
13. Create the app **Exponential**, package `earth.exponential.app`, free, category Productivity.
14. **Upload key**: `keytool -genkeypair -v -keystore upload.jks -keyalg RSA -keysize 4096 -validity 10000 -alias upload`.
    Keep it offline. Add GitHub secrets `ANDROID_KEYSTORE_BASE64` (`base64 -w0 upload.jks`),
    `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. CI then signs the APK and AAB. Enroll
    in **Play App Signing**, where Google holds the app signing key.
15. **Service account** for uploads (Play Console > API access): JSON key as secret `PLAY_SERVICE_ACCOUNT_JSON`.
16. Data safety form: "No data collected, no data shared". Content rating questionnaire. Target audience 18+ or
    all ages (no ads, no purchases).
17. Upload with `bundle exec fastlane android internal aab=...` (internal track, draft).

### C2. Native Android app (Kotlin and Compose), a separate Play app

17a. **Decided (owner 2026-12-16):** the native Android app is its own Play app, separate from the Flutter app:
     package **`earth.exponential.app.android`**, listing **"Exponential for Android"** / "Exponential für Android". The
     package name is permanent once uploaded; change it before the first upload through `android.applicationId` in
     `config/app.config.json`.
17b. In the same Play Console account create the app **Exponential for Android**, free, category Productivity.
17c. **Upload key** of its own (`keytool -genkeypair -v -keystore upload-native.jks -keyalg RSA -keysize 4096 -validity 10000 -alias upload`).
     Keep it offline. Add GitHub secrets `ANDROID_NATIVE_KEYSTORE_BASE64`, `ANDROID_NATIVE_KEYSTORE_PASSWORD`,
     `ANDROID_NATIVE_KEY_ALIAS`, `ANDROID_NATIVE_KEY_PASSWORD`. The release workflow (`android-release.yml`) then signs
     the APK and AAB; until then it publishes them unsigned. Enroll in **Play App Signing**.
17d. The service account of step 15 can serve both apps: grant it access to the new app in Play Console > Users and
     permissions.
17e. Data safety form: "No data collected, no data shared" (the same answers as step 16). Content rating questionnaire.
17f. Listing texts in English and German are in `apps/android/fastlane/metadata/android/`. Check them without
     changing anything: `cd apps/android && bundle exec fastlane android validate`.
17g. Screenshots: phone and 7"/10" tablet. Take them from a CI build of main on an emulator; they are not in the
     repository yet.
17h. Release tags: the native Android app has its own tag line **`android-v*`** (for example `android-v0.1.0`);
     `v*` stays the Flutter app's. The tag must match `versionName` in `apps/android/version.properties`.
17i. Upload with `cd apps/android && bundle exec fastlane android internal aab=...` (internal track, draft). You submit
     for review in the Play Console.

## D. Microsoft Store

18. Register a **Partner Center** developer account (individual: free since 2024; company: one-time fee).
19. Reserve the name **Exponential**. Copy Package/Identity/Name, Publisher and PublisherDisplayName into the GitHub
    secrets `MSIX_IDENTITY_NAME`, `MSIX_PUBLISHER`, `MSIX_PUBLISHER_NAME` (`store/windows/README.md`).
20. Age rating (IARC questionnaire), privacy policy URL, listing texts from `store/metadata`.
21. Upload the MSIX that CI builds. Microsoft signs it at submission.
21a. **Native Windows app (WinUI 3)**, a separate product: reserve **"Exponential for Windows"** as a new app.
21b. Copy its identity into the secrets `MSIX_WINUI_IDENTITY_NAME`, `MSIX_WINUI_PUBLISHER` and
     `MSIX_WINUI_PUBLISHER_NAME`.
21c. Use the listing texts in `apps/windows/packaging/store/{en-US,de-DE}/listing.json`.
21d. Upload the x64 and ARM64 `.msixupload` files from a CI run of main.
21e. winget: either the `msstore` source (no certificate of ours needed) or a signed MSIX on GitHub releases. The
     manifests in `apps/windows/packaging/winget` are prepared and not submitted.
21f. **Release tags (decided, owner 2026-12-16):** the WinUI app releases on its own tag line `windows-v*`, for
     example `windows-v0.1.0`. `v*` stays the Flutter app's. The other native apps use `apple-v*` and `linux-v*`.

## E. Flathub

Three Linux apps share the Flathub verification of `exponential.earth`: the Flutter app `earth.exponential.app`,
and the native desktop apps `earth.exponential.AppKde` (KDE/Qt) and `earth.exponential.AppGnome` (GTK). Each needs its
own `flathub/<id>` repository and pull request.


22. A GitHub account that will maintain `flathub/earth.exponential.app`. Domain verification: Flathub checks that
    `exponential.earth` belongs to the publisher. Put the token they give at
    `https://exponential.earth/.well-known/org.flathub.VerifiedApps.txt` (a change on our server: your approval).
23. Fill the `sha256` in `store/flatpak/earth.exponential.app.yml` from the release's `SHA256SUMS`. Open the pull
    request to `flathub/flathub` (new-pr branch) and answer the review.

## F. Snap Store

Register three names: `exponential-app` (Flutter), `exponential-app-kde` and `exponential-app-gnome` (native
desktop apps).


24. Create an **Ubuntu One** account and register the name: `snapcraft register exponential-app`.
25. Build with `snapcraft` from `store/snap`, then `snapcraft upload --release=edge`. Promote to stable when ready.

## G. Exponential App Store (appstore.exponential.earth, appstore.se7enx.com)

26. The store lists Composer packages of type `exponential-extension` that are on the Official Status List and the
    approved list. The app is not an extension, so the feed does not pick it up. Choose one:
    - (a) add an "Apps" entry type to the store, a listing that links to the platform stores and the release
      downloads (a store feature, built as tested code);
    - (b) publish a small extension `se7enxweb/exp_app_connect`. It would show a QR code in the admin to add the site
      to the app, register the OAuth public clients of A.4 with one click, and serve the
      `.well-known/assetlinks.json` and `apple-app-site-association` files of gap G9. That extension can be listed
      normally and links to the app.
    Recommendation: (b), because it closes gaps G2 and G9 for every site at the same time.
27. The listing text is ready in `store/exponential-appstore/listing.md` (English and German). It needs your
    approval and an entry on the approved list of the OSL.

## H. After the accounts exist

28. Add the secrets named above in GitHub > se7enxweb/exponential-app > Settings > Secrets and variables > Actions.
29. Tell me which stores to prepare uploads for. I prepare drafts, and you press "submit".
