// SPDX-License-Identifier: GPL-2.0-or-later
// Editor proof against the demo through the published web app: sign in (OAuth + PKCE on the site's own pages), open
// content, edit, save, discard, and land back on the content. Runs only with DEMO_E2E_LOGIN, DEMO_E2E_PASSWORD and
// DEMO_E2E_NODE (repository secrets: the test account and the one location it may edit); it writes a draft of that
// content and removes it again, and never publishes.
import { test, expect } from '@playwright/test';

const login = process.env.DEMO_E2E_LOGIN;
const password = process.env.DEMO_E2E_PASSWORD;
const locationId = process.env.DEMO_E2E_NODE;

test.skip(!login || !password || !locationId, 'needs DEMO_E2E_LOGIN, DEMO_E2E_PASSWORD and DEMO_E2E_NODE');

test('sign in, edit, save, discard and leave the editor', async ({ page }) => {
  test.setTimeout(180_000);
  page.on('dialog', (d) => void d.accept());
  await page.goto('./signin?return=%2Flocation%2F' + locationId);
  await page.getByRole('button', { name: /Continue to demo\.exponential\.earth/ }).click();
  await page.locator('input[name="Login"]').waitFor({ timeout: 60_000 });
  await page.fill('input[name="Login"]', login!);
  await page.fill('input[name="Password"]', password!);
  await page.click('input[name="LoginButton"]');
  // compare the host: the authorize address itself names se7enxweb.github.io in its redirect_uri
  for (let i = 0; i < 60 && new URL(page.url()).host !== 'se7enxweb.github.io'; i++) {
    const authorize = page.getByRole('button', { name: 'Authorize', exact: true });
    if (await authorize.count()) await authorize.click();
    await page.waitForTimeout(1000);
  }
  await expect(page).toHaveURL(new RegExp(`/web/location/${locationId}$`), { timeout: 60_000 });

  const edit = page.getByRole('link', { name: 'Edit', exact: true });
  await expect(edit).toBeVisible({ timeout: 30_000 });
  await edit.click();
  // the first single-line text field of the class (a folder's Name, an article's Title)
  const title = page.locator('form input[type="text"]').first();
  await expect(title).toBeVisible({ timeout: 30_000 });
  await title.fill(`${await title.inputValue()} (app check)`);

  await page.getByRole('button', { name: 'Save draft' }).click();
  await expect(page.locator('.toast').last()).toContainText(/Draft saved|Saved on this device/, { timeout: 30_000 });

  await page.getByRole('button', { name: 'Discard' }).click();
  await expect(page.locator('.toast').last()).toContainText(/discarded/i, { timeout: 30_000 });
  await expect(page).toHaveURL(/\/web\/content\/\d+$/);
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
  await expect(page.getByRole('heading', { level: 1 })).not.toContainText('(app check)');
});
