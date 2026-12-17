# Exponential App: product specification

Status: **1.0 draft for all platform teams** (2026-12-16). Version of this document: `spec 0.1`.
Every platform app in this repository (`apps/flutter`, `apps/apple`, `apps/android`, `apps/web`, `apps/linux` ...)
builds to this document. A change to behavior goes here first, then into the apps.

Normative words: **must** (required for parity), **should** (expected unless the platform cannot), **may** (optional).

## Contents

1. [Product](#1-product)
2. [Modes and who sees them](#2-modes-and-who-sees-them)
3. [Navigation](#3-navigation)
4. [Screens](#4-screens)
5. [Data and API mapping](#5-data-and-api-mapping)
6. [Sign-in (OAuth 2 with PKCE)](#6-sign-in-oauth-2-with-pkce)
7. [Sites](#7-sites)
8. [Offline model](#8-offline-model)
9. [Field editors per datatype](#9-field-editors-per-datatype)
10. [Rich text rendering](#10-rich-text-rendering)
11. [Design system](#11-design-system)
12. [Accessibility](#12-accessibility)
13. [Localization](#13-localization)
14. [White-label configuration](#14-white-label-configuration)
15. [Errors, capability discovery and degradation](#15-errors-capability-discovery-and-degradation)
16. [Privacy and security](#16-privacy-and-security)
17. [Feature parity matrix](#17-feature-parity-matrix)
18. [API gaps](#18-api-gaps)
19. [Quality bar, tests and CI](#19-quality-bar-tests-and-ci)
20. [Releases and stores](#20-releases-and-stores)
21. [Repository layout](#21-repository-layout)

---

## 1. Product

**One app, three modes, any Exponential site.** The Exponential App reads, edits and administers content of any
installation of Exponential 6.0.15 or later that has its headless API switched on. It is free software
(GPL-2.0-or-later), carries the Exponential brand by default and can be rebranded by a single configuration file
(section 14) without code changes.

Principles:

- **A real product, not a demo.** Every screen works against a real installation with real permissions. Nothing is
  mocked in a release build. A feature the server does not offer is hidden or explained, never faked.
- **The server decides.** Rights come from the kernel's roles and policies; the app asks (`access.capabilities`,
  GraphQL answers that are `null` for unreadable content) and hides what the user may not do. It never assumes.
- **Contract first.** Reads use the core content REST contract (`/api/content/v1`, generated clients); writes and
  admin data use GraphQL mutations and feature-set operations (section 5). Nothing reads HTML pages of the site.
- **Fast and offline-tolerant.** Every list is cached; the app opens to the last known state in under a second
  and refreshes in the background (section 8).
- **Accessible and localized from day one** (sections 12, 13).

Minimum server: Exponential **6.0.15** (PKCE, `state`), GraphQL `Enabled=enabled` for the siteaccess the app uses.
Feature sets are optional; each one unlocks screens (section 15).

## 2. Modes and who sees them

| Mode | Who | Needs | Purpose |
|---|---|---|---|
| **Reader** | everybody, signed in or not | the content REST API (anonymous read) | browse the tree, read rich content, search, bookmark, share, read offline, several sites |
| **Editor** | signed-in users who may create or edit anything | OAuth token; GraphQL mutations | create and edit drafts with per-datatype field editors, upload images, publish, locations, translations, versions |
| **Admin** | signed-in users with admin-level policies | OAuth token; feature sets (`editorial`, `notifications`, `users`, `cache`, `health`, `analytics`) | approval queue, notifications, user lookup, cache clear, system health, stats |

- Modes are **not separate apps** and not a setting the user must find. The mode switcher (a segmented control in
  the app bar on wide screens, the bottom navigation on phones) shows only the modes the signed-in user can use.
- A mode is **available** when: Reader always; Editor when `access.check?functions=content/create,content/edit`
  answers one allowed function, or (without the `access` set) when the user is signed in and GraphQL mutations are
  on (`currentUser.anonymous == false`); Admin when `access.check?functions=setup/managecache,setup/system_info,user/read`
  answers at least one allowed, or when any admin feature set answers other than `403/404`.
- The last used mode per site is remembered. A deep link (section 3.3) may switch mode.

## 3. Navigation

### 3.1 Structure

```
App shell
├── Site switcher (top-left avatar/logo of the current site; long press = list of sites)
├── Mode switcher (Reader | Editor | Admin), only modes the user has
│
├── READER
│   ├── Home          R1  the site's root location: hero + children
│   ├── Browse        R2  tree navigation (location children), breadcrumb
│   │     └── Content R3  detail (rich text, images, media, relations), share, bookmark
│   ├── Search        R4  full-text search, class filters, facets when offered
│   ├── Saved         R5  bookmarks (local, plus server bookmarks set when signed in) + offline items
│   └── (Settings)    S1
│
├── EDITOR
│   ├── My drafts     E1  drafts of the user, newest first
│   ├── Create        E2  pick a parent location, then a class (only classes the user may create there)
│   ├── Edit          E3  field editors per datatype; save draft, preview, publish
│   ├── Media         E4  upload image(s) from camera/files into a chosen folder
│   ├── Locations     E5  locations of an object: add, move, hide/reveal, trash
│   ├── Translations  E6  languages of an object; translate into another
│   └── Versions      E7  version list, field diff, restore-as-draft, discard
│
├── ADMIN
│   ├── Dashboard     A1  health summary, unread notifications, waiting approvals, publishing stats
│   ├── Approvals     A2  editorial inbox: approve / reject / comment
│   ├── Notifications A3  list, mark read, dismiss, preferences
│   ├── Users         A4  search users and groups, profile card (read-only)
│   ├── Cache         A5  cache status, purge (whole site, subtree, tags)
│   └── System        A6  health/status details, version, schema hash, feature sets on
│
└── Settings          S1  sites, account, appearance, language, text size, offline storage, about/licenses
```

### 3.2 Layout by window size

| Width | Pattern |
|---|---|
| < 600 dp (compact) | bottom navigation (max 5 destinations of the current mode), full-screen push for details |
| 600–1023 dp (medium) | navigation rail + single pane; content detail may open as a second pane in landscape |
| ≥ 1024 dp (expanded, desktop, web) | navigation rail or sidebar + list/detail two-pane; the editor shows form and live preview side by side |

Back behavior follows the platform (Android back, iOS swipe, Escape on desktop/web). Every screen has a stable
route (section 3.3) so web and desktop support reload and browser history.

### 3.3 Routes and deep links

Routes are the same on every platform; web uses them as paths, mobile as `exponential://` links (scheme from the
white-label config) and verified https links when a site publishes them.

| Route | Screen |
|---|---|
| `/` | R1 Home of the current site |
| `/s/{siteId}` | switch to site, then R1 |
| `/browse` | R2 at the site's root location |
| `/browse/{locationId}` | R2 |
| `/content/{contentId}` | R3 (main location) |
| `/location/{locationId}` | R3 at that location |
| `/path/{urlAlias...}` | R3 resolved with `/resolve?path=` |
| `/search?q=&classes=` | R4 |
| `/saved` | R5 |
| `/edit/drafts` | E1 |
| `/edit/new?parent={locationId}&class={identifier}` | E2/E3 |
| `/edit/media` | E4 |
| `/edit/{contentId}/{version}?language=` | E3 on that version (a draft) |
| `/edit/{contentId}/current?language=` | E3 starting from the published version (a new draft on the first save) |
| `/edit/{contentId}/versions` | E7 |
| `/edit/{contentId}/locations` · `/edit/{contentId}/translations` | E5 · E6. A platform may show E5, E6 and E7 as tabs of one object screen. Then all three routes open that screen, and each selects its own tab. |
| `/admin` · `/admin/approvals` · `/admin/notifications` · `/admin/users` · `/admin/cache` · `/admin/system` | A1–A6 |
| `/settings` | S1 |
| `/signin` | the sign-in sheet of section 6 for the current site (over R1 when it is not open on another screen) |
| `/about` | S2 |
| `/add-site?url=<site>` | checks the site (section 7) and offers to add it. This is the link that Setup > App Connect of a site shows (extension `exp_app_connect`). |
| `/oauth/callback` | sign-in redirect target (section 6) |

**Share links** are the site's own public URL (`Content.url`, the absolute URL alias), never an app-only link, so a
shared link works for people without the app. The app registers to open those URLs when the platform allows it
(Android App Links / iOS Universal Links need the site to publish `assetlinks.json` / `apple-app-site-association`;
see gap G9).

## 4. Screens

Each screen lists: purpose, content, actions, empty/error states. IDs are used in the parity matrix and in tests.

### Reader

**R1 Home.** The site root (`/resolve?path=/` or `siteaccess.rootNodeId`). Large title (site name from the config or
the root content's name), optional hero image (first image field of the root), then its children as cards (image,
name, class name, published date). Pull to refresh. Empty: "Nothing published here yet."

**R2 Browse.** Children of a location, paginated (`limit 25`, infinite scroll), sortable by the location's own sort
(default), name, published. Breadcrumb from the location's `pathString` (or `navigation.breadcrumb`). Containers
show a chevron; leaves open R3. Each row: thumbnail (image alias `small` when available), name, class name,
modified date, hidden badge (editors only).

**R3 Content.** The content of a location: title, meta line (class, author/owner, published, languages),
then the fields in class order, each through its **renderer** (section 10): rich text, images (tap to zoom,
pinch, swipe through all images of the object), media (inline player), files (download/open), relations (cards
that open R3), links, dates, maps (static map + open-in-maps), tags (chips that run a search). Actions: Share,
Bookmark, Open in browser, Save offline, Language (when several), and for editors **Edit** (E3), **Versions** (E7),
**Locations** (E5). Children of a container are listed below the fields.

**R4 Search.** One field, results as you type (debounced 300 ms, minimum 2 characters), class filter chips from
`/classes`, sort by relevance/date. Uses `/search?q=` (core); with set `search` also `search.suggest` (suggestions)
and facets. Recent searches stored locally (max 20, clearable). Empty: "No results for “…”." Offline: searches the
local cache only and says so.

**R5 Saved.** Two segments: **Bookmarks** (local always; with set `bookmarks` and signed in, merged with server
bookmarks, server wins on conflict) and **Offline** (pinned items with their size, "Remove" and "Refresh all").

### Editor

**E1 My drafts.** Drafts of the user across the site. Source: `editorial.inbox` is not a draft list, so this list
comes from local knowledge (drafts the app created or opened) merged with `editorial.versions?status=draft` of
recently edited objects (gap G3 asks for a server-wide "my drafts" operation). Row: name, class, language, modified,
"another editor is working on it" badge from `editorial.editing`. Swipe: discard.

**E2 Create.** Step 1 parent: browse tree (R2 in picker mode) or recent parents. Step 2 class: classes allowed below
that parent (`access.capabilities` for the node lists creatable classes; without the set, `/classes` filtered by
`container` parent and server refusal handled). Step 3 language when the site has several. Then E3 on a new
in-memory draft; the server object is created on the first save (`createContent ... publish:false`).

**E3 Edit.** The form of the class contract: fields in class order grouped by category, each through its
**field editor** (section 9), required marker, description as help text, validation messages from the server
(`BAD_USER_INPUT` message mapped to the field). Toolbar: **Save draft** (`updateContent ... publish:false` /
`updateDraft` when `DraftEditing` is on), **Preview** (`createPreviewToken`, then the content rendered through R3's
renderers, plus "Open preview in browser" when the site has a preview URL), **Publish** (`publishDraft` with
`expectedVersion`; `CONFLICT` opens the merge dialog: "Someone published a newer version. Reload / Publish anyway"),
**Discard**. Autosave of the form to local storage every 5 s and on background; never lose typing. Edit lock:
with set `editorial`, `editorial.lock.acquire` on open, `release` on close; a lock held by another user shows a
read-only banner with the holder's name. Publish results: `PUBLISHED` (toast + open R3), `PENDING` ("Sent for
approval"), `CANCELLED` (explain), `DRAFT`.

**E4 Media.** Pick from camera, photo library or files (multiple), optional crop/rotate, alt text (required by
default, see section 12), name. Choose target folder (default from config `media.defaultParentLocationId` or the last
used). Upload with progress per file via `uploadImage` (multipart). Failed uploads stay in a retry queue. Used both
standalone and from an image field editor.

**E5 Locations.** The object's locations (`Content.locations`) with path, main marker, hidden state. Actions:
Add location (tree picker, `addLocation`), Move (`moveContent`), Hide/Reveal (`hideContent`/`revealContent`),
Trash location (`deleteContent(nodeId:)`, confirm), Section (`assignSection`, with set `objects`), States
(`setObjectStates`, with set `objects`). Each action shown only when the user may (section 15).

**E6 Translations.** Languages of the object vs `translations` of the installation. Translate: choose a target
language, open E3 prefilled with the main language (`translateContent ... publish:false`). Remove translation: gap G5.

**E7 Versions.** `editorial.versions` list (status chips, creator, date, languages). Tap: version detail; two
selected: field diff (`editorial.diff`, word-level highlighting for text, before/after for others). Actions on a
draft: open in E3, discard (`editorial.drafts.discard`); on an archived version: "Restore as new draft"
(`editorial.drafts.create?fromVersion=`). Schedule (set `editorial`): publish at / take down at.

### Admin

**A1 Dashboard.** Tiles (each hidden when its set is off): System health (`health.status` overall),
Waiting approvals (`editorial.inbox` `waitingForMe`), Unread notifications (`notifications.unreadCount`),
Published this week (`analytics.publishing`), Most read (`analytics.popular`), Cache (`cache.status`).
Each tile opens its screen. Pull to refresh; auto-refresh every 60 s while visible.

**A2 Approvals.** `editorial.inbox?role=approver`: items waiting for me first. Item detail: content preview of the
pending version (`content(id, version)`), diff to the published version (`editorial.diff`), messages. Actions:
Approve, Reject (both with optional comment), Comment.

**A3 Notifications.** `notifications.list` with filters (unread, type), mark read, mark all read, dismiss,
preferences (`notifications.preferences[.set]`, types from `notifications.types`). Badge counts in the shell.
Push notifications: gap G7 (no device registration on the server); until then, polling of `unreadCount` every
5 minutes in the foreground and a platform background fetch where allowed.

**A4 Users.** `users.list?q=` search, `users.groups` tree, `users.get` profile card (name, login, email only to users
whose policy allows it, groups, enabled, last login). Read-only: editing users and roles is not offered (gap G8).

**A5 Cache.** `cache.status` (what exists, sizes, last purge) and `cache.purge` with scopes: whole site, one
location's subtree (picker), cache tags. Confirmation dialog stating exactly what is purged.

**A6 System.** `health.status` checks (database, storage, search, queue ...) with state and message, `/version`
(API version, kernel version, schema hash), feature sets on (`/api/content/v1/operations`), siteaccess and languages
(GraphQL `siteaccess`). Copy-to-clipboard "diagnostic summary" (no secrets, no personal data).

### Settings

**S1 Settings.** Sites (add, remove, reorder, default), Account (signed in as, sign out, with set `account`: profile
and sessions), Appearance (system/light/dark, high contrast), Language (system/English/German/...), Text size
(follows the system; an in-app override from 85% to 200%), Offline (storage used, limit, clear), Data saver (no
images on cellular), About (version, build, licenses incl. all dependency licenses, source code link, privacy).

**S2 About** (required on every platform). Reachable from S1 ("About") and from the app menu. On macOS and other
desktops it is the standard About item of the application menu; on the web it is in the settings and the footer of
the navigation. Route `/about`. Every value comes from the generated **build-info file** (below) or from the
white-label configuration, never typed by hand. Sections, in this order:

1. **Program**: the app icon, the program name (`app.name`), and the line "Built on the Exponential App" (this
   credit stays in every white-label build).
2. **Version**: version number (SemVer, `0.1.0`); branch version (the release line `0.1`, the git branch and the
   short commit, `0.1 · main · a1b2c3d`); release version (the tag `v0.1.0`, or "Development build" when untagged);
   release date (the tag's date, or the build date for an untagged build). A "Copy" action copies these lines.
3. **Documentation**, directly under the version block and above everything else (owner, 2026-12-16: required). In
   this order, each a visible link (label and address):
   1. **"doc.exponential.earth — Documentation"** → `support.docsUrl` (default https://doc.exponential.earth). It
      is the most prominent link of the screen: first, and styled as the primary action of the section.
   2. "Headless contract guide" → `support.headlessGuideUrl` (default
      https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md).
   3. "OAuth for apps guide" → `support.oauthGuideUrl` (default
      https://doc.exponential.earth/exphelp/viewer/headless/authentication.md, the sign-in guide of the headless API on
      doc.exponential.earth). Switch the default to https://doc.exponential.earth/exphelp/viewer/headless/oauth-for-apps.md
      once the kernel guide `doc/eng-us/headless/oauth-for-apps.md` (gap G2) is published on doc.exponential.earth.
   4. "eZpedia" → `support.wikiUrl` (default https://ezpedia.exponential.earth).
   5. "exponential.earth" → `support.websiteUrl` (default https://exponential.earth).
4. **Try it online** ("Online ausprobieren"): "Flutter web app" → `support.flutterWebUrl` (default
   https://se7enxweb.github.io/exponential-app/), "Web app" → `support.webAppUrl` (default
   https://se7enxweb.github.io/exponential-app/web/), and "About the web app" → `support.webAppAboutUrl` (default
   https://se7enxweb.github.io/exponential-app/web/about).
5. **Copyright**: `Copyright (C) <startYear> - <buildYear> <holder> and contributors`. The defaults match the
   kernel's line, `Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors`. The holder and the
   start year come from `app.copyrightHolder` and `app.copyrightStartYear`.
6. **License**: "GNU General Public License v2.0 or later (GPL-2.0-or-later)". The full text is bundled and shown
   in the app, never only as a link.
7. **Credits**: 7x; the contributors (generated from the repository history at build time); the Exponential
   community; "Open-source components", the generated third-party license list of the platform (Flutter:
   `LicenseRegistry`; Apple: the acknowledgements generated from the package resolution).
8. **Support**: where to get help. The forum at https://share.exponential.earth, eZpedia at
   https://ezpedia.exponential.earth, issues at https://github.com/se7enxweb/exponential-app/issues, and commercial
   support by 7x at https://se7enx.com. The links come from `support.*` of the configuration.
9. **Extending**: the white-label configuration (`config/app.config.json`), adding a field editor (spec 9, the
   datatype → editor table of the platform), and the client libraries (`exponentialcms_client` for Dart, the Swift,
   Kotlin and TypeScript clients).
10. **Build your own**: clone the repository, edit the configuration, run `python3 apps/flutter/tool/rebrand.py`,
   then the build commands of the platform README, and the store checklist `store/OWNER-CHECKLIST.md`.
11. **Links**: https://exponential.earth and https://doc.exponential.earth (`support.websiteUrl`, `support.docsUrl`).

Accessibility: every section has a heading, and links are announced as links. The version block reads as one
sentence. EN and DE: the headings "Documentation" / "Dokumentation" and "Try it online" / "Online ausprobieren".

**doc.exponential.earth in three places** (required on every platform). The documentation (`support.docsUrl`) is
reachable from:
1. the Documentation section of S2 (above);
2. Settings (S1) → "Help & documentation" ("Hilfe & Dokumentation"), a row that opens it;
3. the app's Help or overflow menu: on macOS the Help menu item "Exponential Documentation" (with the white-label
   name), on Windows and Linux the desktop menu or app-bar overflow, and on phones and the web the overflow menu of
   the main app bar.

**Required test** (every platform, parity matrix M): an automated test renders S2 with the default configuration
and asserts that it shows a link to `https://doc.exponential.earth`, to `https://se7enxweb.github.io/exponential-app/`
and to `https://se7enxweb.github.io/exponential-app/web/`. A white-label configuration may override every
`support.*` address. The defaults stay as listed, and the "Built on the Exponential App" credit stays.

**Build-info file** (`build_info.json`, generated by `tool/build_info.py` in CI before every build, and committed
only as the output of a development run):

```json
{
  "version": "0.1.0",
  "line": "0.1",
  "branch": "main",
  "commit": "a1b2c3d",
  "tag": "v0.1.0",
  "released": "2026-12-16",
  "buildDate": "2026-12-16T15:04:05Z",
  "contributors": ["7x"]
}
```

`tag` is null for an untagged build, and `released` is then the build date. Platforms that cannot read JSON
assets generate their own constants from the same script.

## 5. Data and API mapping

### 5.1 Transports

| Layer | Address | Used for | Client |
|---|---|---|---|
| Core REST contract | `{site}/api/content/v1` (OpenAPI at `/api/openapi.json`) | all reads of Reader; class contract for the editor | generated clients: `exponentialcms_client` (Dart), `exponentialcms-client-swift`, Kotlin/TS equivalents |
| GraphQL | `{site}/api/graphql` | every write (mutations), uploads (multipart), preview tokens, `currentUser`, `siteaccess`, `translations` | a thin hand-written GraphQL helper per platform (query strings in `contract/graphql/*.graphql`, shared) |
| Feature sets | `{site}/api/content/v1/<set>/...` (REST) or the same operations as GraphQL root fields | editorial, notifications, users, cache, health, analytics, access, bookmarks, search extras, objects | plain HTTP + JSON (not in the core client yet, gap G1) |
| OAuth | `{site}/oauth/authorize`, `{site}/api/auth/v1/oauth/token` | sign-in and refresh | platform auth library (AppAuth, ASWebAuthenticationSession, flutter_web_auth_2) |

The siteaccess is chosen by the site's base URL (host/path). The app may send `X-Siteaccess` when a site entry names
one (section 7).

### 5.2 Screen → operation map

| Screen | Read | Write |
|---|---|---|
| R1 | `GET /resolve?path=/` → `Content` + `Location`; `GET /locations/{id}/children` | – |
| R2 | `GET /locations/{id}`, `GET /locations/{id}/children?limit&offset&sort` ; breadcrumb from `pathString` or `navigation.breadcrumb` | – |
| R3 | `GET /locations/{id}` or `GET /content/{id}`; `GET /classes/{identifier}` (field order, names); images via `Image.variations`; `media.image` for extra aliases | bookmarks: `bookmarks.add/remove` (set) |
| R4 | `GET /search?q=&classes=&limit&offset`; `search.suggest` (set) | – |
| R5 | local store; `bookmarks.list`, `bookmarks.folders` (set) | `bookmarks.add/remove` |
| E1 | local drafts index + `editorial.versions?status=draft`, `editorial.editing` | `discardDraft` / `editorial.drafts.discard` |
| E2 | `GET /classes`, `access.capabilities?nodeIds=` | – |
| E3 | `content(id, version)` (GraphQL), `GET /classes/{identifier}`; `editorial.drafts.form` (set, for options/state); `editorial.lock.*` | `createContent`, `updateContent`, `updateDraft`, `publishDraft`, `discardDraft`, `createPreviewToken`, `editorial.schedule.set` |
| E4 | – | `uploadImage` (multipart), `uploadFromUrl` |
| E5 | `Content.locations` (GraphQL) | `addLocation`, `moveContent`, `hideContent`, `revealContent`, `deleteContent`, `assignSection`, `setObjectStates`, `restoreContent` |
| E6 | `translations`, `Content.languages` | `translateContent` |
| E7 | `editorial.versions`, `editorial.version`, `editorial.diff`, `editorial.schedule` | `editorial.drafts.create`, `editorial.drafts.discard`, `editorial.schedule.set` |
| A1 | `health.status`, `editorial.inbox`, `notifications.unreadCount`, `analytics.publishing`, `analytics.popular`, `cache.status` | – |
| A2 | `editorial.inbox`, `content(id, version)`, `editorial.diff`, `collaboration.item` | `editorial.approval.approve/reject/comment` |
| A3 | `notifications.list/get/types/preferences/unreadCount` | `notifications.markRead/markAllRead/dismiss/preferences.set` |
| A4 | `users.list`, `users.groups`, `users.get` | – |
| A5 | `cache.status` | `cache.purge` |
| A6 | `health.status`, `health.ready`, `GET /version`, `GET /api/content/v1/operations`, GraphQL `siteaccess` | – |
| S1 | `account.me`, `account.profile.get`, `account.sessions.list` (set); GraphQL `currentUser` | `account.profile.update`, `account.sessions.revoke` |

All feature-set REST paths are below `/api/content/v1/<set>/`; the exact paths and inputs are in the kernel
documentation `doc/eng-us/headless/<set>.md` and in the site's own `/api/openapi.json` (the switched-on sets are
included there). Shared GraphQL documents for the writes live in `contract/graphql/` of this repository so every
platform sends identical queries (and they can later be persisted server-side, `exp:graphql:persist`).

### 5.3 Model the apps share

Platform code keeps these value types (names are normative so logs and tests line up):

`Site{id, name, baseUrl, siteaccess?, logoUrl?, color?, auth?}`, `Session{siteId, accessToken, refreshToken,
expiresAt, user}`, `ContentRef{contentId, locationId?, name, classIdentifier}`, `ContentItem` (the core `Content`),
`DraftRef{contentId, version, language, classIdentifier, name, modified, localOnly}`, `Bookmark{siteId, contentId,
locationId, name, addedAt, serverId?}`, `OfflineEntry{siteId, key, bytes, fetchedAt, pinned}`.

## 6. Sign-in (OAuth 2 with PKCE)

The app is a **public client**: it holds no secret and must use PKCE S256 (`RequirePkceForPublicClients`, default on).

```
1. app: verifier = 64 random chars of [A-Za-z0-9-._~]; challenge = BASE64URL(SHA256(verifier)) w/o padding;
        state = 32 random bytes base64url
2. open system browser (never an embedded web view):
   GET {site}/oauth/authorize?response_type=code&client_id={clientId}&redirect_uri={redirect}
       &state={state}&code_challenge={challenge}&code_challenge_method=S256
   -> user signs in on the site's own login page (2FA happens there), consents (policy oauth/authorize)
   -> 302 {redirect}?code=...&state=...      (app checks state; mismatch = abort)
3. POST {site}/api/auth/v1/oauth/token  (application/x-www-form-urlencoded)
        grant_type=authorization_code&client_id&code&redirect_uri&code_verifier
   -> {"access_token","refresh_token","expires_in":3600}
4. every API call: Authorization: Bearer {access_token}
5. refresh 60 s before expiry, or once after a 401 expired_token:
   POST .../oauth/token grant_type=refresh_token&refresh_token&client_id
   a failed refresh -> signed out for that site (Reader keeps working anonymously)
```

- **Redirect URI**: native apps use the custom scheme of the white-label config, `{scheme}:/oauth/callback`
  (default `earth.exponential.app:/oauth/callback`); desktop may use a loopback `http://127.0.0.1:{port}/oauth/callback`
  when the site registers it; web uses `{webOrigin}/oauth/callback`.
- **client_id**: from the site entry (config or added by the user), default `exponential-app`. Each installation
  must register the public client once (gap G2: no discovery, and the admin UI creates only confidential clients).
- **Storage**: tokens only in the platform secure store (Keychain, Android Keystore/EncryptedSharedPreferences,
  Windows Credential Locker/DPAPI, libsecret, web: memory + refresh token in `sessionStorage` only when the user
  chose "keep me signed in", never `localStorage`). Never logged.
- **API keys** (`expk_...`) may be entered in Settings for a site as an advanced option ("Personal API key") for
  servers without OAuth; they are stored like tokens. Never ship a key in a build.
- **Sign-out**: delete tokens locally; with set `account`, `account.sessions.revoke` for the current session.

## 7. Sites

- The app holds a list of sites. A site entry: `id` (slug), `name`, `baseUrl` (`https://` only; `http://` only in
  debug builds), optional `siteaccess`, optional `oauth.clientId`, optional brand overrides (logo, color).
- **Adding a site**: the user enters a URL; the app checks `GET {url}/api/content/v1/version` (must answer JSON with
  `api`), then shows the name (root content name or host) for confirmation. Failure messages distinguish: not
  reachable, not Exponential, API switched off (404 `DISABLED`), too old (no `/version`).
- The white-label config may **lock** the site list (`sites.allowUserSites: false`) for single-site branded apps.
- Each site has its own session, cache, bookmarks and offline storage; switching sites never mixes data.

## 8. Offline model

- **Cache everything read** (HTTP-level): responses of the core REST API stored with `ETag`; on next request send
  `If-None-Match`; `304` reuses the stored body. Key: `site + method + path + query + userId`.
- **Stale-while-revalidate**: screens render the cached answer immediately, then refresh; a subtle "Updated …"
  stamp shows the age when older than 5 minutes; offline shows an "Offline – showing saved content" banner.
- **Storage limits**: default 200 MB per device (configurable 50 MB–2 GB in S1), LRU eviction of unpinned entries;
  images cached separately (default 150 MB within the limit).
- **Save offline (pin)**: R3 "Save offline" stores the content, its images (alias `large` or the configured
  alias), and its direct relations' summaries; a container's pin stores the first 50 children summaries.
  Pinned entries are never evicted and refresh when online (manual "Refresh all", and on app start, Wi-Fi only by
  default).
- **Writes are online-first**: an edit form is autosaved locally (section E3); Save/Publish need a connection.
  When offline, Save queues a **pending save** (shown in E1 with a cloud-off badge) that is sent in order when
  online; Publish is never queued (the user must confirm online). Conflicts (`CONFLICT`, newer published version)
  open the merge dialog.
- **Uploads** are queued and resumed (retry with backoff 5 s, 30 s, 2 min, 10 min; then manual).
- **Search offline** searches the names and text of cached items locally.
- **Sign-out** deletes that site's private cache (anything fetched with a token); anonymous cache may stay.

## 9. Field editors per datatype

The editor form is built from the class contract (`GET /classes/{identifier}`: `fields[]` with `identifier`, `name`,
`description`, `datatype`, `required`, `translatable`, `options`). Values are written as `FieldInput` (GraphQL) in
the datatype's string format. Every platform must implement the **Core** set; **Extended** should be implemented;
anything else falls back to the **Generic** editor.

| Datatype | Editor | Value written | Set |
|---|---|---|---|
| `ezstring` | single-line text, max length from settings | text | Core |
| `eztext` | multi-line text | text | Core |
| `ezxmltext` / rich text | rich text editor: paragraphs, H2–H4, bold, italic, link, bulleted/numbered list, quote; paste cleans HTML | `format: HTML` (simple HTML subset) | Core |
| `ezinteger` | number field with min/max | `"42"` | Core |
| `ezfloat` | decimal field (locale-aware input, written with `.`) | `"3.5"` | Core |
| `ezboolean` | switch | `"1"` / `"0"` | Core |
| `ezdate` | date picker | Unix timestamp | Core |
| `ezdatetime` | date + time picker (device time zone, shown) | Unix timestamp | Core |
| `eztime` | time picker | `"13:45"` or `"13:45:00"` | Core |
| `ezemail` | email keyboard, validation | text | Core |
| `ezurl` | URL + optional label | `"url|label"` | Core |
| `ezimage` | image picker (camera/library/files), preview, alt text, remove | `upload`, with `value` = the alternative text | Core |
| `ezbinaryfile` | file picker, name/size shown | `upload` | Core |
| `ezselection` | single or multi choice from `options` | the option **names**, `\|` separated: `"Red\|Blue"` | Core |
| `ezobjectrelation` | content picker (tree + search) | object id | Core |
| `ezobjectrelationlist` | content picker, multiple, reorderable | `"57-58-59"` | Core |
| `ezkeyword` | chip input | `"a, b, c"` | Core |
| `ezmedia` | media file picker | `upload` | Extended |
| `ezcountry` | searchable country list | codes, comma separated: `"NO,DE"` | Extended |
| `ezauthor` | list of name + email rows | `"<name>\|<email>\|<id>"` per author, joined by `&` | Extended |
| `ezgmaplocation` | map pin + address | `"1\|#<latitude>\|#<longitude>\|#<address>"` | Extended |
| `eztags` | tag picker (GraphQL `tags`) | tag ids/keywords per datatype format | Extended |
| `ezprice` / `ezmultiprice` | amount + VAT | `"<price>\|<VAT type id>\|<1 incl., 0 excl.>"` | Extended |
| `ezmatrix` | grid editor with column headers | rows joined by `&`, cells by `\|` | Extended |
| `ezisbn` | ISBN with checksum validation | text | Extended |
| anything else | **Generic**: read-only display of the stored string + "Edit on the website" link (opens the admin edit URL) | – | Generic |

Hidden datatypes (`ezuser`, `ezpassword`, `HiddenDatatypeList[]`) never appear. Exact string formats:
kernel `doc/eng-us/headless/datatypes.md`, "Writing fields"; every platform's tests include one round trip per
Core datatype against the shared fixtures in `contract/fixtures/`.

## 10. Rich text rendering

Rich text arrives as `RichText{html, text, xml?}` in the core contract. Apps render the **html** form with a
native renderer (not a web view) supporting: `p, h1–h6, strong/b, em/i, u, s, a, ul, ol, li, blockquote, pre,
code, table (horizontal scroll), img (lazy, alt), figure/figcaption, hr, br`, embedded content (`<a>` to another
object opens R3 inside the app when the link resolves on the same site). Unknown tags render their text.
Links: same-site → in app; other → system browser (in-app browser tab on mobile). Text scales with dynamic type.

## 11. Design system

Source of truth: [`design/tokens.json`](../design/tokens.json) (W3C design-tokens format). Every platform
generates its theme from it; a white-label config overrides the brand group only.

- **Color**: brand primary (default Exponential orange `#F15A28`, the color of the mark), secondary (`#1F5FD6`), neutrals from a 13-step
  gray ramp, semantic success/warning/danger/info, surfaces for light and dark, all pairs ≥ 4.5:1 contrast for text
  (≥ 3:1 for large text and UI glyphs). Brand colors are adjusted at runtime to meet contrast when a white-label
  color does not (tone shift in HCT/OKLCH, the same algorithm on all platforms: lighten/darken until 4.5:1).
- **Typography**: system font stack by default (SF Pro, Roboto, Segoe UI Variable, Inter on Linux/web via
  bundled Inter); scale `display 34/41, title1 28/34, title2 22/28, title3 20/25, headline 17/22 semibold,
  body 17/24 (reading: 18/28 serif-optional), callout 16/21, subhead 15/20, footnote 13/18, caption 12/16`.
  All sizes scale with the user's text size.
- **Platform-native apps** may use their platform's type ramp, such as the Fluent ramp on Windows or Dynamic Type
  styles on Apple platforms, and its navigation patterns, such as WinUI `LeftMinimal` below 641 px, instead of the
  sizes above. They must keep the token colors, the contrast rule, the touch-target minimums and text scaling to 200 %.
  They list what they use under "Deviations from the spec" in their README (approved for the WinUI app, 2026-12-16).
- **Spacing**: 4-point grid: `2, 4, 8, 12, 16, 20, 24, 32, 40, 48, 64`. Reading column max 720 px.
- **Radius**: `sm 6, md 10, lg 16, full`. **Elevation**: 0–3, expressed as tonal surface + shadow in light, tonal only in dark.
- **Motion**: 150 ms (micro), 250 ms (screen), standard easing; all motion respects "reduce motion".
- **Icons**: one open set everywhere: **Lucide** (ISC license) at 24 px, 1.75 stroke; mapping of the app's
  semantic icon names (`home, browse, search, saved, edit, drafts, create, media, location, translate, versions,
  dashboard, approvals, notifications, users, cache, system, settings, share, bookmark, bookmarked, offline, download,
  publish, discard, preview, hide, lock, warning, error, success, info, site, signin, signout, openExternal, chevron,
  close, back, themeLight, themeDark, themeSystem`) to Lucide glyphs in `design/icons.json`.
  Platforms may use the native equivalent (SF Symbols) when the mapping lists one.
- **Brand masters** in `design/brand/`. They are the real Exponential mark (two squares, the front one in the orange
  brand `#F15A28`), not a placeholder:
  - `mark.svg` is for light backgrounds, transparent. `mark-dark.svg` is for dark backgrounds, transparent, with light outlines.
  - `app-icon.svg` is the mark on white, the launcher and store icon. `app-icon-dark.svg` is the mark on `#0E1116`.
  - `logo.svg` and `logo-dark.svg` are the mark with the word "Exponential".
  - PNG sizes are in `design/brand/png/`: `mark-<size>.png`, `mark-dark-<size>.png`, `app-icon-<size>.png` and
    `app-icon-dark-<size>.png` for 16, 32, 48, 64, 128, 180, 192, 256, 512 and 1024. `tool/brand_png.sh` renders them
    from the SVGs.
  White-label replaces the whole folder.

## 12. Accessibility

Must, on every platform, verified per release (section 19):

- Every control has an accessible name and role; images use the content's alt text (image field `alternativeText`),
  decorative images are hidden from assistive technology; **E4 requires alt text** before upload unless the
  user ticks "decorative" (config may relax this).
- Screen readers: VoiceOver, TalkBack, Narrator, Orca, NVDA/JAWS (web). Logical focus order; headings marked;
  live regions for toasts, upload progress and errors.
- Dynamic type / text scaling to 200% without loss of content or function; no fixed-height text containers.
- Contrast ≥ 4.5:1 text, 3:1 UI; a high-contrast option; never color alone for state (icons/labels too).
- Touch targets ≥ 44×44 pt (iOS) / 48×48 dp (Android, others).
- Full keyboard operation on desktop/web, visible focus ring, shortcuts: `/` search, `Ctrl/Cmd+S` save draft,
  `Ctrl/Cmd+Enter` publish, `Esc` back/close.
- Reduce motion and reduce transparency honored.

## 13. Localization

- Ships **English (en)** and **German (de)**; every string comes from a catalog; no concatenated sentences;
  ICU plurals and placeholders. Shared message keys in `l10n/` (`app_en.arb`, `app_de.arb`, ICU format,
  key names `screen_element_meaning`), converted per platform (ARB for Flutter, `.xcstrings`, `strings.xml`, JSON).
- Adding a language = adding one file; RTL layouts must work (mirrored icons where directional).
- Dates, numbers, file sizes formatted by the user's locale. Content language is separate from UI language:
  the app requests content in the user's preferred languages that the site offers (`siteaccess.languages`).
- German uses the formal "Sie".

## 14. White-label configuration

One file decides brand and defaults: `config/app.config.json` (JSON; YAML accepted by build tools and converted).
Built into the app at build time; the web build also reads `/app.config.json` at start so one web bundle can be
rebranded by replacing a file. Schema: [`config/app.config.schema.json`](../config/app.config.schema.json).

```json
{
  "$schema": "./app.config.schema.json",
  "app": {
    "name": "Exponential",
    "shortName": "Exponential",
    "bundleId": "earth.exponential.app",
    "urlScheme": "earth.exponential.app",
    "webOrigin": "https://app.exponential.earth",
    "supportUrl": "https://exponential.earth/support",
    "privacyUrl": "https://github.com/se7enxweb/exponential-app/blob/main/docs/privacy.md",
    "sourceUrl": "https://github.com/se7enxweb/exponential-app",
    "copyrightHolder": "Exponential Foundation and 7x",
    "copyrightStartYear": 1998
  },
  "support": {
    "forumUrl": "https://share.exponential.earth",
    "wikiUrl": "https://ezpedia.exponential.earth",
    "issuesUrl": "https://github.com/se7enxweb/exponential-app/issues",
    "commercialUrl": "https://se7enx.com",
    "websiteUrl": "https://exponential.earth",
    "docsUrl": "https://doc.exponential.earth",
    "headlessGuideUrl": "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md",
    "oauthGuideUrl": "https://doc.exponential.earth/exphelp/viewer/headless/authentication.md",
    "flutterWebUrl": "https://se7enxweb.github.io/exponential-app/",
    "webAppUrl": "https://se7enxweb.github.io/exponential-app/web/",
    "webAppAboutUrl": "https://se7enxweb.github.io/exponential-app/web/about"
  },
  "brand": {
    "primary": "#F15A28",
    "secondary": "#1F5FD6",
    "logo": "assets/brand/logo.svg",
    "logoDark": "assets/brand/logo-dark.svg",
    "appIcon": "assets/brand/app-icon.png",
    "fontFamily": null
  },
  "sites": {
    "default": "demo",
    "allowUserSites": true,
    "list": [
      { "id": "demo", "name": "Exponential Demo", "baseUrl": "https://demo.exponential.earth",
        "siteaccess": null, "oauth": { "clientId": "exponential-app" } }
    ]
  },
  "modes": { "reader": true, "editor": true, "admin": true },
  "features": { "offline": true, "bookmarks": true, "share": true, "requireAltText": true },
  "media": { "defaultParentLocationId": null, "imageAlias": "large", "thumbnailAlias": "small" },
  "locales": ["en", "de"],
  "defaultLocale": "en"
}
```

The optional object `apple` names the separate native Apple app (SwiftUI, its own App Store record):
`{"nativeBundleId": null, "nativeUrlScheme": null}`. When it is absent or a value is null, the defaults are
`app.bundleId + ".native"` and `app.urlScheme + ".native"`. The default native app is therefore
`earth.exponential.app.native`, with store name "Exponential Native" and subtitle "Built for iPhone, iPad and Mac" /
"Für iPhone, iPad und Mac". Its deep links use the native scheme, so the two apps never claim the same links. Sign-in
still uses the shared redirect `{urlScheme}:/oauth/callback` and the same OAuth client. ASWebAuthenticationSession
receives the redirect itself, so the native app does not register that scheme.

The optional object `windows` names the separate native Windows app (WinUI 3, its own Partner Center product):
`{"identity": null, "displayName": null, "deepLinkScheme": null, "oauthRedirect": "scheme", "loopbackHost": "127.0.0.1",
"loopbackPort": 47913}`. Defaults for null or missing values: `app.bundleId + ".windows"`, `app.name + " for Windows"` and
`app.urlScheme + ".windows"`. `oauthRedirect` is `scheme` (the shared `{urlScheme}:/oauth/callback`) or `loopback`
(`http://<loopbackHost>:<loopbackPort>/oauth/callback`).

The optional object `android` names the separate native Android app (Kotlin and Jetpack Compose, its own Google Play
listing): `{"applicationId": null, "deepLinkScheme": null, "displayName": null}`. Defaults for null or missing values:
`app.bundleId + ".android"`, `app.urlScheme + ".android"` and `app.name + " for Android"`. The default native app is
therefore `earth.exponential.app.android`, listed as "Exponential for Android" / "Exponential für Android". Its deep links use
its own scheme, so it never claims the Flutter app's links. Sign-in uses the shared redirect `{urlScheme}:/oauth/callback`
and the same OAuth client. The app also declares the verified https redirect `{webOrigin}/android/oauth/callback` for the
time a site or the web origin publishes `assetlinks.json` (gaps G2, G9).

The optional object `haiku` names the native Haiku app: `{"signature": null, "loopbackHost": "127.0.0.1", "loopbackPort":
47913}`. Defaults for null or missing values: the application signature `application/x-vnd.` + `app.bundleId` + `.haiku`,
the deep-link scheme `app.urlScheme + ".haiku"`, and the loopback redirect `http://127.0.0.1:47913/oauth/callback`, which the
Haiku app uses for the sign-in in WebPositive once a site has registered it (gap G2 e/f).

Rules: unknown keys are ignored with a warning; missing keys take the defaults above; `modes.*: false` removes a
mode completely (for a reader-only branded app); the build fails when `brand.primary` cannot be made accessible.

## 15. Errors, capability discovery and degradation

- On site switch and every 30 minutes: `GET /version` (schema hash, kernel version), `GET /api/content/v1/operations`
  (which feature sets are on; 404 = none), GraphQL `{ currentUser { id login name anonymous } siteaccess { name languages rootNodeId } }`.
- A screen whose operations are missing is **hidden** (Admin tiles, E7) or **shows an explanation card** naming the
  setting the site administrator would switch on (`EnabledSetList[]=editorial`), never a broken screen.
- Error mapping (all platforms, same wording keys): network → retry banner; `401 invalid_token/expired_token` →
  refresh once then sign in again; `403`/`FORBIDDEN` → "You don't have permission"; `404`/`NOT_FOUND` →
  "Not found or not visible to you"; `429`/`RATE_LIMITED` → wait `Retry-After`, show countdown; `BAD_USER_INPUT` →
  message at the field; `CONFLICT` → merge dialog; `DISABLED` → feature off on this site; `5xx`/`INTERNAL` →
  "The site had a problem" + request id (`X-Request-Id`) to copy.
- Mutations are never retried automatically (not idempotent). New content gets `remoteId: "app-{uuid}"` so a manual
  retry after a lost answer is refused instead of duplicated.

## 16. Privacy and security

- No analytics, no tracking, no third-party SDKs that phone home. Crash reports only if the user opts in, and
  only to a crash endpoint named in the config (none by default).
- Only `https`; certificate validation always on; no custom trust in release builds.
- Tokens and keys only in secure storage; never in logs, screenshots of the app switcher (sensitive screens
  blurred on iOS/Android), URLs or crash reports.
- Personal data shown in A4 comes only from what the server returns for the user's rights; it is not cached
  offline.
- Store privacy labels: "Data not collected" (section 20).

## 17. Feature parity matrix

Legend: **M** must for 1.0, **S** should for 1.0, **L** later, **–** not applicable. Columns are the platform
apps; "Flutter" covers iOS, Android, macOS, Windows, Linux and web from one code base. Each native app keeps its
own status in its README (`apps/<platform>/README.md`).

| Feature | Flutter (all) | Apple (SwiftUI) | Android (Kotlin) | Web (TS) | Linux (GTK) | Windows (WinUI) | Haiku (native) |
|---|---|---|---|---|---|---|---|
| R1 Home, R2 Browse, R3 Content | M | M | M | M | M | M | M |
| Rich text native renderer | M | M | M | M (DOM) | M | M | M |
| Image gallery + zoom | M | M | M | M | S | M | S |
| Media playback | S | M | M | M | S | M | L |
| R4 Search (core) | M | M | M | M | M | M | M |
| Search suggest/facets (set `search`) | S | S | S | S | L | S | L |
| R5 Bookmarks (local) | M | M | M | M | M | M | M |
| Bookmarks server sync (set) | S | S | S | S | L | S | L |
| Offline cache (ETag, SWR) | M | M | M | M (Cache API) | M | M | M |
| Pin for offline | M | M | M | S | S | M | S |
| Share link | M | M | M | M (Web Share/copy) | M | M | M |
| Multiple sites | M | M | M | M | M | M | M |
| OAuth PKCE sign-in | M | M | M | M | M | M | S (loopback, G2) |
| API key sign-in (advanced) | S | S | S | S | S | S | S |
| E1–E3 drafts, edit, publish (Core editors) | M | M | M | M | S | M | S |
| Extended field editors | S | S | S | S | L | S | L |
| E4 image upload (camera on mobile) | M | M | M | M (file) | S | M | S |
| E5 Locations | M | M | M | M | L | M | L |
| E6 Translations | M | M | M | M | L | M | L |
| E7 Versions + diff (set `editorial`) | M | S | S | M | L | S | L |
| Edit locks (set `editorial`) | S | S | S | S | L | S | L |
| A1 Dashboard | M | M | M | M | S | M | S |
| A2 Approvals | M | M | M | M | L | M | L |
| A3 Notifications (in-app) | M | M | M | M | S | M | S |
| Push notifications | L (G7) | L (G7) | L (G7) | L (G7) | – | L (G7) | – |
| A4 Users (read) | M | S | S | M | L | S | L |
| A5 Cache purge | M | M | M | M | S | M | S |
| A6 System/health | M | M | M | M | M | M | M |
| Light/dark/high contrast | M | M | M | M | M | M | M (system colors) |
| Dynamic type to 200% | M | M | M | M | M | M | M |
| EN + DE | M | M | M | M | M | M | M |
| White-label config | M | M | M | M | M | M | M |
| Deep links (custom scheme) | M | M | M | – (routes) | S | M | S |
| Universal/App links (G9) | L | L | L | – | – | L | – |
| Widgets / home screen | L | S | L | – | – | L | – |
| S2 About (build info, license text, credits, support) | M | M | M | M | M | M | M |
| S2 Documentation and Try it online sections, doc.exponential.earth in three places, the test of S2 | M | M | M | M | M | M | M |

## 18. API gaps

What the app needs that the kernel's **core contract** (the OpenAPI document the clients are generated from) does
not offer today. Each gap names the operations that a contract extension should add, so it can be planned in the
kernel; until then apps use the workaround named, and never fake data.

### G1 — Writes and admin operations are not in the core contract (priority 1)
**Status (2026-12-17): resolved in Exponential 6.0.15** by kernel PR #624 at 55ab9d5cb0 and the contract PR #625 at d867300022.
- `share/api` has two documents. *core* holds the read API plus the editorial, media and access sets. *extended* holds core plus every kernel feature set.
- New editorial operations: `editorialContentCreate`, `editorialTranslationAdd` and `editorialTranslationRemove`, `editorialLocationAdd`, `editorialLocationMove`, `editorialLocationHide`, `editorialLocationReveal` and `editorialLocationRemove`, `editorialMyDrafts`, `editorialPreviewToken`, and `editorialCapabilities` (with `draftEditing`).
- Every feature-set operation is optional and answers 404 when the site has its set off.
- The clients are regenerated as their next minor versions. Apps move from GraphQL to these operations when those clients are out. The GraphQL documents of `contract/graphql` stay valid.


The generated clients (`exponentialcms_client` Dart 0.0.2, `exponentialcms-client-swift` 0.0.1, …) cover only the
read-only core: `GET /version, /classes, /classes/{identifier}, /content/{contentId}, /content/remote/{remoteId},
/locations/{locationId}, /locations/{locationId}/children, /resolve, /search, /openapi.json`. Everything Editor and
Admin modes need exists on the server only as GraphQL mutations, feature-set operations (off by default, present
in a site's own `/api/openapi.json` only when switched on), or legacy REST routes
(`ezp7xRestContentController_CreateContentNode/UpdateContentNode/DeleteContentNode`). Requested contract extension
(`exponential-core` 1.1, REST below `/api/content/v1`, mirrored as GraphQL fields of the same names):

| Need | Proposed core operation | Exists today as |
|---|---|---|
| Who am I, my rights | `GET /me` → user + `capabilities` per function | GraphQL `currentUser`; set `account` `account.me`; set `access` `access.check` |
| Rights on nodes (show/hide actions) | `GET /access/capabilities?nodeIds=` | set `access` |
| Create content (draft or published) | `POST /content` `{parentLocationId, classIdentifier, language, fields[], remoteId?, publish}` | GraphQL `createContent` |
| Update content → new draft | `POST /content/{id}/drafts` `{language, fields[], fromVersion?}` | `updateContent(publish:false)`, `editorial.drafts.create` |
| Edit a draft in place | `PATCH /content/{id}/versions/{version}` `{fields[]}` | `updateDraft` (only with `DraftEditing=enabled`, off by default) |
| Publish a draft | `POST /content/{id}/versions/{version}/publish` `{expectedVersion?}` | `publishDraft`, `editorial.drafts.publish` |
| Discard a draft | `DELETE /content/{id}/versions/{version}` | `discardDraft` (needs `DraftEditing`), `editorial.drafts.discard` |
| Read a draft | `GET /content/{id}/versions/{version}` | GraphQL `content(id, version)` |
| Versions list and diff | `GET /content/{id}/versions`, `GET /content/{id}/diff?from=&to=` | set `editorial` |
| My drafts (all objects) | `GET /me/drafts?limit&offset` | **missing** (see G3) |
| Upload image/file | `POST /media` (multipart: file, parentLocationId, name, alt) → content; and field uploads in create/update | GraphQL `uploadImage` (multipart), `uploadFile` |
| Preview token | `POST /content/{id}/versions/{version}/preview-token` | `createPreviewToken` |
| Locations | `POST /content/{id}/locations`, `POST /locations/{id}/move`, `POST /locations/{id}/hide|reveal`, `DELETE /locations/{id}` | `addLocation`, `moveContent`, `hide/revealContent`, `deleteContent` |
| Translations | `POST /content/{id}/translations/{language}`, `DELETE /content/{id}/translations/{language}` | `translateContent`; removal **missing** (G5) |
| Trash | `GET /trash`, `POST /trash/{id}/restore` | set `objects` |
| Approvals | `GET /editorial/inbox`, `POST /editorial/approvals/{id}/approve|reject|comments` | set `editorial` |
| Notifications | `GET /notifications`, `GET /notifications/unread-count`, `POST /notifications/{id}/read`, `POST /notifications/read-all` | set `notifications` |
| Users (read) | `GET /users?q=`, `GET /users/{id}`, `GET /users/groups` | set `users` |
| Cache | `GET /cache/status`, `POST /cache/purge` | set `cache` |
| Status | `GET /health/status` | set `health` |
| Stats | `GET /analytics/publishing`, `GET /analytics/popular` | set `analytics` |
| Discovery | `GET /capabilities` → API version, feature sets on, mutations on, `DraftEditing`, upload limits, OAuth endpoints and registered public client hint | partly `/version` + `/operations` |

Recommendation: either fold the editorial/notifications/users/cache/health operations into the core document as
**optional tagged operations** (so clients are generated for them and answer 404 `DISABLED` when a set is off), or
publish a second contract `exponential-app.openapi.json` that the clients generate from.

### G2 — OAuth client registration and discovery
**Status (2026-12-17): resolved in Exponential 6.0.15** (#624). The kernel now has:
- public PKCE clients, registered with `./console exp:oauth:client create --public --client-id=exponential-app --redirect-uri=…`, in the admin, or with the extension `exp_app_connect`;
- several redirect URIs per client; loopback `127.0.0.1`/`[::1]` matches any port; reverse-DNS schemes; https;
- RFC 8414 metadata at `/.well-known/oauth-authorization-server` and `/api/auth/v1/oauth/metadata`;
- consent asked on every sign-in, and the implicit grant off by default;
- CORS through `rest.ini [CorsSettings]`, with `If-None-Match` allowed by default.

**Refresh tokens rotate:** a reused refresh token revokes the sign-in. An app refreshes from one place only, one refresh at a time, and stores the new refresh token before it uses the new access token. The guide is `doc/eng-us/headless/oauth-for-apps.md`.

The rest of this section describes the gap as it was.

No `/.well-known/oauth-authorization-server` (RFC 8414) and no way to learn the `client_id`; Setup > oAuth admin
creates only confidential clients (with a secret), and a public client must be stored without a secret. Need:
(a) a metadata document with `authorization_endpoint`, `token_endpoint`, `code_challenge_methods_supported`,
`scopes_supported`; (b) a console/admin way to register a **public** client with several redirect URIs (custom
scheme, loopback, web origin); (c) ideally a pre-registered well-known public client id `exponential-app` that an
administrator switches on with one setting. Also (d) a published list of OAuth scopes (app needs read, edit, publish,
remove) and whether a token's scope can be limited.

Found while building the desktop apps: the kernel compares `redirect_uri` as an exact string with the **one**
endpoint stored per client (`kernel/private/oauth/classes/restclient.php`, `isEndPointValid()`). So (e) RFC 8252
section 7.3 loopback redirects on any port are impossible: a desktop app can only use a fixed port, and the
Linux apps use `http://127.0.0.1:47913/oauth/callback` as a per-site opt-in. And (f) one client cannot hold a custom
scheme, a loopback and a web-origin redirect at once, so native, desktop-loopback and web each need their own
`client_id`. Requested: several redirect URIs per client, and port-agnostic matching for `http://127.0.0.1` and
`http://[::1]` per RFC 8252 7.3. Until then every app defaults to the custom scheme `{urlScheme}:/oauth/callback`
(desktop: registered as a URL handler), so all native apps share one client registration. Two apps installed side by side that both register the shared scheme (for example the WinUI and the Flutter Windows
build) make the system ask which one opens the redirect. Each native app therefore also has its own deep-link scheme
for everything else (`{urlScheme}.native`, `{urlScheme}.windows`), and the loopback redirect is the per-site way to
avoid the question. The web app needs a
second client registered with `{webOrigin}/oauth/callback`.

### G3 — "My drafts" across objects
**Status (2026-12-17): resolved in Exponential 6.0.15** (#625): `editorialMyDrafts`.

No operation lists the drafts of the current user across all objects (`editorial.versions` is per object). Need
`GET /me/drafts`.

### G4 — Draft editing off by default
`updateDraft`/`discardDraft` need `DraftEditing=enabled`. Without it each save creates a new version. The app then
saves locally and creates one server draft per editing session (fewer versions). Recommend default on for sites
that enable the app.

### G5 — Remove a translation
No mutation removes a translation of an object.

### G6 — Class contract for editors
`/classes/{identifier}` lacks per-field validation settings (max length, min/max, allowed file types, image
size limits, selection multi/single, relation allowed classes/start node, rich text allowed tags). The app reads them
from `editorial.drafts.form` (`settings`) when the set is on; the core class contract should carry them. The core
`ContentClassField` also has no `category`, so E3 cannot group fields by category from the core contract alone.

### G7 — Push notifications
No device registration (`POST /notifications/devices {platform, token}`) and no push sender (APNs/FCM/Web Push/WNS).
Until then: in-app polling.

### G8 — User and role administration
The `users` set is read-only; creating, enabling/disabling users and assigning roles are not exposed. Out of scope
for 1.0; listed so it is a conscious choice.

### G9 — App/Universal links
Sites publish no `/.well-known/assetlinks.json` and `apple-app-site-association`. Need a kernel setting that serves
them for a configured app id, so shared links open the app.

### G10 — Image alt text on upload into an existing field (partly covered)
For `ezimage`, `FieldInput.value` carries the alternative text of the uploaded file (kernel `datatypes.md`,
"Writing fields"). Changing the alt text alone, without a new file, is not possible. Need: a structured image value
that sets the alt text of the stored image.

### G11 — Values the core contract does not convert
**Status (2026-12-17): resolved in Exponential 6.0.15** (#625): eztags fields are answered structured as `<field>_tags`.

Found on the demo site: an `eztags` field arrives in `/api/content/v1` as the datatype's raw serialized string
(`"32|#37|#38|...|#Workout|#Running|...|#eng-US|..."`) instead of a structured list of tags. Readers cannot render
it, and apps hide such values. Need: a structured value (`[{id, keyword, parentId}]`) for every datatype the schema
shows, or the field left out.

### G12 — Browser apps on another origin (CORS)
`/api/content/v1` and `/api/graphql` of the demo site answer without `Access-Control-Allow-Origin` for a foreign
origin, so a web build hosted elsewhere (GitHub Pages) cannot read the site. Each site that wants a hosted web app
lists its origin in `rest.ini [CorsSettings] AllowedOrigins[]` (the exact origin, with `Cors=enabled`), or serves the
web build from its own origin. The site must also list `ExposedHeaders[]=ETag`, `X-Request-Id`, `Retry-After` and
`X-Exponential-Schema`, which are empty by default, or the web app cannot read them. Keep `AllowCredentials`
disabled: the app sends a bearer token, never cookies. CORS covers everything that `index_rest.php` answers: the content
API, GraphQL, the token endpoint and the OAuth metadata, with the OPTIONS preflight. The kernel guide is
`doc/eng-us/headless/oauth-for-apps.md`, "Browser apps: CORS". The extension `exp_app_connect` writes these values.

### G13 — Generated client defect: `resolvePath` (Dart 0.0.2)
**Status (2026-12-17): resolved in Exponential 6.0.15** (#625): `/resolve?urlAlias=`, with `path` deprecated. The regenerated clients take `urlAlias`.

In `exponentialcms_client` 0.0.2 the parameter `path` of `ContentApi.resolvePath` is shadowed by the local route
variable, so the request always sends `path=/resolve`. The Flutter app builds that request itself. The fix belongs
in the generator settings (rename the parameter, as OpenAPI Generator does for reserved words) and in every
generated client that shares the template.

### G14 — Class contract closed to anonymous readers
`GET /classes` and `/classes/{identifier}` answer 403 to anonymous requests ("readable for signed-in requests only",
`rest.ini [ContentApiSettings] SchemaAccess`). So a signed-out Reader has no field names, datatypes or class order,
and R3 cannot follow "fields in class order". Workaround: apps keep the key order of the JSON answer (the class
order) and render each value by its shape. Need: either the content answer carries each field's name and datatype
(an ordered list, or a `fieldInfo` map), or `/classes` is readable anonymously for the classes the anonymous user may
read.

### G15 — "No feature sets" cannot be told from "unknown route"
`GET /api/content/v1/operations` answers the generic REST 404 (`{"error_message":"Not Found"}`) when the
`operations` set is off. That cannot be told apart from an older kernel. Need: problem+json with code `disabled`, or
200 with empty `sets`. Apps treat both as "no feature sets" (section 15).

Note: GraphQL introspection is off for anonymous requests (`INTROSPECTION_DISABLED`). Apps must not rely on
introspection and use the shared documents of `contract/graphql/`. The anonymous `Session` query works.

## 19. Quality bar, tests and CI

- **Unit tests**: models, config parsing, PKCE (RFC 7636 test vector), token refresh, error mapping, field value
  encoding for every Core datatype, rich text renderer, offline cache policy.
- **Widget/UI tests**: each screen in light/dark, at 100% and 200% text, EN and DE (golden or snapshot tests),
  with recorded fixtures (`contract/fixtures/`), never a live server in CI.
- **Accessibility tests**: semantics/labels present, tap target sizes, contrast of the token pairs (script).
- **Integration tests** (nightly, optional): against `https://demo.exponential.earth` read-only.
- **CI** on GitHub-hosted runners for every push and PR: lint/analyze, tests, builds of every target; release
  builds on tags. A build that fails a check is not released.

## 20. Releases and stores

- Versions: SemVer `MAJOR.MINOR.PATCH`, tag `v{version}` on `main` for the Flutter app. Each native app has its own tag line in the same repository, with its own numbers (owner decision, 2026-12-16): `windows-v{version}` (WinUI), `apple-v{version}` (SwiftUI), `linux-v{version}` (KDE and GNOME), `android-v{version}` (Kotlin and Compose, apps/android), `haiku-v{version}` (the native Haiku app, apps/haiku; owner decision, 2026-12-16). Each line's workflow checks that the tag matches the app's version file before it releases. **A pushed tag is permanent** (never moved,
  deleted or re-cut); a mistake is fixed by the next version. Build numbers increase monotonically per store.
- Every release attaches: Android APK + AAB, Linux bundle (tar.gz), Windows zip (+ MSIX when signed), macOS app
  (zip/dmg, unsigned until certificates exist), web zip, Haiku package (.hpkg, on the `haiku-v*` line); checksums `SHA256SUMS`.
- Store metadata (names, descriptions, keywords, screenshots, privacy answers) per store in `store/` in EN and DE.
  Owner account steps: `store/OWNER-CHECKLIST.md`.
- Store identifiers (default brand): Apple native app (SwiftUI) `earth.exponential.app.native`; Android native app (Kotlin and Compose) `earth.exponential.app.android`, Google Play listing "Exponential for Android" / "Exponential für Android", a separate Play app from the Flutter "Exponential"; Windows native app (WinUI 3) `earth.exponential.app.windows`, display name "Exponential for Windows" / "Exponential für Windows", a separate Partner Center product from the Flutter "Exponential"; Linux native desktop apps `earth.exponential.AppKde` (KDE/Qt) and `earth.exponential.AppGnome` (GTK), Snap names `exponential-app-kde` and `exponential-app-gnome`; Haiku native app: application signature `application/x-vnd.earth.exponential.app.haiku`, package `exponential_app` (HaikuPorts recipe in `apps/haiku/haikuports/`, not submitted); bundle/application id `earth.exponential.app`, Flathub id
  `earth.exponential.App`, Snap name `exponential-app`, Microsoft Store display name "Exponential".

## 21. Repository layout

```
README.md                    product overview, links
LICENSE                      GPL-2.0-or-later
docs/spec.md                 this document
design/tokens.json           design tokens (source of truth)
design/icons.json            semantic icon names -> Lucide / SF Symbols / Material
design/brand/                logo and app icon masters (SVG)
config/app.config.json       default (Exponential) white-label configuration
config/app.config.schema.json JSON Schema of the configuration
contract/graphql/            shared GraphQL documents (mutations and queries) every app sends
contract/fixtures/           recorded API answers for tests
l10n/                        shared message catalogs (ARB, en + de)
apps/flutter/                Flutter app (iOS, Android, macOS, Windows, Linux, web)
apps/apple/                  SwiftUI app
apps/android/                Kotlin/Compose app (Exponential for Android)
apps/web/                    TypeScript web app (if built)
apps/linux/                  GTK app (if built)
apps/haiku/                  native Haiku app (C++, Haiku kits; .hpkg and a HaikuPorts recipe)
store/                       store metadata, screenshots, owner checklist
.github/workflows/           CI per app (path filters)
```

Each app keeps its own README with build instructions and a section "Deviations from the spec" (must be empty for 1.0
or list approved exceptions).
