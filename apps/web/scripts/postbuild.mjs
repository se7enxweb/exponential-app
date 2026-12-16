#!/usr/bin/env node
// SPDX-License-Identifier: GPL-2.0-or-later
// After the build: 404.html (GitHub Pages serves it for deep links, the app routes them) and licenses.txt, the
// licenses of every package shipped in the bundle (spec S1 About).
import { copyFileSync, readFileSync, writeFileSync, existsSync, readdirSync, mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const app = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const dist = join(app, 'dist');
copyFileSync(join(dist, 'index.html'), join(dist, '404.html'));
// the routes people link to directly answer 200 on a static host: <route>.html (GitHub Pages serves it for /<route>)
// and <route>/index.html (for /<route>/); the app reads the path and routes in the browser
const ROUTES = ['about', 'search', 'browse', 'saved', 'settings', 'signin', 'add-site', 'admin'];
for (const route of ROUTES) {
  copyFileSync(join(dist, 'index.html'), join(dist, `${route}.html`));
  mkdirSync(join(dist, route), { recursive: true });
  copyFileSync(join(dist, 'index.html'), join(dist, route, 'index.html'));
}

const pkg = JSON.parse(readFileSync(join(app, 'package.json'), 'utf8'));
const seen = new Map();
const visit = (name) => {
  if (seen.has(name)) return;
  const dir = join(app, 'node_modules', name);
  if (!existsSync(join(dir, 'package.json'))) return;
  const meta = JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'));
  const licenseFile = readdirSync(dir).find((f) => /^(licen[cs]e|copying)(\.|$)/i.test(f));
  seen.set(name, { version: meta.version, license: meta.license ?? 'UNKNOWN', text: licenseFile ? readFileSync(join(dir, licenseFile), 'utf8').trim() : '' });
  for (const dep of Object.keys(meta.dependencies ?? {})) visit(dep);
};
for (const dep of Object.keys(pkg.dependencies)) visit(dep);
const out = [
  `${pkg.name} ${pkg.version}: ${pkg.license}. Source: https://github.com/se7enxweb/exponential-app`,
  '',
  'This app ships the following packages:',
  '',
];
for (const [name, info] of [...seen.entries()].sort()) {
  out.push('='.repeat(78), `${name} ${info.version} (${info.license})`, '='.repeat(78), info.text || '(no license file in the package)', '');
}
writeFileSync(join(dist, 'licenses.txt'), out.join('\n'));
console.log(`PASS: 404.html, ${ROUTES.length} route pages, licenses.txt (${seen.size} packages)`);
