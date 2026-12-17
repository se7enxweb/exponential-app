# Exponential for KDE Plasma

The Exponential App as a native KDE application: Qt 6, QML and [Kirigami](https://develop.kde.org/frameworks/kirigami/),
built to the shared [product specification](../../docs/spec.md). It reads, edits and administers any Exponential 6.0.15+
site through the kernel's contract: the content REST API through the generated client
[exponentialcms-client-qt](https://github.com/se7enxweb/exponentialcms-client-qt), GraphQL documents of
[contract/graphql](../../contract/graphql) for writes, and the feature-set operations for admin data.

| | |
|---|---|
| Application id | `earth.exponential.AppKde` (CMake `-DEXP_APP_ID=`) |
| Executable | `exponential-app-kde` |
| Flatpak | [packaging/flatpak/earth.exponential.AppKde.json](packaging/flatpak/earth.exponential.AppKde.json) (KDE runtime 6.11) |
| Snap | [packaging/snap/snapcraft.yaml](packaging/snap/snapcraft.yaml) (`exponential-app-kde`, core24, kde-neon-6) |
| License | GPL-2.0-or-later |

## What it does

- **Reader** (R1–R5): home with the site's hero and sections as cards, the content tree with breadcrumb and
  sorting (25 at a time as you scroll), content with native rich text (headings, lists, quotes, code, tables, images,
  figures; no web view), image zoom with wheel and pinch, files, relations, links, maps, tags that search; search as
  you type with type filters and recent searches; bookmarks; "Save offline" for a page, its images and its first 50
  children.
- **Offline** (spec 8): every answer is stored in SQLite with its ETag and shown at once, then refreshed
  (stale-while-revalidate, `If-None-Match` → 304); an "Offline – showing saved content" banner; offline search over
  stored names and text; 50 MB–2 GB limit with least-recently-used eviction, saved pages never evicted; sign-out
  deletes what was read with the token. Images go through the same store (`image://exp/`).
- **Sites** (spec 7): the configured sites plus your own; adding one checks `/api/content/v1/version` and tells
  unreachable, not Exponential, API off and too old apart. Each site has its own session, cache, bookmarks, drafts.
- **Sign-in** (spec 6): OAuth 2 authorization code with PKCE S256 in the system browser (the portal in Flatpak and
  Snap), back through `{urlScheme}:/oauth/callback` (D-Bus activation of the running app) or, per site, through the
  fixed loopback `http://127.0.0.1:47913/oauth/callback` (gap G2 e/f). Tokens and personal API keys live only in
  KWallet or the Secret Service (QtKeychain). Refreshed 60 s before expiry and once after a 401.
- **Editor** (E1–E4): My drafts (local, gap G3) with offline saves queued and sent when the site answers again;
  Create (parent from the tree, classes allowed there through `access.capabilities` when the site offers it,
  language); Edit with an editor for every Core datatype of spec 9 — including a native rich text editor
  (paragraph, H2–H4, bold, italic, link, lists, quote; pasted HTML is cleaned) — required markers, local and server
  validation at the field, autosave every 5 s, Save draft (Ctrl+S), Publish (Ctrl+Enter) with `expectedVersion` and
  the "Reload / Publish anyway" dialog, Preview (and a live preview beside the form on wide windows), Discard;
  Media: images with alternative text (required unless decorative), name, target folder, progress and a retry queue
  (5 s, 30 s, 2 min, 10 min).
- **Admin** (A1, A3, A5, A6): dashboard tiles for health, notifications, approvals, publishing and cache (each only
  when its feature set is on, refreshed every 60 s); notifications (unread filter, mark read, mark all read,
  dismiss); cache status and purge of the whole site, a section (`p<node>` tags) or named tags, after a
  confirmation; system health checks, versions, schema hash, feature sets, languages, and a diagnostic summary to
  copy.
- **Settings and About** (S1, S2): sites (order, default, sign-in options, remove), account, appearance (system,
  light, dark, high contrast), text size 85–200 %, language, offline storage, Help & documentation; About with build
  info, the Documentation section (doc.exponential.earth first, the headless and OAuth guides, eZpedia,
  exponential.earth) and Try it online (the hosted Flutter and web apps) under the version, copyright,
  the full license text, credits, support, extending and links.
- **Modes** (spec 2): Reader always; Editor and Admin only when `access.check` (or, without the set, the signed-in
  GraphQL user and the admin feature sets) says the user has them. Screens whose feature set is off explain the
  setting the site administrator would switch on.

## Design

KDE HIG rather than the mobile layout: a sidebar (a drawer on narrow windows) with the site switcher, the mode
switcher and the destinations of the mode; pages open as columns, so lists and details sit side by side on wide
windows. Kirigami cards, placeholder messages, inline messages and passive notifications; Kirigami Addons form cards
for settings. The design tokens become real KDE color schemes at start (light, dark, high contrast with 7:1 primary),
with the brand primary shifted in OKLCH lightness until it reaches 4.5:1 (spec 11); the build fails when a
white-label brand color cannot reach it (`exp-brand-check`). "Like the system" keeps the Plasma color scheme and uses
the brand only as an accent. Icons are Breeze icons that match the Lucide names of [design/icons.json](../../design/icons.json).

Accessibility: every control has an accessible name, lists announce state (hidden, unread, offline), headings are
marked, Escape goes back, `/` searches, F5 refreshes, Ctrl+S saves and Ctrl+Enter publishes in the editor, text
scales to 200 % without clipping (tested).

## Build

Needs Qt ≥ 6.6, KDE Frameworks ≥ 6.3 (Kirigami, I18n, CoreAddons, DBusAddons, ColorScheme, Config), Kirigami Addons,
QtKeychain (Qt 6), ECM, CMake ≥ 3.24. On Fedora:

```bash
sudo dnf install cmake ninja-build gcc-c++ extra-cmake-modules qt6-qtbase-devel qt6-qtdeclarative-devel \
  kf6-kirigami-devel kf6-kirigami-addons-devel kf6-ki18n-devel kf6-kcoreaddons-devel kf6-kdbusaddons-devel \
  kf6-kcolorscheme-devel kf6-kconfig-devel qtkeychain-qt6-devel kf6-qqc2-desktop-style
cmake -S apps/kde -B build -G Ninja && cmake --build build && ctest --test-dir build
./build/bin/exponential-app-kde
```

The generated client is found with `find_package(ExponentialClient)` or fetched (tag v0.0.2) at configure time.

Flatpak: `flatpak-builder --user --install build-flatpak apps/kde/packaging/flatpak/earth.exponential.AppKde.json`.
Snap (from the repository root): `cp apps/kde/packaging/snap/snapcraft.yaml . && snapcraft`.

### White label

`-DEXP_APP_CONFIG=/path/to/app.config.json -DEXP_APP_ID=com.example.News -DEXP_APP_BINARY=example-news` builds a
rebranded app: name, URL scheme, brand colors, sites (and whether users may add their own), modes, features and
media aliases come from the configuration (spec 14). Replace `design/brand/` (or pass `-DEXP_BRAND_DIR=`) for the
icon.

## Tests

`ctest` runs, all without a live server (spec 19):

- `tst_core`: PKCE with the RFC 7636 appendix B vector, authorize URL, callback, token bodies and answers, routes of
  spec 3.3, the error mapping of spec 15, the white-label configuration (repository file, defaults, unknown keys),
  contrast and the tone shift, the color schemes of the tokens (every text pair ≥ 4.5:1).
- `tst_fieldcodec`: a round trip per Core datatype of spec 9, FieldInput format, locale-aware decimals, validation.
- `tst_richtext`: the HTML subset of spec 10, implicit tags, links and images made absolute, `javascript:` removed.
- `tst_httpcache`: keys, ETag revalidation, LRU with pins, sign-out purge, site separation, local search.
- `tst_services` against [tests/mock_site.py](tests/mock_site.py): the generated client and the 304 path,
  siteaccess header, paging, search, images, capability discovery, PKCE sign-in with state check, refresh after
  401, the editor (create, server field error, save, DraftEditing fallback, publish, CONFLICT and publish anyway,
  autosave restore), uploads, feature sets, pin and offline reading, sign-out purge.
- `tst_qml`: every screen loads without a QML warning — light, dark, high contrast, 200 % text, narrow window,
  German, signed out and signed in; with `EXP_SCREENSHOT_DIR` it writes the store screenshots.
- desktop file and AppStream validation.

## Translations

English and German (formal "Sie"). `tools/extract-messages.sh` updates `po/exponential-app-kde.pot` and the
catalogs; `tools/write-de-po.py` writes the German catalog from `tools/de_translations.py` and fails on a missing
string. Adding a language is one `po/<lang>/exponential-app-kde.po`.

## Deviations from the spec

None for the screens the parity matrix (spec 17, column Linux) marks M or S. Notes:

- Not in this app for 1.0 (marked L for Linux): E5 Locations, E6 Translations, E7 Versions and diff, edit locks,
  A2 Approvals (the dashboard tile opens them on the website), A4 Users, extended field editors (shown read-only
  with "Edit on the website"), server bookmark sync, search suggestions and facets.
- Shared message keys (`l10n/*.arb`) do not exist yet; the app uses KDE's gettext catalogs with the same wording.
- Share uses "Copy link" and "Send by email" (no share sheet on the Linux desktop).
- Images of a saved page are kept in the offline store; images seen elsewhere count against the same limit.
