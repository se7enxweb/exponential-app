# Exponential for Windows

The native Windows app of the Exponential App ([specification](../../docs/spec.md)): WinUI 3 on the Windows App SDK,
C# and .NET 8, for Windows 10 (1809) and Windows 11, x64 and ARM64. A separate Microsoft Store product,
"Exponential for Windows", next to the Flutter Windows build (which keeps `earth.exponential.app`).

It follows Windows idioms rather than the mobile layout: a Mica window with its own title bar, the navigation pane
(collapsing to a menu button on narrow windows), the site switcher and the mode switcher (a selector bar) in the app
bar, command bars with keyboard shortcuts, content dialogs, the system browser for sign-in, the Windows Credential
Locker for tokens, the Windows share sheet, Narrator through UI Automation.

## Build

Requirements: Windows 10/11, the .NET 8 SDK, Visual Studio 2022 17.10 or later with the ".NET desktop development"
workload and the Windows App SDK C# templates (for MSIX packaging), Python 3 for the tools.

```powershell
cd apps/windows
python tool/build_info.py                       # build_info.json for the About screen (spec S2)
dotnet test tests/Exponential.Core.Tests         # core unit tests (any OS with .NET 8)
dotnet build src/Exponential.Windows -c Release -p:Platform=x64 -p:WindowsPackageType=None   # unpackaged, runs from bin
# MSIX for the Store (Visual Studio's msbuild):
msbuild src/Exponential.Windows/Exponential.Windows.csproj /restore /p:Configuration=Release /p:Platform=x64 `
  /p:GenerateAppxPackageOnBuild=true /p:UapAppxPackageBuildMode=StoreUpload /p:AppxPackageSigningEnabled=false
```

Or open `Exponential.Windows.sln` in Visual Studio and run the `Exponential.Windows` project (Package).

UI smoke tests (UI Automation through [FlaUI](https://github.com/FlaUI/FlaUI)) start the unpackaged build with the
recorded answers of the demo site, never a live server:

```powershell
$env:EXPONENTIAL_APP_EXE = (Resolve-Path src/Exponential.Windows/bin/x64/Release/*/win-x64/Exponential.exe)
$env:EXPONENTIAL_FIXTURES_DIR = (Resolve-Path ../../contract/fixtures)
dotnet test tests/Exponential.Windows.UITests
```

CI: [`.github/workflows/windows-winui.yml`](../../.github/workflows/windows-winui.yml) on GitHub-hosted
`windows-latest` only, path-filtered to this folder and the shared sources: core tests, the app for x64 and ARM64,
the UI smoke tests (x64), a zip of the unpackaged app and the `.msixupload` for the Store as artifacts.

## Layout

| Path | What |
|---|---|
| `src/Exponential.Core` | plain .NET 8, no WinUI, tested on its own: white-label configuration, build info, sites and the add-site check, OAuth 2 with PKCE, sessions and refresh, the error mapping of spec 15, the HTTP layer with the ETag offline cache, the core contract (`IContentApi` over ExponentialCMS.Client), the GraphQL client with the shared documents of `contract/graphql`, feature-set services (admin, editorial, bookmarks, access), field interpretation and the field write formats of spec 9, the rich text parser and markup, local stores (drafts, bookmarks, settings), routes, the ICU message catalogs, design tokens and contrast |
| `src/Exponential.Windows` | the WinUI 3 app: shell (`Shell/`), screens (`Pages/`: Reader R1–R5, Editor E1–E7, Admin A1–A6, Settings S1, About S2), UI building blocks, the native rich text renderer and the field editors (`UI/`), Windows services (Credential Locker, loopback listener, sign-in, image cache, share, pickers) |
| `tests/Exponential.Core.Tests` | xUnit: PKCE (RFC 7636 vector), OAuth, refresh and sign-out, error mapping, cache policy, every Core datatype's write format, rich text, routes, capabilities and modes, catalogs, token contrast, the fixture mode |
| `tests/Exponential.Windows.UITests` | UI Automation smoke tests (names, headings, navigation, Home with recorded data, About, Settings) |
| `l10n/` | the Windows overlay of the shared catalogs `l10n/app_*.arb`: Windows-only strings and the About texts that name Windows build steps |
| `tool/` | `build_info.py` (spec S2), `gen_icons.py` (Lucide font subset and glyph table from `design/icons.json`), `gen_assets.py` (MSIX tiles from `design/brand`), `apply_store_identity.py` (identity, display name, protocols, version into the manifest) |
| `packaging/store` | the proposed Store listing (EN, DE) and the Partner Center values |
| `packaging/winget` | winget manifests, prepared and not submitted |

Shared sources are read from the repository root at build time, never copied: `config/app.config.json`,
`design/tokens.json`, `design/icons.json`, `l10n/*.arb`, `contract/graphql/*.graphql`, `contract/fixtures` (tests),
`LICENSE` (shown in full in About).

## The .NET client

Reads of the core contract go through **ExponentialCMS.Client** (NuGet, `se7enxweb/exponentialcms-client-dotnet`)
behind `IContentApi` (`src/Exponential.Core/Content/ContentApi.cs`). The adapter `ClientContentApi` adds the app's
offline model around the client (stored ETag as If-None-Match, 304 reuses the stored answer, stale answers when the
site cannot be reached), refreshes the token once after a 401, maps the client's typed errors to spec section 15, and
sends `X-Siteaccess` through `SiteaccessHandler` when a site names one. Writes and admin operations stay on GraphQL
and the feature-set services (spec 5.1, gap G1).

## Sign-in (spec section 6, gap G2)

PKCE S256 in the system browser. The redirect comes back in one of two ways:

- **Custom scheme** (default): `earth.exponential.app:/oauth/callback`, the redirect every native app shares, so one
  public client `exponential-app` per site serves them all. The MSIX registers the scheme; a second start hands the
  URL to the running window (single instance).
- **Loopback** (per-site opt-in in Settings, "Advanced"): `http://127.0.0.1:47913/oauth/callback`, for sites that
  registered the desktop client. The kernel matches one exact redirect per client (G2 e), so the port is fixed until
  the kernel accepts any loopback port.

Tokens and personal API keys live in the Windows Credential Locker only. Sign-out removes them, the site's private
cache, and with the set `account` the server session.

## White label

Everything comes from `config/app.config.json`. The optional object `windows` names this app's store identity:

```json
"windows": { "identity": null, "displayName": null, "deepLinkScheme": null, "oauthRedirect": "scheme",
             "loopbackHost": "127.0.0.1", "loopbackPort": 47913 }
```

Defaults: `{app.bundleId}.windows`, "{app.name} for Windows", `{app.urlScheme}.windows`, the shared scheme for sign-in.
Replace `design/brand/app-icon-1024.png`, run `python tool/gen_assets.py` and `python tool/apply_store_identity.py`.

## Status against the parity matrix (spec section 17)

| Feature | State |
|---|---|
| R1 Home, R2 Browse (list and detail side by side on wide windows), R3 Content | done |
| Rich text native renderer (paragraphs, headings, lists, quotes, code, tables, images, figures, links) | done |
| Image gallery with zoom (pinch, Ctrl + wheel), media playback (video/audio files) | done |
| R4 Search (core, 300 ms, class filters, recent searches, offline search of saved content); suggestions with set `search` | done |
| R5 Bookmarks (local, merged with server bookmarks with set `bookmarks`), Offline list | done |
| Offline cache (ETag, stale-while-revalidate, LRU limit 50 MB–2 GB, pin, images cached separately) | done |
| Share link (Windows share sheet), copy link, open in browser | done |
| Multiple sites, add-site check, OAuth PKCE (scheme or loopback), API key sign-in | done |
| E1 drafts (device + server drafts, pending saves, other editor badge), E2 create, E3 edit with Core and Extended editors, live preview, save, publish, conflict dialog, discard, autosave, edit locks | done |
| E4 image upload (several, alt text required unless decorative, retry queue) | done |
| E5 Locations, E6 Translations, E7 Versions + diff + restore + schedule | done |
| A1 Dashboard, A2 Approvals, A3 Notifications (badge polled every 5 min), A4 Users, A5 Cache, A6 System | done; A2–A6 are hidden in the menu when their set is off and the dashboard explains how to switch them on |
| Light/dark/high contrast (Windows contrast themes and the in-app option), text size 85–200 %, Narrator, keyboard (`/`, Ctrl+S, Ctrl+Enter, Esc, F5) | done |
| EN + DE, white-label configuration, deep links (`earth.exponential.app.windows:/browse/97`) | done |
| S2 About (generated build info; Documentation and Try it online under the version block; full GPL text, contributors, components, support, extending, build your own) | done |
| doc.exponential.earth in three places: About, Settings "Help & documentation", the menu item "Documentation" (F1) | done; the UI test asserts the links of S2 |
| Push notifications (G7), Universal links (G9), widgets | later |

## Deviations from the spec

- **Typography**: the type scale of spec 11 is mapped onto the Fluent ramp for desktop reading distance (body 14,
  reading 16/26, headings 20–34). Sizes still scale with the Windows text size and the in-app override.
- **Compact width**: below 641 px the navigation pane collapses to a menu button (the Windows pattern) instead of a
  bottom navigation bar.
- **Icon stroke**: Lucide is drawn from its icon font (stroke 2 at 24 px) instead of 1.75; the glyphs are the ones
  `design/icons.json` names.
- **Preview in the browser**: the site configuration has no preview URL, so Preview shows the saved draft inside the
  app only (a preview token is created, proving the draft is readable).
