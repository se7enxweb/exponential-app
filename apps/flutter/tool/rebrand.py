#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the white-label configuration into the platform folders (idempotent).

Reads ../../config/app.config.json (or the path given) and sets the app name, the application/bundle ids, the URL
scheme of the OAuth redirect, the platform permissions the app needs, and renders the launcher icons from
assets/brand/app-icon.png (needs ImageMagick `magick`). Run it from apps/flutter after changing the configuration:

    python3 tool/rebrand.py [path/to/app.config.json] [--no-icons]
"""
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def p(*parts):
    return os.path.join(ROOT, *parts)


def edit(path, fn):
    with open(path, encoding="utf-8") as f:
        old = f.read()
    new = fn(old)
    if new != old:
        with open(path, "w", encoding="utf-8") as f:
            f.write(new)
        print("updated", os.path.relpath(path, ROOT))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    cfg_path = args[0] if args else p("..", "..", "config", "app.config.json")
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    app = cfg.get("app", {})
    brand = cfg.get("brand", {})
    name = app.get("name", "Exponential")
    short = app.get("shortName", name)
    bundle = app.get("bundleId", "earth.exponential.app")
    scheme = app.get("urlScheme", bundle)
    primary = brand.get("primary", "#F15A28")
    linux_id = bundle  # reverse DNS, as Flathub wants

    # --- the bundled configuration
    shutil.copyfile(cfg_path, p("assets", "config", "app.config.json"))

    # --- Android
    def android_gradle(s):
        s = re.sub(r'applicationId = "[^"]*"', f'applicationId = "{bundle}"', s)
        if "import java.util.Properties" not in s:
            s = "import java.util.Properties\n\n" + s
        if "keystoreProperties" not in s:
            s = s.replace(
                "android {",
                'val keystoreProperties = Properties().apply {\n'
                '    val f = rootProject.file("key.properties")\n'
                '    if (f.exists()) f.inputStream().use { load(it) }\n'
                '}\n\nandroid {',
                1,
            )
            s = s.replace(
                "    buildTypes {",
                "    signingConfigs {\n"
                "        if (keystoreProperties.getProperty(\"storeFile\") != null) {\n"
                "            create(\"release\") {\n"
                "                storeFile = file(keystoreProperties.getProperty(\"storeFile\"))\n"
                "                storePassword = keystoreProperties.getProperty(\"storePassword\")\n"
                "                keyAlias = keystoreProperties.getProperty(\"keyAlias\")\n"
                "                keyPassword = keystoreProperties.getProperty(\"keyPassword\")\n"
                "            }\n"
                "        }\n"
                "    }\n\n"
                "    buildTypes {",
                1,
            )
            s = s.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")',
            )
        return s

    edit(p("android", "app", "build.gradle.kts"), android_gradle)

    def manifest(s):
        s = re.sub(r'android:label="[^"]*"', f'android:label="{name}"', s, count=1)
        if "android.permission.INTERNET" not in s:
            s = s.replace(
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">',
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <uses-permission android:name="android.permission.INTERNET"/>',
                1,
            )
        block = (
            "        <!-- OAuth redirect of the sign-in (flutter_web_auth_2) -->\n"
            '        <activity android:name="com.linusu.flutter_web_auth_2.CallbackActivity" android:exported="true">\n'
            "            <intent-filter android:label=\"flutter_web_auth_2\">\n"
            '                <action android:name="android.intent.action.VIEW" />\n'
            '                <category android:name="android.intent.category.DEFAULT" />\n'
            '                <category android:name="android.intent.category.BROWSABLE" />\n'
            f'                <data android:scheme="{scheme}" />\n'
            "            </intent-filter>\n"
            "        </activity>\n"
        )
        if "CallbackActivity" in s:
            s = re.sub(r'(CallbackActivity.*?<data android:scheme=")[^"]*(" />)', rf'\g<1>{scheme}\g<2>', s, count=1, flags=re.S)
        else:
            s = s.replace("        <!-- Don't delete the meta-data below.", block + "        <!-- Don't delete the meta-data below.", 1)
        if "<queries>" in s and '<data android:scheme="https" />' not in s:
            s = s.replace(
                "    <queries>",
                "    <queries>\n"
                "        <intent>\n"
                '            <action android:name="android.intent.action.VIEW" />\n'
                '            <data android:scheme="https" />\n'
                "        </intent>",
                1,
            )
        return s

    edit(p("android", "app", "src", "main", "AndroidManifest.xml"), manifest)

    # --- iOS
    def pbx(s):
        s = re.sub(r"PRODUCT_BUNDLE_IDENTIFIER = [^;]*\.RunnerTests;", f"PRODUCT_BUNDLE_IDENTIFIER = {bundle}.RunnerTests;", s)
        s = re.sub(r"PRODUCT_BUNDLE_IDENTIFIER = (?![^;]*RunnerTests)[^;]*;", f"PRODUCT_BUNDLE_IDENTIFIER = {bundle};", s)
        return s

    edit(p("ios", "Runner.xcodeproj", "project.pbxproj"), pbx)

    def plist_set(s, key, value):
        entry = f"\t<key>{key}</key>\n\t<string>{value}</string>\n"
        if f"<key>{key}</key>" in s:
            return re.sub(rf"<key>{key}</key>\s*<string>[^<]*</string>", f"<key>{key}</key>\n\t<string>{value}</string>", s)
        return s.replace("</dict>\n</plist>", entry + "</dict>\n</plist>")

    def ios_plist(s):
        s = plist_set(s, "CFBundleDisplayName", short)
        s = plist_set(s, "CFBundleName", short)
        s = plist_set(s, "NSCameraUsageDescription", "Take a photo to upload it to your site.")
        s = plist_set(s, "NSPhotoLibraryUsageDescription", "Choose images to upload to your site.")
        if "ITSAppUsesNonExemptEncryption" not in s:
            s = s.replace("</dict>\n</plist>", "\t<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>\n</dict>\n</plist>")
        return s

    edit(p("ios", "Runner", "Info.plist"), ios_plist)

    # --- macOS
    def appinfo(s):
        s = re.sub(r"PRODUCT_NAME = .*", f"PRODUCT_NAME = {short}", s)
        s = re.sub(r"PRODUCT_BUNDLE_IDENTIFIER = .*", f"PRODUCT_BUNDLE_IDENTIFIER = {bundle}", s)
        s = re.sub(r"PRODUCT_COPYRIGHT = .*", "PRODUCT_COPYRIGHT = GPL-2.0-or-later", s)
        return s

    edit(p("macos", "Runner", "Configs", "AppInfo.xcconfig"), appinfo)

    def entitlements(s):
        for key in ("com.apple.security.network.client", "com.apple.security.files.user-selected.read-only"):
            if key not in s:
                s = s.replace("</dict>\n</plist>", f"\t<key>{key}</key>\n\t<true/>\n</dict>\n</plist>")
        return s

    for e in ("DebugProfile.entitlements", "Release.entitlements"):
        edit(p("macos", "Runner", e), entitlements)

    def macos_plist(s):
        if "CFBundleURLTypes" in s:
            return re.sub(r"(<key>CFBundleURLSchemes</key>\s*<array>\s*<string>)[^<]*", rf"\g<1>{scheme}", s)
        return s.replace(
            "</dict>\n</plist>",
            "\t<key>CFBundleURLTypes</key>\n\t<array>\n\t\t<dict>\n\t\t\t<key>CFBundleURLName</key>\n"
            f"\t\t\t<string>{bundle}</string>\n\t\t\t<key>CFBundleURLSchemes</key>\n\t\t\t<array>\n"
            f"\t\t\t\t<string>{scheme}</string>\n\t\t\t</array>\n\t\t</dict>\n\t</array>\n</dict>\n</plist>",
        )

    edit(p("macos", "Runner", "Info.plist"), macos_plist)

    # --- Linux
    edit(p("linux", "CMakeLists.txt"), lambda s: re.sub(r'set\(APPLICATION_ID "[^"]*"\)', f'set(APPLICATION_ID "{linux_id}")', s))
    edit(p("linux", "runner", "my_application.cc"), lambda s: re.sub(
        r'(gtk_header_bar_set_title\(header_bar, |gtk_window_set_title\(window, )"[^"]*"', rf'\g<1>"{name}"', s))

    # --- Windows
    def rc(s):
        for k, v in (("CompanyName", name), ("FileDescription", name), ("ProductName", name),
                     ("LegalCopyright", "GPL-2.0-or-later")):
            s = re.sub(rf'VALUE "{k}", "[^"]*"', f'VALUE "{k}", "{v}"', s)
        return s

    edit(p("windows", "runner", "Runner.rc"), rc)
    edit(p("windows", "runner", "main.cpp"), lambda s: re.sub(r'window\.Create\(L"[^"]*"', f'window.Create(L"{name}"', s))

    # --- Web
    def web_manifest(s):
        j = json.loads(s)
        j.update({"name": name, "short_name": short, "background_color": "#FFFFFF", "theme_color": primary,
                  "description": f"{name}: read, edit and run your Exponential site."})
        return json.dumps(j, indent=4, ensure_ascii=False) + "\n"

    edit(p("web", "manifest.json"), web_manifest)
    edit(p("web", "index.html"), lambda s: re.sub(r"<title>[^<]*</title>", f"<title>{name}</title>", re.sub(
        r'content="exponential_app"', f'content="{short}"', s)))

    if "--no-icons" not in sys.argv:
        icons(p("assets", "brand", "app-icon.png"))


def icons(src):
    magick = shutil.which("magick") or shutil.which("convert")
    if not magick:
        print("ImageMagick not found; icons not rendered")
        return

    def out(size, *path):
        dst = p(*path)
        subprocess.run([magick, src, "-resize", f"{size}x{size}", "-strip", dst], check=True)

    for d, s in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        out(s, "android", "app", "src", "main", "res", f"mipmap-{d}", "ic_launcher.png")
    ios = p("ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
    for f in os.listdir(ios):
        m = re.match(r"Icon-App-([\d.]+)x[\d.]+@(\d)x\.png", f)
        if m:
            size = round(float(m.group(1)) * int(m.group(2)))
            # App Store icons must not have an alpha channel
            subprocess.run([magick, src, "-resize", f"{size}x{size}", "-background", "white", "-alpha", "remove",
                            "-alpha", "off", "-strip", os.path.join(ios, f)], check=True)
    for s in (16, 32, 64, 128, 256, 512, 1024):
        out(s, "macos", "Runner", "Assets.xcassets", "AppIcon.appiconset", f"app_icon_{s}.png")
    for s in (192, 512):
        out(s, "web", "icons", f"Icon-{s}.png")
        out(s, "web", "icons", f"Icon-maskable-{s}.png")
    out(32, "web", "favicon.png")
    subprocess.run([magick, src, "-define", "icon:auto-resize=256,128,64,48,32,16",
                    p("windows", "runner", "resources", "app_icon.ico")], check=True)
    print("icons rendered")


if __name__ == "__main__":
    main()
