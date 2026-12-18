// SPDX-License-Identifier: GPL-2.0-or-later
// End-to-end tests. "fixtures" (every push): the production build in vite preview, every site request answered from
// a recorded HAR of https://demo.exponential.earth, so CI never depends on a live server. "live" (nightly and by hand):
// the same tests read-only against the demo itself through the preview proxy. UPDATE_FIXTURES=1 re-records the HAR.
import { defineConfig, devices } from '@playwright/test';

const port = Number(process.env.E2E_PORT ?? 4173);

export default defineConfig({
  testDir: 'tests/e2e',
  timeout: 45_000,
  expect: { timeout: 10_000 },
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  workers: process.env.CI ? 2 : 1,
  reporter: process.env.CI ? [['github'], ['html', { open: 'never' }]] : [['list']],
  use: {
    baseURL: `http://localhost:${port}`,
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    locale: 'en-US',
  },
  projects: [
    { name: 'fixtures', use: { ...devices['Desktop Chrome'], serviceWorkers: 'block' }, grepInvert: /@live/, testIgnore: /pages\.spec\.ts|\.pages\.spec\.ts/ },
    { name: 'fixtures-mobile', use: { ...devices['Pixel 7'], serviceWorkers: 'block' }, grepInvert: /@live|@desktop/, testIgnore: /pages\.spec\.ts|\.pages\.spec\.ts/ },
    { name: 'live', use: { ...devices['Desktop Chrome'] }, testIgnore: /pages\.spec\.ts|\.pages\.spec\.ts/ },
    // the published demo on GitHub Pages, reading demo.exponential.earth across origins (CORS, gap G12)
    { name: 'pages', use: { ...devices['Desktop Chrome'], baseURL: process.env.PAGES_URL ?? 'https://se7enxweb.github.io/exponential-app/web/' }, testMatch: /pages\.spec\.ts|\.pages\.spec\.ts/ },
  ],
  webServer: process.argv.includes('--project=pages') ? undefined : {
    command: `npx vite build --mode e2e && npx vite preview --port ${port} --strictPort`,
    port,
    reuseExistingServer: !process.env.CI,
    timeout: 600_000,
    env: { VITE_EXP_PROXY: '1', BASE_PATH: '/' },
  },
});
