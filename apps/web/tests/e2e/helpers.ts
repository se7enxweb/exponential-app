// SPDX-License-Identifier: GPL-2.0-or-later
import { test as base, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { fileURLToPath } from 'node:url';

/** One recorded HAR per test (tests/fixtures/har/<file>--<title>.har), shared by the desktop and mobile projects. */
function harFor(titlePath: string[]): string {
  const slug = titlePath.join(' ').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 120);
  return fileURLToPath(new URL(`../fixtures/har/${slug}.har`, import.meta.url));
}

/** Answers every request to the site from the recorded HAR (or records it, UPDATE_FIXTURES=1); live: no stubs. */
export const test = base.extend<{ site: void }>({
  site: [
    async ({ page }, use, info) => {
      if (info.project.name !== 'live') {
        await page.routeFromHAR(harFor(info.titlePath), { url: '**/__exp/**', update: process.env.UPDATE_FIXTURES === '1', updateContent: 'embed', notFound: 'abort' });
        // images the answers link on the site itself: not part of the fixtures, never fetched in CI
        if (process.env.UPDATE_FIXTURES !== '1') await page.route(/^https:\/\/demo\.exponential\.earth\//, (route) => route.abort());
      }
      await use();
    },
    { auto: true },
  ],
});

export { expect };

/** No serious or critical axe violations (WCAG 2.2 AA rules). */
export async function expectAccessible(page: Page, context = '') {
  const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  const serious = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  expect(serious.map((v) => `${context} ${v.id}: ${v.nodes.map((n) => n.target.join(' ')).slice(0, 3).join(' | ')}`)).toEqual([]);
}

export async function noHorizontalOverflow(page: Page) {
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(1);
}

export async function setPrefs(page: Page, prefs: Record<string, unknown>) {
  await page.addInitScript((p) => localStorage.setItem('exp.prefs', JSON.stringify(p)), prefs);
}
