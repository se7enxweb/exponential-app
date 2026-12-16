// SPDX-License-Identifier: GPL-2.0-or-later
// The published demo (GitHub Pages) reads https://demo.exponential.earth from its own origin: real content, no proxy.
import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

test('the hosted web app shows the demo site', async ({ page }) => {
  const failed: string[] = [];
  page.on('requestfailed', (r) => r.url().includes('demo.exponential.earth/api') && failed.push(r.url()));
  await page.goto('./');
  await expect(page.getByRole('heading', { level: 1, name: 'Fit & Healthy' })).toBeVisible({ timeout: 20_000 });
  await expect(page.locator('.card').first()).toBeVisible();
  await page.locator('.card-title a').first().click();
  await expect(page).toHaveURL(/\/web\/location\/\d+$/);
  await expect(page.getByRole('navigation', { name: 'You are here' })).toBeVisible();
  const axe = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa', 'wcag22aa']).analyze();
  expect(axe.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical').map((v) => v.id)).toEqual([]);
  expect(failed).toEqual([]);
});

test('a deep link of the hosted app opens through the 404 page', async ({ page }) => {
  await page.goto('./location/139');
  await expect(page.getByRole('heading', { level: 1, name: /Mediterranean Diet/i })).toBeVisible({ timeout: 20_000 });
  await expect(page).toHaveURL(/\/web\/location\/139$/);
});

test('search works across origins', async ({ page }) => {
  await page.goto('./search?q=diet');
  await expect(page.getByRole('list', { name: 'Search results' }).locator('.list-row').first()).toBeVisible({ timeout: 20_000 });
});

test('the hosted About page links doc.exponential.earth and the online demos', async ({ page }) => {
  await page.goto('./about');
  await expect(page.getByRole('heading', { name: 'Documentation' })).toBeVisible({ timeout: 20_000 });
  await expect(page.locator('main').getByRole('link', { name: /doc\.exponential\.earth — Documentation/ })).toHaveAttribute('href', 'https://doc.exponential.earth');
  await expect(page.getByRole('heading', { name: 'Try it online' })).toBeVisible();
  await expect(page.getByRole('link', { name: /Exponential for the web/ })).toHaveAttribute('href', 'https://se7enxweb.github.io/exponential-app/web/');
});

test('the routes people link to answer 200, not the 404 fallback', async ({ request }) => {
  for (const route of ['about', 'search', 'browse', 'about/', 'search/', 'browse/']) {
    const response = await request.get(`./${route}`, { maxRedirects: 0 });
    expect(response.status(), route).toBe(200);
  }
});
