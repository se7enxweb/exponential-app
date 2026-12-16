#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the identity of the Windows app into Package.appxmanifest before an MSIX build (spec 14 and 20).

From config/app.config.json: the display name ("windows.displayName", default "<app.name> for Windows"), the
identity name ("windows.identity", default "<app.bundleId>.windows") and the protocols (the Windows deep-link scheme
and the shared OAuth scheme). From Directory.Build.props: the version (X.Y.Z.0, as the Store wants).
From the environment (CI secrets of the Partner Center reservation, all three or none):
IDENTITY_NAME, PUBLISHER (CN=...), PUBLISHER_NAME. Without them the package keeps the placeholder publisher,
which Partner Center refuses on purpose.

    python tool/apply_store_identity.py
"""
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))
MANIFEST = os.path.join(ROOT, "src", "Exponential.Windows", "Package.appxmanifest")
NS = {
    "": "http://schemas.microsoft.com/appx/manifest/foundation/windows10",
    "uap": "http://schemas.microsoft.com/appx/manifest/uap/windows10",
    "rescap": "http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities",
}


def main():
    config = json.load(open(os.path.join(REPO, "config", "app.config.json"), encoding="utf-8"))
    app = config.get("app", {})
    win = config.get("windows") or {}
    name = app.get("name") or "Exponential"
    bundle = app.get("bundleId") or "earth.exponential.app"
    scheme = app.get("urlScheme") or bundle
    display = win.get("displayName") or f"{name} for Windows"
    identity = os.environ.get("IDENTITY_NAME") or win.get("identity") or f"{bundle}.windows"
    deep_link = win.get("deepLinkScheme") or f"{scheme}.windows"
    with open(os.path.join(ROOT, "Directory.Build.props"), encoding="utf-8") as f:
        version = re.search(r"<Version>([0-9]+\.[0-9]+\.[0-9]+)</Version>", f.read()).group(1) + ".0"

    publisher = os.environ.get("PUBLISHER")
    publisher_name = os.environ.get("PUBLISHER_NAME")
    secrets = [os.environ.get("IDENTITY_NAME"), publisher, publisher_name]
    if any(secrets) and not all(secrets):
        sys.exit("FAIL: give all three of IDENTITY_NAME, PUBLISHER and PUBLISHER_NAME, or none")

    for prefix, uri in NS.items():
        ET.register_namespace(prefix, uri)
    tree = ET.parse(MANIFEST)
    root = tree.getroot()
    ident = root.find("Identity", NS)
    ident.set("Name", identity)
    ident.set("Version", version)
    if publisher:
        ident.set("Publisher", publisher)
    props = root.find("Properties", NS)
    props.find("DisplayName", NS).text = display
    if publisher_name:
        props.find("PublisherDisplayName", NS).text = publisher_name
    visual = root.find(".//uap:VisualElements", NS)
    visual.set("DisplayName", display)
    protocols = root.findall(".//uap:Protocol", NS)
    if len(protocols) >= 2:
        protocols[0].set("Name", deep_link)
        protocols[0].find("uap:DisplayName", NS).text = display
        protocols[1].set("Name", scheme)
    tree.write(MANIFEST, encoding="utf-8", xml_declaration=True)
    print(f"PASS: {identity} {version} \"{display}\" protocols {deep_link}, {scheme}" + (" (store identity)" if publisher else " (placeholder publisher)"))


if __name__ == "__main__":
    main()
