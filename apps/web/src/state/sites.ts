// SPDX-License-Identifier: GPL-2.0-or-later
// The list of sites (spec section 7): the configured ones, then the ones the user added (when allowed).
import type { AppConfig, SiteConfig } from '../config/config';

export interface SitesState {
  userSites: SiteConfig[];
  currentId: string | null;
  order: string[];
}

export function allSites(config: AppConfig, state: SitesState): SiteConfig[] {
  const list = [...config.sites.list, ...(config.sites.allowUserSites ? state.userSites.filter((u) => !config.sites.list.some((c) => c.id === u.id)) : [])];
  if (!state.order.length) return list;
  const rank = (id: string) => {
    const i = state.order.indexOf(id);
    return i < 0 ? Number.MAX_SAFE_INTEGER : i;
  };
  return [...list].sort((a, b) => rank(a.id) - rank(b.id));
}

export function currentSite(config: AppConfig, state: SitesState): SiteConfig | null {
  const sites = allSites(config, state);
  return sites.find((s) => s.id === state.currentId) ?? sites.find((s) => s.id === config.sites.default) ?? sites[0] ?? null;
}

/** Normalizes what a user typed into an https site address; http only in dev builds. */
export function normalizeSiteUrl(input: string, allowHttp = import.meta.env.DEV): string | null {
  let text = input.trim();
  if (!text) return null;
  if (!/^[a-z]+:\/\//i.test(text)) text = `https://${text}`;
  let url: URL;
  try {
    url = new URL(text);
  } catch {
    return null;
  }
  if (url.protocol !== 'https:' && !(allowHttp && url.protocol === 'http:')) return null;
  const path = url.pathname.replace(/\/+$/, '').replace(/\/api\/content\/v\d+$/, '');
  return `${url.protocol}//${url.host}${path}`;
}

export function uniqueSiteId(base: string, taken: string[]): string {
  let id = base || 'site';
  let n = 2;
  while (taken.includes(id)) id = `${base}-${n++}`;
  return id;
}
