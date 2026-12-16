// SPDX-License-Identifier: GPL-2.0-or-later
import { defineConfig, loadEnv } from 'vite';
import react from '@vitejs/plugin-react';
import { VitePWA } from 'vite-plugin-pwa';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

// BASE_PATH: where the app is served (/ by default; /exponential-app/web/ on GitHub Pages).
// EXP_PROXY_TARGET: in dev and preview, /__exp/* is passed to this site, so a browser on localhost reads a site that
// sends no CORS headers. The app uses it for the site whose baseUrl equals the target (VITE_EXP_PROXY=1).
export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '');
  const base = env.BASE_PATH ?? '/';
  const proxyTarget = env.EXP_PROXY_TARGET ?? 'https://demo.exponential.earth';
  const config = JSON.parse(readFileSync(resolve(import.meta.dirname, '../../config/app.config.json'), 'utf8')) as {
    app: { name: string; shortName?: string };
    brand?: { primary?: string };
  };
  const proxy = {
    '/__exp': {
      target: proxyTarget,
      changeOrigin: true,
      secure: true,
      rewrite: (p: string) => p.replace(/^\/__exp/, ''),
    },
  };
  return {
    base,
    define: {
      __APP_VERSION__: JSON.stringify(JSON.parse(readFileSync(resolve(import.meta.dirname, 'package.json'), 'utf8')).version as string),
      __APP_COMMIT__: JSON.stringify(env.GITHUB_SHA?.slice(0, 7) ?? 'local'),
      __EXP_PROXY_TARGET__: JSON.stringify(env.VITE_EXP_PROXY === '1' ? proxyTarget : ''),
    },
    server: { proxy, fs: { allow: ['../..'] } },
    preview: { proxy },
    build: { target: 'es2022', sourcemap: true, chunkSizeWarningLimit: 600 },
    plugins: [
      react(),
      VitePWA({
        registerType: 'prompt',
        injectRegister: false,
        includeAssets: ['favicon.svg', 'icons/*.png'],
        manifest: {
          id: base,
          name: config.app.name,
          short_name: config.app.shortName ?? config.app.name,
          description: 'Read, edit and run the content of any Exponential site.',
          start_url: base,
          scope: base,
          display: 'standalone',
          display_override: ['window-controls-overlay', 'standalone'],
          theme_color: config.brand?.primary ?? '#1F5FD6',
          background_color: '#FFFFFF',
          categories: ['productivity', 'news', 'business'],
          icons: [
            { src: 'icons/icon-192.png', sizes: '192x192', type: 'image/png' },
            { src: 'icons/icon-512.png', sizes: '512x512', type: 'image/png' },
            { src: 'icons/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
          ],
        },
        strategies: 'injectManifest',
        srcDir: 'src',
        filename: 'sw.ts',
        injectManifest: { globPatterns: ['**/*.{js,css,html,svg,png,woff2}'] },
        devOptions: { enabled: false },
      }),
    ],
    test: {
      globals: true,
      environment: 'jsdom',
      setupFiles: ['./tests/unit/setup.ts'],
      include: ['tests/unit/**/*.test.{ts,tsx}', 'src/**/*.test.{ts,tsx}'],
      css: false,
    },
  };
});
