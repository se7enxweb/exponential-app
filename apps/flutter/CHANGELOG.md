# Changelog

## 0.1.0 (2026-12-16)

The first release of the Flutter app of the Exponential App (iOS, Android, macOS, Windows, Linux, web), built to
`docs/spec.md` (spec 0.1).

- Added: Reader mode. It has home, browse with breadcrumb, content with native rich text, an image gallery, files,
  links, maps and relations. Search has class filters and recent searches. Bookmarks, share links, saving for
  offline use and several sites are included.
- Added: Editor mode. It has drafts, create (parent, then class), an edit form with field editors for the Core
  datatypes, rich text, save draft, publish with conflict handling, and discard. It also has image upload with alt
  text, locations, translations, and versions with a field diff (feature set `editorial`).
- Added: Admin mode. It has a dashboard, approvals, notifications, users (read only), cache purge and system
  status. Each screen appears only when the site offers its feature set.
- Added: sign-in with OAuth 2 and PKCE in the system browser. Sign-in with a personal API key is offered as an
  advanced option.
- Added: an offline cache. Every read is stored with its ETag and revalidated, and the cache has a size limit with
  LRU eviction. Pinned items are never evicted.
- Added: a design system from `design/tokens.json`, light and dark themes, high contrast, text size up to 200 %,
  English and German.
- Added: the white-label configuration `config/app.config.json`. The web build also reads `/app.config.json`.

Known limits are listed in the README under "Deviations from the spec". The API gaps are in spec section 18.
