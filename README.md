# Exponential App

The free app for every [Exponential](https://github.com/se7enxweb/exponential) site: read, edit and run your content
from your phone, tablet, desktop or browser.

- **Reader** — browse any Exponential site's content tree, rich text, images and media; search; bookmarks; share
  links; offline reading; several sites side by side.
- **Editor** — sign in with your site account (OAuth 2 with PKCE); create and edit drafts with a field editor for
  every datatype of the class; upload images; preview; publish; locations, translations and version history.
- **Admin** — approval queue, notifications, user lookup, cache purge, system health and publishing stats — exactly
  what the site's API offers, nothing faked.

Accessible (screen readers, dynamic type, contrast), light and dark, English and German (ready for more), and
white-label: one configuration file sets the name, colors, logo and default site.

## In this repository

| Path | What |
|---|---|
| [docs/spec.md](docs/spec.md) | **The product specification** every platform app builds to: screens, navigation, modes, API mapping, sign-in, offline model, design system, white-label format, parity matrix, API gaps |
| [design/](design/) | design tokens and the icon map shared by all platforms |
| [config/](config/) | the white-label configuration (`app.config.json`) and its JSON Schema |
| [contract/](contract/) | the GraphQL documents every app sends, and recorded API answers for tests |
| `apps/flutter/` | the Flutter app: iOS, Android, macOS, Windows, Linux and web |
| [apps/android/](apps/android/) | the native Android app (Kotlin, Jetpack Compose): "Exponential for Android", `earth.exponential.app.android` |
| `apps/*` | native apps of other platform teams |
| `store/` | store listings and the owner checklist |

## Requirements on the site

Exponential 6.0.15 or later with the headless API switched on for the siteaccess the app uses
(`graphql.ini [GraphQLSettings] Enabled=enabled`). Reader mode works anonymously. Editor and Admin need sign-in
(a public OAuth client registered for the app) and, for the admin screens, the feature sets named in the
specification.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE).
