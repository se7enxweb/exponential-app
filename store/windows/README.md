# Microsoft Store (MSIX)

The CI release job builds an MSIX for the Store (`exponential-app-<version>-windows-store.msix`) with the
[msix](https://pub.dev/packages/msix) tool in store mode. A Store package is signed by Microsoft at submission, so
it needs no certificate of ours.

Values the package uses (from the Partner Center reservation; the placeholders are replaced in CI from secrets):

| Field | Source |
|---|---|
| Display name | `Exponential` (reserved name in Partner Center) |
| Identity name | Partner Center > Product identity > Package/Identity/Name (`MSIX_IDENTITY_NAME`) |
| Publisher | Partner Center > Product identity > Package/Identity/Publisher (`MSIX_PUBLISHER`, `CN=...`) |
| Publisher display name | Partner Center > Product identity > PublisherDisplayName (`MSIX_PUBLISHER_NAME`) |
| Capabilities | `internetClient`, `picturesLibrary` |
| Protocol | `earth.exponential.app` (the OAuth redirect scheme) |

Without the three secrets the job builds a test package with placeholder identity, which Partner Center refuses.
That is on purpose: the real identity exists only after the owner reserves the name.
