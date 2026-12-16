# Linux desktop apps: owner checklist (Flathub and Snap Store)

What the owner does by hand before the KDE app (`apps/kde`) and the GNOME app (`apps/gnome`) appear on Flathub and
in the Snap Store. Nothing here has been submitted: the manifests are ready, the accounts, names and reviews are
yours. The Flutter app keeps its own listing (`store/flatpak`, `store/snap`, [store/OWNER-CHECKLIST.md](../OWNER-CHECKLIST.md)).

| | KDE | GNOME | Flutter (for comparison) |
|---|---|---|---|
| Flathub id | `earth.exponential.AppKde` | `earth.exponential.AppGnome` | `earth.exponential.app` |
| Snap name | `exponential-app-kde` | `exponential-app-gnome` | `exponential-app` |
| Manifest | `apps/kde/packaging/flatpak/earth.exponential.AppKde.json` | `apps/gnome/packaging/flatpak/` | `store/flatpak/` |
| Snapcraft | `apps/kde/packaging/snap/snapcraft.yaml` | `apps/gnome/packaging/snap/snapcraft.yaml` | `store/snap/` |
| Runtime | `org.kde.Platform` 6.11 | `org.gnome.Platform` 51 | `org.gnome.Platform` 48 |

## A. Decisions first

1. **Three Linux listings or one?** Flathub and the Snap Store accept several apps of one publisher, but reviewers
   ask why. Suggested answer: the KDE and GNOME apps are the native desktop editions (Kirigami, libadwaita), the
   Flutter build is the cross-platform edition. If only one should be public, keep the other manifests in the
   repository and do not register their names.
2. **The ids above are permanent** once published (Flathub app id, Snap name). Change them now or never
   (`-DEXP_APP_ID=` for KDE, the Meson option `app_id` for GNOME).
3. **OAuth clients on each site** (spec 6, gap G2): the desktop apps use the redirect `earth.exponential.app:/oauth/callback`
   (the same public client `exponential-app` as the mobile apps). The optional loopback sign-in uses exactly
   `http://127.0.0.1:47913/oauth/callback`; the kernel compares the address as an exact string, so that needs its
   own client id. Note: [store/OWNER-CHECKLIST.md](../OWNER-CHECKLIST.md) item 3 writes `http://localhost:47913/...`;
   the desktop apps send `127.0.0.1` (RFC 8252 recommends the IP literal). Register the one the apps send.

## B. Flathub (both apps)

4. **Domain verification.** Flathub verifies `earth.exponential.*` ids through
   `https://exponential.earth/.well-known/org.flathub.VerifiedApps.txt` (one line per app, the token Flathub shows
   after the first build). That is a change on our web server: your approval.
5. **Screenshots.** The metainfo files point to `store/linux/screenshots/kde-*.png` and `gnome-*.png` on the main
   branch. CI writes them from the stand-in site (`kde-screenshots` artifact of the "Linux KDE app" workflow);
   commit the reviewed images to `store/linux/screenshots/` before submitting. Flathub wants real UI at 16:9 or
   similar, no device frames.
6. **Review the metainfo**: summary, description (EN + DE), OARS (both declare `oars-1.1` with no attributes; the
   apps show whatever content the chosen site publishes, so decide whether a rating such as user-generated content
   applies), branding colors, release notes, `developer id="com.se7enx"`.
   `flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest <file>` and
   `appstreamcli validate --pedantic` must pass.
7. **Permissions** to justify in the review:
   - KDE: `--talk-name=org.kde.kwalletd6` and `--talk-name=org.freedesktop.secrets` (the sign-in is stored in the
     user's wallet; QtKeychain does not use the secret portal yet).
   - GNOME: none beyond the defaults (libsecret stores the sign-in through the secret portal).
   - Both: `--share=network` (the sites), no filesystem access (file choosers go through the portal).
8. **Submit**: fork `flathub/flathub`, branch `new-pr`, add the manifest with the source changed from
   `"type": "dir"` to `"type": "git"` + `"tag": "v<version>"` + `"commit": "<sha>"` of a release of this repository
   (a pushed tag is permanent: release first, then point the manifest at it). Open the pull request and answer the
   review. One pull request per app.
9. After acceptance: `flathub/earth.exponential.AppKde` (and `…AppGnome`) are repositories you maintain; each
   release is a pull request there that bumps tag and commit.

5a. **Icons**: both apps install the masters of `design/brand/` (`mark.svg`, `app-icon-512.png`); a white-label
   build replaces that folder.

## C. Snap Store (both apps)

10. An **Ubuntu One** account for the publisher; `snapcraft login`.
11. Register the names: `snapcraft register exponential-app-kde` and `snapcraft register exponential-app-gnome`.
12. Build from the repository root: `cp apps/kde/packaging/snap/snapcraft.yaml . && snapcraft` (LXD or Multipass), then try it with
    `sudo snap install --dangerous exponential-app-kde_*.snap`. Check: sign-in returns to the app
    (`password-manager-service` must be connected: `sudo snap connect exponential-app-kde:password-manager-service`),
    the D-Bus name of the single instance (`dbus-exponential` slot) is accepted.
13. Upload to edge only: `snapcraft upload --release=edge exponential-app-kde_*.snap`. The
    `password-manager-service` plug needs a **manual review** (auto-connection request in the forum,
    https://forum.snapcraft.io, category "store-requests"): ask for auto-connect with the reason "stores the OAuth
    sign-in of the user's own sites in the keyring".
14. Store listing: icon `design/brand/app-icon-512.png`, screenshots from `store/linux/screenshots/`, categories
    Productivity / Development, license GPL-2.0-or-later, contact = the issues page.
15. The GNOME snap is `grade: devel` (edge/beta only); change it to `stable` in
    `apps/gnome/packaging/snap/snapcraft.yaml` for the first stable release. The KDE snap is `grade: stable`.
16. Promote to stable when ready. Without the `password-manager-service` connection a strict snap cannot store a
    sign-in (no secret portal in strict confinement): reading works, signing in does not persist.

## D. Every release

17. Raise `apps/kde/VERSION`, the `version` of `apps/gnome/meson.build`, the GNOME metainfo `<release>` and both snap
    `version` fields to the same number in one commit, then push the tag `linux-v<version>` on main (the Linux tag
    line; `v*` is the Flutter app). The workflow "Linux release" checks that every field matches the tag, builds
    both Flatpak bundles and both snaps and creates one GitHub release with SHA256SUMS. A pushed tag and a created
    release are permanent. Then the Flathub pull requests and `snapcraft upload`.
