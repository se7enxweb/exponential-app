// SPDX-License-Identifier: GPL-2.0-or-later
// Reader mode against the demo site (read-only): R1–R5, S1 basics, accessibility, text scaling, EN/DE, light/dark.
import { expect, expectAccessible, noHorizontalOverflow, setPrefs, test } from './helpers';

test.describe('reader', () => {
  test('home shows the site root and its children', async ({ page }) => {
    await page.goto('/');
    await expect(page.getByRole('heading', { level: 1, name: 'Fit & Healthy' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Explore' })).toBeVisible();
    await expect(page.locator('.card').first()).toBeVisible();
    expect(await page.locator('.card').count()).toBeGreaterThan(3);
    await expect(page).toHaveTitle(/Exponential/);
    await expectAccessible(page, 'home light');
  });

  test('home is accessible in dark mode', async ({ page }) => {
    await setPrefs(page, { theme: 'dark' });
    await page.goto('/');
    await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
    await expect(page.locator('.card').first()).toBeVisible();
    await expectAccessible(page, 'home dark');
  });

  test('a card opens the content with breadcrumb and fields', async ({ page }) => {
    await page.goto('/');
    const first = page.locator('.card-title a').first();
    const name = (await first.textContent())!.trim();
    await first.click();
    await expect(page.getByRole('heading', { level: 1, name })).toBeVisible();
    await expect(page.getByRole('navigation', { name: 'You are here' })).toBeVisible();
    await expect(page).toHaveURL(/\/location\/\d+$/);
    await expectAccessible(page, 'content');
  });

  test('an article renders rich text, image and actions', async ({ page }) => {
    await page.goto('/location/139');
    await expect(page.getByRole('heading', { level: 1, name: /Mediterranean Diet/i })).toBeVisible();
    await expect(page.locator('.prose p').first()).toBeVisible();
    await expect(page.getByRole('button', { name: 'Share' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Open on the site' })).toHaveAttribute('href', /^https:\/\/demo\.exponential\.earth\//);
    // external links of the body open outside the app
    const external = page.locator('.prose a[target="_blank"]').first();
    if (await external.count()) await expect(external).toHaveAttribute('rel', /noopener/);
    await expectAccessible(page, 'article');
  });

  test('browse lists children and sorts', async ({ page }) => {
    await page.goto('/browse');
    await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
    const rows = page.locator('.list-row');
    await expect(rows.first()).toBeVisible();
    await page.getByRole('radio', { name: 'Name' }).click();
    await expect(page).toHaveURL(/sort=NAME/);
    await expect(rows.first()).toBeVisible();
    await expectAccessible(page, 'browse');
  });

  test('search finds content and remembers the search', async ({ page }) => {
    await page.goto('/search');
    await page.getByRole('searchbox', { name: 'Search the site' }).fill('diet');
    await expect(page.getByRole('list', { name: 'Search results' }).locator('.list-row').first()).toBeVisible();
    await expect(page).toHaveURL(/q=diet/);
    await page.getByRole('searchbox', { name: 'Search the site' }).fill('');
    await expect(page.getByRole('heading', { name: 'Recent searches' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'diet' })).toBeVisible();
    await expectAccessible(page, 'search');
  });

  test('a bookmark appears in Saved', async ({ page }) => {
    await page.goto('/location/139');
    await page.getByRole('button', { name: 'Bookmark' }).click();
    await expect(page.getByRole('button', { name: 'Bookmarked' })).toHaveAttribute('aria-pressed', 'true');
    await page.goto('/saved');
    await expect(page.getByRole('link', { name: /Mediterranean Diet/i })).toBeVisible();
  });

  test('a deep link to a URL alias resolves in the app', async ({ page }) => {
    await page.goto('/path/healthy-eating');
    await expect(page.getByRole('heading', { level: 1, name: 'Healthy eating' })).toBeVisible();
  });

  test('unknown content says it is not found', async ({ page }) => {
    await page.goto('/location/999999');
    await expect(page.getByRole('alert')).toContainText('Not found');
  });

  test('"/" opens search from anywhere @desktop', async ({ page }) => {
    await page.goto('/location/139');
    await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
    await page.locator('body').press('/');
    await expect(page).toHaveURL(/\/search$/);
    await expect(page.getByRole('searchbox')).toBeFocused();
  });
});

test.describe('settings', () => {
  test('German and dark theme apply at once', async ({ page }) => {
    await page.goto('/settings');
    await page.getByLabel('App language').selectOption('de');
    await expect(page.getByRole('heading', { level: 1, name: 'Einstellungen' })).toBeVisible();
    await expect(page.locator('html')).toHaveAttribute('lang', 'de');
    await page.getByRole('radio', { name: 'Dunkel' }).click();
    await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Entdecken' })).toBeVisible();
    await expectAccessible(page, 'home de dark');
  });

  test('settings page is accessible', async ({ page }) => {
    await page.goto('/settings');
    await expect(page.getByRole('heading', { name: 'Sites' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Help & documentation' })).toBeVisible();
    await expect(page.locator('#help').getByRole('link', { name: /doc\.exponential\.earth — Documentation/ })).toHaveAttribute('href', 'https://doc.exponential.earth');
    await expectAccessible(page, 'settings');
  });
});

test.describe('text size 200%', () => {
  for (const path of ['/', '/location/139', '/search', '/settings']) {
    test(`no horizontal scrolling at 200% on ${path}`, async ({ page }) => {
      await setPrefs(page, { textScale: 2 });
      await page.goto(path);
      await expect(page.getByRole('heading', { level: 1 }).first()).toBeVisible();
      await noHorizontalOverflow(page);
    });
  }
});

test.describe('editor and admin without sign-in', () => {
  test('editor routes ask to sign in', async ({ page }) => {
    await page.goto('/edit/drafts');
    await expect(page.getByRole('heading', { name: 'Sign in to edit' })).toBeVisible();
    await page.getByRole('link', { name: 'Sign in' }).last().click();
    await expect(page.getByRole('heading', { level: 1, name: /Sign in to/ })).toBeVisible();
    await expectAccessible(page, 'sign in');
  });
});

test.describe('about (S2)', () => {
  test('shows version, copyright, license text and support links', async ({ page }) => {
    await page.goto('/about');
    await expect(page.getByRole('heading', { level: 1, name: 'Exponential' })).toBeVisible();
    await expect(page.getByText('Built on the Exponential App')).toBeVisible();
    await expect(page.getByText(/Copyright \(C\) 1998 - \d{4} Exponential Foundation and 7x and contributors/)).toBeVisible();
    await page.getByText('Show the license text').click();
    await expect(page.locator('.license-text')).toContainText('GNU GENERAL PUBLIC LICENSE');
    await expect(page.getByRole('link', { name: /Forum/ })).toHaveAttribute('href', 'https://share.exponential.earth');
    await expect(page.getByRole('heading', { name: 'Documentation' })).toBeVisible();
    await expect(page.locator('main').getByRole('link', { name: /doc\.exponential\.earth — Documentation/ })).toHaveAttribute('href', 'https://doc.exponential.earth');
    await expect(page.getByRole('link', { name: /Headless contract guide/ })).toHaveAttribute('href', 'https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md');
    await expect(page.locator('#about-docs ~ ul').getByRole('link', { name: /eZpedia/ })).toHaveAttribute('href', 'https://ezpedia.exponential.earth');
    await expect(page.getByRole('link', { name: /OAuth for apps guide/ })).toHaveAttribute('href', 'https://doc.exponential.earth/exphelp/viewer/headless/authentication.md');
    await expect(page.getByRole('heading', { name: 'Try it online' })).toBeVisible();
    await expect(page.getByRole('link', { name: /^Web app/ })).toHaveAttribute('href', 'https://se7enxweb.github.io/exponential-app/web/');
    await expect(page.getByRole('link', { name: /^Flutter web app/ })).toHaveAttribute('href', 'https://se7enxweb.github.io/exponential-app/');
    await expectAccessible(page, 'about');
  });
});

test.describe('add-site link', () => {
  test('a site already in the list is recognized', async ({ page }) => {
    await page.goto('/add-site?url=https%3A%2F%2Fdemo.exponential.earth');
    await expect(page.getByRole('heading', { level: 1, name: 'Add a site' })).toBeVisible();
    await expect(page.getByText('Exponential Demo is already in your list.')).toBeVisible();
    await expectAccessible(page, 'add-site');
  });
});
