// SPDX-License-Identifier: GPL-2.0-or-later
/// <reference lib="webworker" />
// The service worker (spec section 8): the app shell from the precache; anonymous reads of the core REST API stale
// while revalidate; pinned content ("Save offline") from its own cache that is never evicted; images cache first.
// Requests with an Authorization header (a signed-in user) are never stored here.
import { cleanupOutdatedCaches, createHandlerBoundToURL, precacheAndRoute } from 'workbox-precaching';
import { NavigationRoute, registerRoute } from 'workbox-routing';
import { CacheFirst, NetworkFirst, StaleWhileRevalidate } from 'workbox-strategies';
import { ExpirationPlugin } from 'workbox-expiration';
import { CacheableResponsePlugin } from 'workbox-cacheable-response';

declare const self: ServiceWorkerGlobalScope & { __WB_MANIFEST: (string | { url: string; revision: string | null })[] };

const PINNED_CACHE = 'exp-pinned'; // the same name as src/offline/pins.ts

precacheAndRoute(self.__WB_MANIFEST);
cleanupOutdatedCaches();

registerRoute(new NavigationRoute(createHandlerBoundToURL(`${import.meta.env.BASE_URL}index.html`), { denylist: [/\/__exp\//, /\/oauth\/authorize/] }));

registerRoute(({ url }) => url.origin === self.location.origin && url.pathname.endsWith('/app.config.json'), new NetworkFirst({ cacheName: 'exp-config', networkTimeoutSeconds: 3 }));

const apiReads = new StaleWhileRevalidate({
  cacheName: 'exp-api',
  plugins: [new CacheableResponsePlugin({ statuses: [200] }), new ExpirationPlugin({ maxEntries: 2000, maxAgeSeconds: 30 * 24 * 3600, purgeOnQuotaError: true })],
});

registerRoute(
  ({ url, request }) => request.method === 'GET' && /\/api\/content\/v1\//.test(url.pathname) && !request.headers.has('Authorization'),
  async (options) => {
    try {
      return await apiReads.handle(options);
    } catch (error) {
      const pinned = await (await caches.open(PINNED_CACHE)).match(options.request, { ignoreVary: true, ignoreSearch: false });
      if (pinned) return pinned;
      throw error;
    }
  },
);

const images = new CacheFirst({
  cacheName: 'exp-images',
  plugins: [new CacheableResponsePlugin({ statuses: [0, 200] }), new ExpirationPlugin({ maxEntries: 1500, maxAgeSeconds: 60 * 24 * 3600, purgeOnQuotaError: true })],
});

registerRoute(
  ({ request }) => request.destination === 'image',
  async (options) => {
    const pinned = await (await caches.open(PINNED_CACHE)).match(options.request, { ignoreVary: true, ignoreSearch: false });
    return pinned ?? images.handle(options);
  },
);

self.addEventListener('message', (event) => {
  if ((event.data as { type?: string } | null)?.type === 'SKIP_WAITING') void self.skipWaiting();
});
