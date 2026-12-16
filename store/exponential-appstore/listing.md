# Exponential App: listing for the Exponential App Store (draft)

Status: draft for the owner's approval (2026-12-16). Not published.

## Facts

| Field | Value |
|---|---|
| App | Exponential (the Exponential App) |
| Kind | client app (iOS, Android, macOS, Windows, Linux, web), not a kernel extension |
| Source | https://github.com/se7enxweb/exponential-app |
| License | GPL-2.0-or-later |
| Price | free |
| Requirements | a site on Exponential 6.0.15 or later with the content API switched on (`graphql.ini [GraphQLSettings] Enabled=enabled`). Sign-in needs a public OAuth client. The admin screens need the feature sets `editorial`, `notifications`, `users`, `cache`, `health`, `analytics`, `access`. |
| Downloads | GitHub release v0.1.0 (APK, desktop bundles, web zip). Store links follow once the stores have published the app. |
| Category | Tools / Mobile |
| Support | https://exponential.earth/support |

## English

**Summary:** One free app to read, edit and run any Exponential site, on phone, tablet, desktop and web.

**Description:**

The Exponential App connects to your sites through the kernel's content API.

- **Reader**: browse the content tree, read rich text, images and media, search, keep bookmarks, share links,
  read offline, and use several sites side by side.
- **Editor**: sign in with your site account, then create and edit drafts. Each kind of field has its own
  editor. You can upload images, publish, and manage locations, translations and versions.
- **Admin**: the approval queue, notifications, user lookup, cache purge, system health and publishing
  statistics, exactly as far as your site's API offers them.

Accessible (screen readers, text up to 200 %, high contrast), light and dark, English and German. White-label:
one configuration file sets name, colors, logo and default site. The app collects no data.

## Deutsch

**Kurzbeschreibung:** Eine freie App, um jede Exponential-Website zu lesen, zu bearbeiten und zu verwalten, auf
Smartphone, Tablet, Desktop und im Web.

**Beschreibung:**

Die Exponential-App verbindet sich über die Inhalts-API des Kernels mit Ihren Websites.

- **Lesen**: den Inhaltsbaum durchsuchen, formatierten Text, Bilder und Medien lesen, suchen, Lesezeichen
  setzen, Links teilen, offline lesen, mehrere Websites nebeneinander.
- **Bearbeiten**: mit dem Konto der Website anmelden, dann Entwürfe erstellen und bearbeiten. Jede Art von Feld
  hat einen eigenen Editor. Sie können Bilder hochladen, veröffentlichen und Orte, Übersetzungen und Versionen
  verwalten.
- **Verwalten**: Freigaben, Benachrichtigungen, Benutzersuche, Cache leeren, Systemzustand und Statistik, so weit
  die API Ihrer Website sie anbietet.

Barrierefrei (Bildschirmleser, Text bis 200 %, hoher Kontrast), hell und dunkel, Deutsch und Englisch.
White-Label: Eine Konfigurationsdatei bestimmt Name, Farben, Logo und Standard-Website. Die App erhebt keine Daten.

## Publishing steps (after approval)

1. The owner chooses (a) an app listing type in the store, or (b) the companion extension `exp_app_connect`. See
   `store/OWNER-CHECKLIST.md`, step 26.
2. Add the entry to the approved list of the Official Status List.
3. Screenshots: from `store/screenshots/` once captured.
