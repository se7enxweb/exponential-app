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
| [apps/](apps/) | the apps, one folder per platform (see **The apps** below) |
| `store/` | store listings and the owner checklist |

## The apps

Every app is built to the same [specification](docs/spec.md), with the same three modes, the same white-label
configuration and an About screen that leads to the documentation on
[doc.exponential.earth](https://doc.exponential.earth).

| App | Platforms | Built with | Folder | Release tags |
|---|---|---|---|---|
| Exponential (Flutter) | iOS, Android, macOS, Windows, Linux, web | Flutter | [apps/flutter](apps/flutter) | `v*` |
| Exponential for the web | any modern browser, installable as a PWA | React + TypeScript | [apps/web](apps/web) | deployed to GitHub Pages |
| Exponential Native | iPhone, iPad, Mac | SwiftUI | [apps/apple](apps/apple) | `apple-v*` |
| Exponential for Windows | Windows 10 and 11 | WinUI 3 / C# | [apps/windows](apps/windows) | `windows-v*` |
| Exponential for KDE | Linux (KDE Plasma) | Qt 6 / QML / Kirigami | [apps/kde](apps/kde) | `linux-v*` |
| Exponential for GNOME | Linux (GNOME) | GTK 4 / libadwaita / Vala | [apps/gnome](apps/gnome) | `linux-v*` |
| Exponential for Android | Android phones, foldables, tablets | Kotlin / Jetpack Compose | [apps/android](apps/android) | `android-v*` |
| Exponential for Haiku | Haiku | C++ on Haiku's own kits (Interface, Network, Locale) | [apps/haiku](apps/haiku) | `haiku-v*` |

**Try it online:** the [Flutter web app](https://se7enxweb.github.io/exponential-app/) and the
[web app](https://se7enxweb.github.io/exponential-app/web/) ([About](https://se7enxweb.github.io/exponential-app/web/about)),
both reading the public demo site.

## Requirements on the site

Exponential 6.0.15 or later with the headless API switched on for the siteaccess the app uses
(`graphql.ini [GraphQLSettings] Enabled=enabled`). Reader mode works anonymously. Editor and Admin need sign-in
(a public OAuth client registered for the app) and, for the admin screens, the feature sets named in the
specification.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE).
