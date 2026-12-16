// SPDX-License-Identifier: GPL-2.0-or-later
// The core REST contract (/api/content/v1) through the generated client, one instance per site.
import { createContentApi, type ContentApi } from '@exponentialcms/client-typescript';
import type { SiteConfig } from '../config/config';
import { createAuthFetch } from './authFetch';
import { apiOrigin } from './site';

const cache = new Map<string, ContentApi>();
let drift: { served: string; generated: string } | null = null;

export function schemaDrift() {
  return drift;
}

export function contentApi(site: SiteConfig): ContentApi {
  const key = `${site.id}|${site.baseUrl}|${site.siteaccess ?? ''}`;
  let api = cache.get(key);
  if (!api) {
    const authFetch = createAuthFetch(site);
    api = createContentApi({
      baseUrl: apiOrigin(site),
      fetch: (input, init) => authFetch(input, init),
      onSchemaDrift: (served, generated) => {
        // a newer kernel contract: the app keeps working on the fields it knows; About shows it
        drift = { served, generated };
      },
    });
    cache.set(key, api);
  }
  return api;
}
