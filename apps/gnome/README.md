# Exponential for GNOME

The native GNOME app of the [Exponential App](../../docs/spec.md): GTK 4 and libadwaita, written in Vala. Reader,
editor and admin modes for any Exponential 6.0.15+ site, built to the GNOME Human Interface Guidelines.

- **Reader** — home (hero and cards), browse the tree with breadcrumb and sort, content with native rich text,
  image viewer, media and files, relations, links and keywords; search as you type with class filters and recent
  searches; bookmarks; save for offline; several sites.
- **Editor** — sign in with OAuth 2 and PKCE in your browser (or a personal API key), create content (parent,
  class, language), edit with a field editor per datatype, save drafts, preview, publish (with the conflict dialog),
  discard; upload images with alternative text, progress and retry.
- **Admin** — dashboard tiles, notifications (read, unread, dismiss, mark all), cache status and purge (site,
  subtree, tags), system health, versions, schema hash and feature sets with a diagnostic summary to copy.

- **About** (S2, route `/about`) — version, branch and release from the generated build-info file, copyright,
  the full GPL text, credits, support, extending and build-your-own sections.

Everything the site does not offer is hidden or explained with the setting that switches it on; nothing is faked.

Identifiers (distinct from the Flutter build's `earth.exponential.app` / `exponential-app`): application id
`earth.exponential.AppGnome`, binary and snap `exponential-app-gnome`, gettext domain `exponential-app-gnome`. The
sign-in scheme `earth.exponential.app:` is shared with the other apps on purpose (one public OAuth client).

## Build and run

Dependencies: Meson ≥ 1.1, Vala, GTK ≥ 4.14, libadwaita ≥ 1.5, libsoup 3, json-glib, SQLite 3, libsecret, gettext.
The read models come from [exponentialcms-client-vala](https://github.com/se7enxweb/exponentialcms-client-vala)
(a Meson subproject, fetched at setup).

```bash
cd apps/gnome
meson setup build
meson compile -C build
meson test -C build --no-suite exponentialcms-client     # unit + integration (mock server) + data checks
meson devenv -C build ./src/exponential-app-gnome
```

Without the dependencies on the host: `podman run --rm -v $PWD/../..:/src:Z -w /src/apps/gnome <image> build-aux/container-build.sh`
with the Fedora packages listed in `.github/workflows/linux-gnome.yml`.

Flatpak (GNOME 51 runtime): `flatpak-builder --user --install build-flatpak packaging/flatpak/earth.exponential.AppGnome.json`.
Snap: from the repository root, `cp apps/gnome/packaging/snap/snapcraft.yaml . && snapcraft pack`.

Screenshots for the stores: `build-aux/screenshots.sh <dir>` in the build container (headless X, the mock server,
a keyring with a test token).

## White-label

The build reads `config/app.config.json` of the repository (spec section 14) and embeds it; another configuration:

```bash
meson setup build -Dapp_config=/path/to/acme.config.json -Dapp_id=com.acme.News
```

The name, URL scheme (sign-in redirect and deep links, also written into the desktop file), primary color, font,
sites (and whether users may add their own), modes, features and media defaults all come from it. The build
**fails** when `brand.primary` is not a color or cannot be shifted to 4.5:1 contrast (`build-aux/brand_check.py`,
the same OKLCH tone shift the app applies at run time). Icons: replace `data/icons/app.svg` and
`app-symbolic.svg` (placeholders until `design/brand/` has the masters).

## How it is put together

| Part | Where |
|---|---|
| Configuration, PKCE, contrast, routes, errors, field values, rich text parser, offline cache (no GTK) | `src/*.vala` → `libexponential-core`, unit-tested |
| Transport: REST with ETag cache, GraphQL, multipart uploads, feature sets, token refresh | `src/http.vala` |
| Sign-in (scheme handler or loopback, OAuth discovery), tokens in the Secret Service | `src/auth.vala`, `src/loopback.vala`, `src/secrets.vala` |
| Capabilities, draft writes (set editorial over REST, GraphQL otherwise) | `src/drafts.vala` |
| Capability discovery, modes, sites | `src/workspace.vala`, `src/store.vala` |
| Screens | `src/ui/` (reader, editor, admin, dialogs) |
| GraphQL documents | `contract/graphql/*.graphql`, built into the resources |

**Sign-in.** The app is a public client with PKCE S256. The browser is opened through `Gtk.UriLauncher` (the
OpenURI portal inside Flatpak). The redirect is `{urlScheme}:/oauth/callback`; the desktop file registers the app as
the handler of that scheme and the running instance receives it (`GApplication` open). A site entry may name a
loopback redirect (`sites.list[].oauth.redirectUri: "http://127.0.0.1:47913/oauth/callback"`; on a site whose OAuth
metadata says `exp_loopback_redirect_any_port`, on a port the system assigns) that the app answers
itself. Tokens and API keys are stored only in the Secret Service (libsecret; in Flatpak through the secret portal).

**Offline.** Every answer of the core API is kept in SQLite (`~/.cache/earth.exponential.AppGnome/cache.sqlite`) with its
ETag; screens show the stored answer at once and refresh it (stale-while-revalidate, "Updated … ago" after five
minutes, an offline banner). LRU eviction above the limit (default 200 MB), pinned content is never evicted, signing
out deletes the site's private entries, offline search runs over cached names and text. Images have their own disk
cache (150 MB). Saves made offline wait and are sent when the site answers again; publishing is never queued.

**Accessibility.** Every control has an accessible name; headings are marked; errors are alerts; images use the
content's alternative text, decorative ones are hidden. Text size 85–200 % in Preferences (on top of the system's),
high contrast, light and dark. Keyboard: `Ctrl+F` and `/` search, `Ctrl+R`/`F5` refresh, `Esc` and `Alt+←` back,
`Ctrl+S` save draft, `Ctrl+Enter` publish, `Ctrl+D` bookmark, `Ctrl+B`/`I`/`K` in rich text, `Ctrl+,`
preferences, `Ctrl+?` shortcuts.

**Languages.** English and German (formal “Sie”), gettext (`po/`); the app language can be chosen in Preferences.

## Not in 1.0 (later, as the parity matrix says)

E5 Locations, E6 Translations, E7 Versions and diff, edit locks, A2 Approvals, A4 Users, search suggestions and
facets, server bookmark sync. Deep links to these routes say that the screen is not in this version.

## Deviations from the spec

None for the Linux column of the parity matrix. Notes:

- E3 Preview renders the form locally; the core contract cannot read a draft (G1), so there is no server
  rendering of the draft to show.
- When the class contract is closed to anonymous readers (G14: `/classes` answers 403), fields are rendered in the
  JSON order of the answer by the shape of their values; `/operations` answering a plain 404 means no feature
  sets (G15).
- The mode switcher is the sidebar's three sections (Read, Edit, Administer) — the GNOME pattern — rather than a
  segmented control; only modes the user has appear.

## Client and API gaps found while building

- **exponentialcms-client-vala 0.0.1 and 0.0.2**: `Client.call()` sends no `If-None-Match`, does not expose `ETag`, status or
  `X-Request-Id`, has no hook for token refresh and throws a plain error for every non-2xx answer. The app uses
  the generated **models** and its own transport (`src/http.vala`). Wanted in the client: conditional requests,
  response metadata, an auth provider callback, RFC 9457 problems as typed errors.
- **Remaining with contract 1.1 (schema 32822b8b68a6)**:
  - There is no REST operation that writes field values into an existing draft: with the set `editorial` the app
    creates, drafts, publishes, discards and uploads files over REST, but writes the fields of an existing object with
    GraphQL (`updateDraft` when `draftEditing`, otherwise `updateContent` with `publish: false`, which makes a new
    version on every save).
  - `POST /editorial/objects/{id}/versions/{v}/publish` takes no expected version, so a newer publication by someone
    else is not detected as a conflict on that path (the GraphQL `publishDraft` with `expectedVersion` is).
  - The answer shapes of `access.check` and `access.capabilities` are still not in the core contract.

Closed by contract 1.1 and used by the app: OAuth discovery (`/.well-known/oauth-authorization-server`, fallback
`/api/auth/v1/oauth/metadata`) with loopback redirects on any port (`exp_loopback_redirect_any_port`), refresh token
rotation with reuse detection (only the newest token is kept, one refresh in flight per site, `invalid_grant` signs
out), `editorial.capabilities` (`draftEditing` instead of trying, `maxUploadSize` checked before uploading),
`editorial.myDrafts` merged into My drafts (G3), signed media uploads with the alternative text on commit (G10), and
`If-None-Match` on children, search and classes.
