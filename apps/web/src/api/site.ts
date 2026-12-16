// SPDX-License-Identifier: GPL-2.0-or-later
import type { SiteConfig } from '../config/config';

/**
 * The address the browser talks to for a site. In dev and preview builds made with VITE_EXP_PROXY=1, a site whose
 * baseUrl is the proxy target is read through the same-origin proxy /__exp (the site sends no CORS headers for
 * localhost). Everywhere else the site's own address.
 */
export function apiOrigin(site: Pick<SiteConfig, 'baseUrl'>): string {
  const base = site.baseUrl.replace(/\/+$/, '');
  if (__EXP_PROXY_TARGET__ && base === __EXP_PROXY_TARGET__.replace(/\/+$/, '') && typeof window !== 'undefined') {
    return `${window.location.origin}/__exp`;
  }
  return base;
}

/** The site's own public address (share links, sign-in page): never the proxy. */
export function publicOrigin(site: Pick<SiteConfig, 'baseUrl'>): string {
  return site.baseUrl.replace(/\/+$/, '');
}

export function slugFromUrl(url: string): string {
  return new URL(url).host.replace(/^www\./, '').replace(/[^a-z0-9]+/gi, '-').replace(/^-|-$/g, '').toLowerCase();
}
