// SPDX-License-Identifier: GPL-2.0-or-later
// Signs the end-to-end account in to the demo through OAuth code + PKCE in a real browser (the site's own sign-in and
// consent pages, which a request shield guards with a browser check), exchanges the code at the token endpoint and
// writes the token answer to the file given as the first argument (mode 0600). Tokens and the password never reach
// the log: every secret is masked first. Env: DEMO_URL, DEMO_E2E_LOGIN, DEMO_E2E_PASSWORD, CLIENT_ID, REDIRECT_URI.
import { chromium } from 'playwright';
import crypto from 'node:crypto';
import fs from 'node:fs';

const out = process.argv[2];
const site = (process.env.DEMO_URL || 'https://demo.exponential.earth').replace(/\/$/, '');
const login = process.env.DEMO_E2E_LOGIN;
const password = process.env.DEMO_E2E_PASSWORD;
const clientId = process.env.CLIENT_ID || 'exponential-app';
const redirect = process.env.REDIRECT_URI || 'https://se7enxweb.github.io/exponential-app/auth.html';
if (!out || !login || !password) { console.log('FAIL: usage signin.mjs <out> with DEMO_E2E_LOGIN and DEMO_E2E_PASSWORD'); process.exit(2); }
console.log(`::add-mask::${password}`);

const b64url = (buf) => buf.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const verifier = b64url(crypto.randomBytes(48));
const challenge = b64url(crypto.createHash('sha256').update(verifier).digest());
const state = b64url(crypto.randomBytes(24));
const authorize = `${site}/oauth/authorize?` + new URLSearchParams({
  response_type: 'code', client_id: clientId, redirect_uri: redirect, state,
  code_challenge: challenge, code_challenge_method: 'S256',
  // an explicit (empty) scope: the consent form posts scope back, and a kernel that keys the consent by it refuses an
  // Authorize whose GET had no scope at all
  scope: '',
});

const browser = await chromium.launch();
const page = await browser.newPage();
let back = null;
// the redirect target is the app's own page: catch the address and answer it here, nothing is loaded from Pages
await page.route(`${new URL(redirect).origin}/**`, (route) => { back = route.request().url(); route.fulfill({ status: 200, body: 'ok' }); });
await page.goto(authorize, { waitUntil: 'networkidle' });

const waitFor = async (sel, ms = 30000) => { await page.locator(sel).first().waitFor({ timeout: ms }); };
try {
  await waitFor('input[name="Login"]');               // the browser check of the request shield passes by itself
  await page.fill('input[name="Login"]', login);
  await page.fill('input[name="Password"]', password);
  await page.click('input[name="LoginButton"]');
  for (let i = 0; i < 60 && !back; i++) {
    // a redirect to the app's page is a navigation the route above may not see: read the address too
    if (page.url().startsWith(redirect)) { back = page.url(); break; }
    if (await page.locator('input[name="AuthorizeButton"]').count()) {
      console.log('consent page: Authorize');
      await page.click('input[name="AuthorizeButton"]');
    }
    await page.waitForTimeout(1000);
  }
} catch (e) {
  console.log(`FAIL: sign-in page: ${e.message.split('\n')[0]} at ${page.url().split('?')[0]}`);
  process.exit(1);
}
await browser.close();
if (!back) { console.log('FAIL: no redirect back to the app'); process.exit(1); }
const q = new URL(back).searchParams;
if (q.get('error')) { console.log(`FAIL: authorize answered ${q.get('error')}`); process.exit(1); }
if (q.get('state') !== state) { console.log('FAIL: state does not match'); process.exit(1); }
const code = q.get('code');
console.log(`::add-mask::${code}`);

const r = await fetch(`${site}/api/auth/v1/oauth/token`, {
  method: 'POST',
  headers: { 'content-type': 'application/x-www-form-urlencoded', accept: 'application/json' },
  body: new URLSearchParams({ grant_type: 'authorization_code', client_id: clientId, code, redirect_uri: redirect, code_verifier: verifier }),
});
const token = await r.json().catch(() => ({}));
if (r.status !== 200 || !token.access_token) { console.log(`FAIL: token endpoint ${r.status} ${token.error || ''}`); process.exit(1); }
console.log(`::add-mask::${token.access_token}`);
if (token.refresh_token) console.log(`::add-mask::${token.refresh_token}`);
fs.writeFileSync(out, JSON.stringify(token), { mode: 0o600 });
console.log(`PASS: signed in as ${login} with PKCE (S256); access token for ${token.expires_in || '?'} s`);
