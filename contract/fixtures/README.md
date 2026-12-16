# Recorded API answers

Answers of the public demo site (`https://demo.exponential.earth`, anonymous, core contract `/api/content/v1`),
recorded 2026-12-16, for tests that must not depend on a live server:

| File | Request |
|---|---|
| `version.json` | `GET /version` |
| `resolve-root.json` | `GET /resolve?path=/&imageAliases=small,large` |
| `children-97.json` | `GET /locations/97/children?imageAliases=small,large&limit=6` |
| `location-170.json` | `GET /locations/170?imageAliases=small,large` (a recipe with rich text and images) |
