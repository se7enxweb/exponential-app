# Microsoft Store: Exponential for Windows (WinUI)

A separate Store product next to the Flutter Windows build (which keeps `earth.exponential.app` and the display name
"Exponential"). Proposed identity:

| Field | Value |
|---|---|
| Reserved name | **Exponential for Windows** (de: "Exponential für Windows") |
| Package identity name | from Partner Center after the reservation (proposal: `earth.exponential.app.windows`); CI secret `MSIX_WINUI_IDENTITY_NAME` |
| Publisher | `CN=...` from Partner Center; CI secret `MSIX_WINUI_PUBLISHER` |
| Publisher display name | from Partner Center; CI secret `MSIX_WINUI_PUBLISHER_NAME` |
| Protocols | `earth.exponential.app.windows` (deep links), `earth.exponential.app` (sign-in redirect, shared) |
| Capabilities | `internetClient`, `runFullTrust` (a WinUI 3 desktop app; it reaches the loopback sign-in redirect) |
| Languages | en-US, de-DE |
| Category | Productivity |
| Privacy | "Data not collected"; policy https://github.com/se7enxweb/exponential-app/blob/main/docs/privacy.md |

Listing texts (proposal): `en-US/listing.json`, `de-DE/listing.json`.

CI (`.github/workflows/windows-winui.yml`) builds `*.msixupload` for x64 and ARM64 on every push. Without the three
secrets the package carries the placeholder publisher `CN=Exponential`, which Partner Center refuses: that is on
purpose, the real identity exists only after the owner reserves the name. Microsoft signs Store packages at
submission. `tool/apply_store_identity.py` writes the identity, display name, protocols and version into
`Package.appxmanifest` (white label: from `config/app.config.json`, key `windows`).

Owner steps (to be listed in `store/OWNER-CHECKLIST.md`, section D):

1. Reserve the name "Exponential for Windows" in Partner Center as a new app (not a new package of "Exponential").
2. Copy Package/Identity/Name, Publisher and PublisherDisplayName into the three secrets above.
3. Age rating (IARC), privacy policy URL, the listing texts of this folder, screenshots from a CI build.
4. Upload the `.msixupload` of a CI run of `main` (x64 and ARM64 in one submission).
