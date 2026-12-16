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

The release tag in the URLs (`windows-v0.1.0`) is a proposal: the repository's `v*` tags belong to the Flutter
builds, so the Windows app needs its own tag prefix or attaches its MSIX to the shared release (decision in
`store/OWNER-CHECKLIST.md`).
