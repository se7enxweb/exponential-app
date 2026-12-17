# Exponential for Haiku

The Exponential App as a native [Haiku](https://www.haiku-os.org) application: C++ on Haiku's own kits (Interface,
Layout API, Locale, Network, Storage, Translation), built to the shared [product specification](../../docs/spec.md).
It reads, edits and administers any Exponential 6.0.15+ site through the kernel's contract: the content REST API
through the generated client [exponentialcms-client-haiku](https://github.com/se7enxweb/exponentialcms-client-haiku)
(v0.0.1, Network Kit `BHttpSession` and `BJson`), the GraphQL documents of [contract/graphql](../../contract/graphql)
for writes, and the feature-set operations for admin data.

| | |
|---|---|
| Application signature | `application/x-vnd.earth.exponential.app.haiku` (`haiku.signature` in the configuration) |
| Executable | `Exponential` (Deskbar: Applications) |
| Package | `exponential_app` (`.hpkg` built in CI; HaikuPorts recipe in [haikuports/](haikuports/haiku-apps/exponential_app/), not submitted) |
| Deep links | `earth.exponential.app.haiku:/<route>` (spec 3.3), and bookmark files opened from Tracker |
| Release tag | `haiku-v<version>` ([haiku-release.yml](../../.github/workflows/haiku-release.yml)); `v*` stays the Flutter app |
| License | GPL-2.0-or-later |

## What it does

- **Reader** (R1–R5): Home (the site's root with its hero image and the items below it), the content tree as a
  `BOutlineListView` beside the page (children load when a node opens), content rendered natively in a stylable
  `BTextView` (headings, paragraphs, bold/italic/underline/strike, links, bulleted and numbered lists with nesting,
  quotes, code, tables as rows, figures and captions, every field of the answer in the order the server sent it,
  gap G14), images as a hero and a gallery window (previous/next, arrow keys, fit or actual size, alternative text),
  search as you type (300 ms, two characters, type filter when the class list is readable, recent searches),
  bookmarks and "Save offline" (the page, its images and its first 50 children).
- **Offline** (spec 8): every answer is stored with its ETag and shown at once, then revalidated with
  `If-None-Match` (304 reuses it); "Updated …" after five minutes; "Offline – showing saved content" when the site
  does not answer; offline search over stored names and text; a 50 MB–2 GB limit with least-recently-used eviction;
  pinned pages are never evicted; signing out deletes what was read with the token.
- **Sites** (spec 7): the configured sites plus your own; adding one checks `/api/content/v1/version` through the
  generated client and tells unreachable, not Exponential, API off and too old apart. Order, default, remove.
- **Sign-in** (spec 6): a personal API key (`expk_…`) now; OAuth 2 with PKCE S256 in WebPositive (the site's own
  login page, never an embedded view) back to the loopback redirect `http://127.0.0.1:47913/oauth/callback`, per
  site once that site has registered the redirect for its public client (gap G2 e/f). Tokens and keys live only in
  Haiku's key store (`BKeyStore`, keyring "Exponential"); refreshed 60 s before expiry and once after a 401.
- **Editor** (E1–E4): My drafts (local, gap G3) with offline saves queued and sent when the site answers again;
  Create (the type list filtered by `access.capabilities` when the site offers it); Edit with native controls for
  the Core datatypes of spec 9 that are plain values (text line, text, integer, decimal with either separator,
  checkbox, date, date and time, time, email, URL with link text, keywords, selection names, relation ids), required
  markers, validation at the field, autosave every 5 s, Save draft (Alt+S), Publish (Alt+Enter) with
  `expectedVersion` and the "Reload / Publish anyway" dialog, Discard; image upload (E4) from a file panel with
  alternative text (required unless decorative) into a chosen folder.
- **Admin** (A1, A3, A5, A6): dashboard lines for health, approvals waiting, unread notifications and cache (each
  only when its feature set is on, refreshed every 60 s); notifications (mark read, mark all read); cache status and
  purge of the whole site or named tags after a confirmation that names what is purged; system (kernel, schema
  hash, feature sets, languages, health checks) and a diagnostic summary to copy. A set that is off shows the
  setting that switches it on.
- **Settings and About** (S1, S2): sites, account, text size 85–200 %, high contrast, offline storage, "Help &
  documentation", About; About with build information, the Documentation section (doc.exponential.earth first, then
  the headless and OAuth guides, eZpedia, exponential.earth), Try it online (the hosted Flutter and web apps),
  copyright, the full license text, credits, support, extending, build your own and links.
- **doc.exponential.earth in three places**: About, Settings ("Help & documentation"), and the Help menu
  ("Exponential Documentation", F1).

## Haiku idioms

- **Colors**: the app keeps the colors the user set in Appearance (`ui_color()` for panels, documents, lists and
  controls) and uses the brand only as the accent for links and the primary link of About. The accent is the
  brand primary (its dark variant on dark documents) shifted in OKLCH lightness until it reaches 4.5:1 against the
  color it is drawn on (7:1 with High contrast) — the rule of spec 11, tested on the host.
- **Bookmarks** are files in `~/config/settings/Exponential/Bookmarks` of the type
  `application/x-vnd.earth.exponential.app-bookmark` with the attributes `EXP:name`, `EXP:site`, `EXP:url`,
  `EXP:content`, `EXP:location` and `EXP:added`: Tracker shows them as columns, `EXP:site` and `EXP:content` are
  indexed for queries, and double-clicking one opens it in the app.
- **Notifications** (`BNotification`) for publishing, uploads, offline saves and sign-in.
- **Catalogs** (Locale Kit): every string goes through `B_TRANSLATE`; English and German catalogs are built with
  `collectcatkeys`/`linkcatkeys`; German texts are in [locales/de.json](locales/de.json) (formal "Sie", the wording
  of `l10n/app_de.arb` where the same text exists). The language follows the Locale preferences.
- **Icon**: the Exponential mark as a vector icon (HVIF) written by [tool/hvif_icon.py](tool/hvif_icon.py) from the
  geometry of `design/brand/mark.svg`, in the brand color of the configuration.
- **Keyboard**: F1 documentation, F5 or Alt+R refresh, `/` search, Escape back, Alt+H home, Alt+F search,
  Alt+D saved, Alt+1/2/3 modes, Alt+S save draft, Alt+Enter publish.

## Build

On Haiku (R1/beta5 or later, `haiku_devel`, `cmake`, `ninja`):

```bash
cmake -S apps/haiku -B build -G Ninja && cmake --build build
python3 apps/haiku/tool/package.py --binary build/Exponential --pre build/Exponential.pre --hosttools /bin --out dist
```

Cross-compiled on Linux in Haiku's cross-compiler image (what CI does):

```bash
docker run --rm -v $PWD:/src -w /src ghcr.io/haiku/cross-compiler:x86_64-r1beta5 sh -c \
  'cmake -S apps/haiku -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=$PWD/apps/haiku/cmake/haiku-cross.cmake && cmake --build build'
```

Then the package with Haiku's host tools ([haiku-toolchains-ubuntu](https://github.com/haiku/haiku-toolchains-ubuntu)
`hosttools-hrev60523`): `python3 apps/haiku/tool/package.py --hosttools <dir> …` (resources with `rc`/`xres`,
catalogs, `package create`).

The generated client is the v0.0.1 source archive (checked by SHA-256) compiled into the app, or the installed
HaikuPorts package with `-DEXP_SYSTEM_CLIENT=ON` (what the recipe uses).

Core tests on any Linux host, no Haiku needed:

```bash
cmake -S apps/haiku -B build-host && cmake --build build-host && ctest --test-dir build-host
```

### White label

`config/app.config.json` (or `-DEXP_APP_CONFIG=`) sets the name, sites, support addresses, modes, features and
media aliases; `tool/package.py --config` uses the same file for the signature, the deep-link scheme and the icon's
color. The optional object `haiku` takes `signature`, `loopbackHost` and `loopbackPort`.

## Tests

[.github/workflows/haiku.yml](../../.github/workflows/haiku.yml) on GitHub-hosted runners:

- **Host** (Linux, with AddressSanitizer and UBSan), `ctest`: JSON with ordered keys and the recorded answers of
  `contract/fixtures`; the white-label configuration (repository file, defaults, overrides, unknown keys); SHA-256
  and PKCE with the RFC 7636 appendix B vector, the authorize URL, the callback with state check, token requests
  and answers, the loopback listener receiving a real redirect over a socket; every route of spec 3.3; the error
  mapping of spec 15; contrast of the token pairs and of the accent on light, dark and grey panels; a round trip per
  Core datatype; the rich text model of spec 10 (and `javascript:` links removed); the content screen built from the
  recorded recipe (field order, images, gap G11 value hidden); the offline store (ETag, LRU with pins, sign-out
  purge, offline search, restart); **the required S2 test**: About from the default configuration has the links to
  doc.exponential.earth, the Flutter web app and the web app, the documentation section first with
  doc.exponential.earth as its primary link, the three places of the documentation link and F1; feature sets, modes,
  adding a site, the GraphQL operations of `contract/graphql` and the upload's multipart body.
- **Catalogs**: every `B_TRANSLATE` string has a German text; in the package job the English catalog keys come from
  `collectcatkeys` and the German catalog is compiled with `linkcatkeys`.
- **Cross build**: the app compiles and links for Haiku x86_64 R1/beta5 against the system's kits.
- **Package**: the resources, the catalogs and the `.hpkg` are made with Haiku's own tools, and the package lists
  the app, the German catalog and the Deskbar entry. The `.hpkg` is an artifact of every run.

### What is not tested

Nothing in CI runs Haiku (no emulator), so these have **never been executed**:

- every window, view and control of `src/` (layout, drawing, the text runs of the content view, focus, menus,
  shortcuts, the file panel, the gallery) — they compile and link, nothing more;
- the Network Kit requests (`BHttpSession`, ETag revalidation over the network, binary image downloads), the
  key store (`BKeyStore`, and its permission prompt), WebPositive launching for sign-in, `BNotification`;
- the bookmark MIME type, its Tracker columns and indexes, deep links through the URL scheme;
- the vector icon as Haiku draws it (its bytes are checked, not its look), and the catalogs at run time;
- installing the `.hpkg` with `pkgman` and the HaikuPorts recipe (it is checked as shell only).

The core under those (`core/`) is the tested part. Try it on Haiku R1/beta5 x86_64 before a release.

## Deviations from the spec

- **Navigation** follows Haiku: a menu bar (application, Site, Go, Mode, Help), a toolbar with the mode buttons
  and the reader destinations, the tree beside the page; no bottom navigation or rail (spec 3.2 is for touch
  layouts).
- **Typography and colors**: the system fonts (`be_plain_font`, `be_bold_font`, `be_fixed_font`) scaled by the text
  size setting, and the system colors with the brand as accent, as spec 11 allows for platform-native apps.
- **Images in rich text** are shown as links into the gallery rather than inline in the text (a `BTextView` holds no
  pictures); the first image is the hero above the text.
- **Rich text, images, files, media and the extended datatypes are not edited natively**: they are shown read-only
  with "Edit on the website". Editing them natively is the next step for this app; it is never faked.
- **E5 Locations, E6 Translations, E7 Versions, A2 Approvals, A4 Users** open on the website from this app (spec
  17 lists them as L/S for the desktop native apps).
- **Preview** (E3) is not offered; publish and "Open in browser" are.
- **Sign-in** uses the loopback redirect only (no custom scheme handler for OAuth), per site, once the site has
  registered it; without it, a personal API key.
- **Accessibility**: Haiku has no screen reader API the app could feed; controls carry labels and the alternative
  text of images is their tool tip.
