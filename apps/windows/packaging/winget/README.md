# winget (prepared, not submitted)

`manifests/e/Exponential/ExponentialForWindows/0.1.0/` holds the four manifests of the
[winget-pkgs](https://github.com/microsoft/winget-pkgs) layout for **Exponential for Windows**
(`Exponential.ExponentialForWindows`). Nothing is submitted until the owner decides (spec section 20).

Two ways, the owner chooses one:

1. **From the Microsoft Store** (no certificate needed): once the Store listing is live, `winget install` finds it in
   the `msstore` source by its Store ID; no manifest in winget-pkgs is needed.
2. **From GitHub releases**: the MSIX must be signed with a code-signing certificate the owner holds. Then fill
   `InstallerSha256` (`winget hash <file>`), `SignatureSha256` (`winget hash --msix <file>`) and `PackageFamilyName`,
   check with `winget validate --manifest <folder>`, and open a pull request to microsoft/winget-pkgs.

The WinUI app releases on its own tag line `windows-v*` (owner decision, checklist 21f); `v*` tags are the Flutter
app's. A `windows-v<version>` tag makes CI attach the zips, the MSIX upload packages and `SHA256SUMS` to its release.
