#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Turns the cross-compiled app into a Haiku package (.hpkg) with Haiku's own host tools, on Linux.

    python3 apps/haiku/tool/package.py --binary build/Exponential --pre build/Exponential.pre \\
        --hosttools <dir of the haiku-toolchains-ubuntu host tools> --out dist [--arch x86_64]

Steps: the resources (rdef -> rc -> xres into the binary: signature, version, the deep-link scheme, the bookmark
type, the vector icon in the brand color), the Locale Kit catalogs (collectcatkeys -> en.catkeys, German from
locales/de.json -> linkcatkeys), the package tree (apps/, data/locale/catalogs/, the Deskbar entry, the license) and
"package create". Prints PASS/FAIL per step and stops at the first failure.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))
sys.path.insert(0, os.path.join(ROOT, 'tool'))
import hvif_icon  # noqa: E402


def step(name, command, env):
    result = subprocess.run(command, env=env, capture_output=True, text=True)
    if result.returncode != 0:
        print('FAIL %s: %s\n%s%s' % (name, ' '.join(command), result.stdout, result.stderr))
        sys.exit(1)
    print('PASS %s' % name)
    return result.stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--binary', required=True)
    parser.add_argument('--pre', required=True)
    parser.add_argument('--hosttools', required=True)
    parser.add_argument('--out', required=True)
    parser.add_argument('--arch', default='x86_64')
    parser.add_argument('--config', default=os.path.join(REPO, 'config', 'app.config.json'))
    parser.add_argument('--tree-only', action='store_true', help='stop at the package tree (the HaikuPorts recipe installs it)')
    args = parser.parse_args()

    with open(os.path.join(ROOT, 'VERSION'), encoding='utf-8') as f:
        version = f.read().strip()
    with open(args.config, encoding='utf-8') as f:
        config = json.load(f)
    app = config.get('app', {})
    name = app.get('name', 'Exponential')
    bundle = app.get('bundleId', 'earth.exponential.app')
    scheme = app.get('urlScheme', 'earth.exponential.app') + '.haiku'
    signature = config.get('haiku', {}).get('signature') or 'application/x-vnd.%s.haiku' % bundle
    leaf = signature.split('/', 1)[1]
    primary = config.get('brand', {}).get('primary', '#F15A28')
    holder = app.get('copyrightHolder', 'Exponential Foundation and 7x')
    major, minor, patch = (version.split('.') + ['0', '0'])[:3]

    tools = os.path.abspath(args.hosttools)
    env = dict(os.environ)
    env['LD_LIBRARY_PATH'] = tools + (':' + env['LD_LIBRARY_PATH'] if env.get('LD_LIBRARY_PATH') else '')
    tool = lambda name: os.path.join(tools, name)  # noqa: E731

    work = os.path.abspath(os.path.join(args.out, 'work'))
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)

    # Resources
    with open(os.path.join(ROOT, 'data', 'Exponential.rdef.in'), encoding='utf-8') as f:
        rdef = f.read()
    for key, value in {
        'EXP_SIGNATURE': signature, 'EXP_VERSION_MAJOR': major, 'EXP_VERSION_MINOR': minor,
        'EXP_VERSION_PATCH': patch, 'EXP_VERSION': version, 'EXP_APP_NAME': name, 'EXP_COPYRIGHT': holder,
        'EXP_URL_SCHEME': scheme, 'EXP_BUNDLE_ID': bundle,
    }.items():
        rdef = rdef.replace('@%s@' % key, value)
    start = rdef.index('resource vector_icon {')
    end = rdef.index('};\n', start) + 3
    rdef = rdef[:start] + hvif_icon.rdef_block(hvif_icon.hvif(primary)) + rdef[end:]
    rdef_path = os.path.join(work, 'Exponential.rdef')
    with open(rdef_path, 'w', encoding='utf-8') as f:
        f.write(rdef)
    binary = os.path.join(work, name)
    shutil.copy2(args.binary, binary)
    rsrc = os.path.join(work, 'Exponential.rsrc')
    step('rc (resources)', [tool('rc'), '-o', rsrc, rdef_path], env)
    step('xres (resources into the app)', [tool('xres'), '-o', binary, rsrc], env)
    listing = step('the app carries its signature', [tool('xres'), '-l', binary], env)
    if 'MIMS' not in listing and 'BEOS:APP_SIG' not in listing:
        print('FAIL the resources of %s have no application signature:\n%s' % (binary, listing))
        sys.exit(1)

    # Catalogs (Locale Kit)
    en_keys = os.path.join(work, 'en.catkeys')
    de_keys = os.path.join(work, 'de.catkeys')
    step('collectcatkeys', [tool('collectcatkeys'), '-s', leaf, '-o', en_keys, args.pre], env)
    with open(en_keys, encoding='utf-8') as f:
        count = len([line for line in f.read().split('\n')[1:] if line])
    if count < 100:
        print('FAIL collectcatkeys found only %d strings in %s' % (count, args.pre))
        sys.exit(1)
    print('PASS %d strings in the English catalog' % count)
    step('German catalog keys', [sys.executable, os.path.join(ROOT, 'tool', 'catalog_strings.py'), '--catkeys',
        en_keys, '--write', de_keys, '--signature', leaf], env)

    # Package tree
    tree = os.path.join(work, 'package')
    catalogs = os.path.join(tree, 'data', 'locale', 'catalogs', leaf)
    os.makedirs(os.path.join(tree, 'apps'))
    os.makedirs(catalogs)
    os.makedirs(os.path.join(tree, 'data', 'deskbar', 'menu', 'Applications'))
    docs = os.path.join(tree, 'documentation', 'packages', 'exponential_app')
    os.makedirs(docs)
    shutil.copy2(binary, os.path.join(tree, 'apps', name))
    os.chmod(os.path.join(tree, 'apps', name), 0o755)
    for language, keys in (('en', en_keys), ('de', de_keys)):
        step('linkcatkeys %s' % language, [tool('linkcatkeys'), '-o', os.path.join(catalogs, language + '.catalog'),
            '-s', leaf, '-l', language, keys], env)
    os.symlink('../../../../apps/' + name, os.path.join(tree, 'data', 'deskbar', 'menu', 'Applications', name))
    shutil.copy2(os.path.join(REPO, 'LICENSE'), os.path.join(docs, 'LICENSE'))
    shutil.copy2(os.path.join(ROOT, 'README.md'), os.path.join(docs, 'README.md'))

    if args.tree_only:
        print('PASS the package tree is %s' % tree)
        return 0

    # "package create" checks that each license is a system license, in the directory compiled into the host
    # tools (the data/system/data of the Haiku tree they were built from). That path does not exist here: it is
    # made, with the license of this package, so the check finds it.
    data_dir = None
    for library in sorted(os.listdir(tools)):
        if not library.endswith(".so") and library != "package":
            continue
        with open(os.path.join(tools, library), "rb") as f:
            blob = f.read()
        for found in re.finditer(rb"/[\x21-\x7e]*/data/system/data", blob):
            data_dir = found.group(0).decode()
            break
        if data_dir:
            break
    if data_dir:
        licenses = os.path.join(data_dir, "licenses")
        try:
            os.makedirs(licenses, exist_ok=True)
            shutil.copy2(os.path.join(REPO, "LICENSE"), os.path.join(licenses, "GNU GPL v2"))
            print("PASS license directory of the host tools: %s" % licenses)
        except OSError as error:
            print("FAIL cannot make %s: %s (run with sudo rights for that path)" % (licenses, error))
            sys.exit(1)

    package_name = 'exponential_app'
    info = '\n'.join([
        'name\t\t\t%s' % package_name,
        'version\t\t\t%s-1' % version,
        'architecture\t%s' % args.arch,
        'summary\t\t\t"Read, edit and administer Exponential CMS sites"',
        'description\t\t"The native Haiku app for any site of Exponential 6.0.15 or later with its headless API '
        'switched on: browse the content tree, read rich text, images, search, bookmarks and an offline store; '
        'edit drafts with native field editors; site health, notifications and cache in admin mode."',
        'packager\t\t"7x <https://se7enx.com>"',
        'vendor\t\t\t"7x"',
        'licenses {\n\t"GNU GPL v2"\n}',
        'copyrights {\n\t"1998-2026 %s"\n}' % holder,
        'provides {\n\t%s = %s-1\n\tapp:%s = %s\n}' % (package_name, version, name.replace(' ', '_'), version),
        'requires {\n\thaiku >= r1~beta5\n}',
        'urls {\n\t"https://github.com/se7enxweb/exponential-app"\n}',
        '',
    ])
    with open(os.path.join(tree, '.PackageInfo'), 'w', encoding='utf-8') as f:
        f.write(info)
    os.makedirs(args.out, exist_ok=True)
    hpkg = os.path.abspath(os.path.join(args.out, '%s-%s-1-%s.hpkg' % (package_name, version, args.arch)))
    if os.path.exists(hpkg):
        os.remove(hpkg)
    step('package create', [tool('package'), 'create', '-C', tree, hpkg], env)
    contents = step('package list', [tool('package'), 'list', '-p', hpkg], env)
    for expected in ('apps/' + name, '%s/de.catalog' % leaf, 'data/deskbar/menu/Applications/' + name):
        if expected not in contents:
            print('FAIL %s is not in the package:\n%s' % (expected, contents))
            sys.exit(1)
    print(contents)
    print('PASS %s' % hpkg)
    return 0


if __name__ == '__main__':
    sys.exit(main())
