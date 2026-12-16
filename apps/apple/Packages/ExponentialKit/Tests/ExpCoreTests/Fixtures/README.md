# Recorded answers

Anonymous, read-only answers of `https://demo.exponential.earth` (Exponential 6.0.15, the public demo site),
recorded 2026-12-16 with plain `curl`:

| File | Request |
|---|---|
| version.json | `GET /api/content/v1/version` |
| resolve_root.json | `GET /api/content/v1/resolve?path=/` |
| children_root.json | `GET /api/content/v1/locations/97/children?limit=10` |
| location_article.json | `GET /api/content/v1/locations/105` |
| search_running.json | `GET /api/content/v1/search?q=running&limit=5` |
| problem_notfound.json | `GET /api/content/v1/locations/999999` (404) |
| problem_forbidden.json | `GET /api/content/v1/classes` anonymously (403, SchemaAccess) |
| graphql_session_anonymous.json | `POST /api/graphql` with the Session query of contract/graphql/session.graphql |

They move to the shared `contract/fixtures/` of the repository once it exists.
