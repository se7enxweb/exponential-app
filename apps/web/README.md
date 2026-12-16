# Exponential for the web (`apps/web`)

The web app of the [Exponential App](../../docs/spec.md): a React + TypeScript progressive web app that reads, edits
and administers any Exponential 6.0.15+ site. It builds to the shared specification, design tokens, icon map,
white-label configuration and GraphQL documents of this repository.

Live demo (reading https://demo.exponential.earth): https://se7enxweb.github.io/exponential-app/web/

## Build and run

Node.js 20.19 or later.

```bash
cd apps/web
npm ci
npm run dev                  # http://localhost:5173, reads the demo site through the dev proxy (VITE_EXP_PROXY=1)
npm run check                # typecheck + lint + unit tests
npm run build                # dist/ (BASE_PATH=/sub/path/ to serve below a path)
npm run test:e2e             # Playwright on recorded fixtures (no live server)
npx playwright test --project=live          # the same tests read-only against https://demo.exponential.earth
UPDATE_FIXTURES=1 npx playwright test --project=fixtures --workers=1   # re-record tests/fixtures/demo.har
```

`npm run sync` (run before dev, build, typecheck and tests) generates `src/theme/tokens.generated.css` from
`design/tokens.json` and copies `config/app.config.json` to `public/app.config.json`.

### Talking to a site from a browser (gap G12)

A browser reads a site of another origin only when the site allows it (CORS). Exponential sends no CORS headers by
default (`rest.ini [CorsSettings] Cors=disabled`). For the app's address to work, the site's administrator sets:

```ini
[CorsSettings]
Cors=enabled
AllowedOrigins[]=https://se7enxweb.github.io      # the live demo
AllowedOrigins[]=https://app.exponential.earth    # config app.webOrigin
```

In development and in the end-to-end tests the app reads the site through the same-origin proxy `/__exp`
(`VITE_EXP_PROXY=1`, target `EXP_PROXY_TARGET`, default https://demo.exponential.earth), so no CORS is needed there.

## White-label

`public/app.config.json` is read at start, so a built bundle is rebranded by replacing that one file (name, colors,
sites, modes, features, locales; spec section 14). Brand colors are shifted in OKLCH until they reach 4.5:1 (7:1 with
high contrast) in light and dark. A different build-time configuration: `APP_CONFIG=path/to/app.config.json npm run build`.

## What is where

| Path | What |
|---|---|
| `src/api/` | core REST client (`@exponentialcms/client-typescript`), GraphQL helper (documents from `contract/graphql`), capability discovery, error model |
| `src/auth/` | PKCE (RFC 7636), OAuth code flow for a public client, session store (memory; refresh token in `sessionStorage` only on "stay signed in") |
| `src/config/` | white-label configuration: defaults, merge with warnings, runtime load |
| `src/theme/` | generated tokens, global styles, contrast and tone shift |
| `src/i18n/` | ICU message subset, `en.json`, `de.json` (formal "Sie") |
| `src/pages/` | screens of spec section 4 (reader, editor, admin, settings) |
| `src/offline/`, `src/sw.ts` | service worker (precache, stale-while-revalidate reads, pinned content), offline search |
| `tests/unit/` | Vitest |
| `tests/e2e/` | Playwright (axe accessibility checks, 200% text, EN/DE, light/dark) |

## Status against the parity matrix (spec section 17)

| Feature | Web | State |
|---|---|---|
| R1 Home, R2 Browse, R3 Content | M | done |
| Rich text renderer (DOM, sanitized) | M | done |
| Image gallery + zoom | M | done |
| Media playback | M | renders `video`/`audio` of rich text; media fields: next wave |
| R4 Search (core) | M | done (class filter chips only when `/classes` is readable, gap G14) |
| R5 Bookmarks (local) | M | done |
| Offline cache (SWR) | M | done (service worker + persisted query cache of anonymous reads) |
| Pin for offline | S | done |
| Share link | M | done (Web Share API, else copy) |
| Multiple sites | M | done |
| OAuth PKCE sign-in, API key | M, S | done; needs a registered public client and CORS on the site |
| Light/dark/high contrast, text size to 200%, EN + DE, white-label | M | done |
| E1 My drafts (local index, gap G3) | M | done |
| E2 Create, E3 Edit (Core field editors, autosave, save draft, publish with conflict dialog, Ctrl/Cmd+S, Ctrl/Cmd+Enter) | M | done; not yet run against a live installation |
| Extended field editors | S | Generic editor (read-only + "Edit on the website") |
| E4 Media (images from files, alt text required unless decorative) | M | done |
| E5 Locations, E6 Translations, E7 Versions (list) | M | done; version diff and restore: next wave |
| Edit locks | S | next wave |
| S2 About (build info, bundled license text, credits, support) | M | done |
| A1 Dashboard, A2 Approvals, A3 Notifications, A4 Users, A5 Cache, A6 System | M | done, each shown only when its feature set answers |
| Preview (`createPreviewToken`) | M | next wave |

## Deviations from the spec

None approved yet. Proposed additions, to go into `docs/spec.md` first:

- Routes `/browse` (the root of R2), `/signin` (the sign-in screen before the site's login page),
  `/edit/media` (E4) and `/edit/{contentId}/current` (E3 on the current version: the draft is created on the first
  save). E5 and E6 share the E7 route `/edit/{contentId}/versions`.
- Icons `close`, `back` and the appearance choices are not in `design/icons.json`; the app uses Lucide `x`,
  `arrow-left`, `sun`, `moon`, `monitor`.
- `design/brand/` does not exist yet; the app ships a provisional mark in `public/favicon.svg` and `public/icons/`.

## API gaps met by the web app

All are in `docs/spec.md` section 18; nothing is faked.

- **G12 CORS**: the live demo on GitHub Pages can read https://demo.exponential.earth only after the site allows the
  origin `https://se7enxweb.github.io` (`rest.ini [CorsSettings]`; the spec writes `[CORSSettings]`, the kernel's
  section is `[CorsSettings]`). Until then the hosted demo shows "Can't reach the site"; local dev and the tests use
  the proxy.
- **G2 OAuth client**: sign-in needs a public client for the redirect `https://se7enxweb.github.io/exponential-app/web/oauth/callback`.
- **G14 classes closed to anonymous readers**: field labels come from the field identifiers, class filter chips are
  hidden for anonymous readers.
- **G11 eztags as a raw string**: such fields are hidden, as the spec says.
- **G15 operations 404**: treated as "no feature sets".
- **G3, G4, G5**: local drafts list, one server draft per session without DraftEditing, no translation removal.

## License

GPL-2.0-or-later. The licenses of every package in the bundle are served as `licenses.txt` (Settings, About).
