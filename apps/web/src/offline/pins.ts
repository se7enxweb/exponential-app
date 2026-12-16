// SPDX-License-Identifier: GPL-2.0-or-later
// "Save offline" (spec section 8): the content's API answer as the reader requests it, its images (the configured
// alias and the thumbnail) and the first 50 children summaries go into a cache that is never evicted; the service
// worker answers from it when the network fails. Only anonymous answers are pinned.
import { useSyncExternalStore } from 'react';
import type { Content } from '@exponentialcms/client-typescript';
import type { SiteConfig } from '../config/config';
import { apiOrigin } from '../api/site';
import { readJson, writeJson } from '../lib/persist';
import { isImage } from '../lib/fields';

export const PINNED_CACHE = 'exp-pinned';

export interface OfflineEntry {
  siteId: string;
  key: string;
  contentId: number;
  locationId: number | null;
  name: string;
  bytes: number;
  fetchedAt: string;
  pinned: true;
  urls: string[];
}

const indexKey = (siteId: string) => `exp.pins.${siteId}`;
const listeners = new Set<() => void>();
const emit = () => listeners.forEach((l) => l());
const subscribe = (l: () => void) => {
  listeners.add(l);
  return () => listeners.delete(l);
};
let cacheRaw = new Map<string, { raw: string | null; list: OfflineEntry[] }>();

export function pinnedEntries(siteId: string): OfflineEntry[] {
  const raw = typeof localStorage === 'undefined' ? null : localStorage.getItem(indexKey(siteId));
  const hit = cacheRaw.get(siteId);
  if (hit && hit.raw === raw) return hit.list;
  const list = readJson<OfflineEntry[]>(indexKey(siteId), []);
  cacheRaw = new Map(cacheRaw).set(siteId, { raw, list });
  return list;
}

export function usePinned(siteId: string): OfflineEntry[] {
  return useSyncExternalStore(subscribe, () => pinnedEntries(siteId), () => []);
}

export function useIsPinned(siteId: string, contentId: number): boolean {
  return usePinned(siteId).some((e) => e.contentId === contentId);
}

/** The addresses the reader itself requests for this content, so the cached answers match its requests. */
export function readerUrls(site: SiteConfig, content: Content, aliases: string): string[] {
  const base = `${apiOrigin(site)}/api/content/v1`;
  const q = `imageAliases=${encodeURIComponent(aliases)}`;
  const urls = [`${base}/content/${content.id}?${q}`];
  const locationId = content.location?.id ?? content.mainLocationId;
  if (locationId) {
    urls.push(`${base}/locations/${locationId}?${q}`);
    urls.push(`${base}/locations/${locationId}/children?${q}&limit=25&offset=0`);
  }
  return urls;
}

export function imageUrls(content: Content, aliases: string[]): string[] {
  const out: string[] = [];
  for (const v of Object.values(content.fields)) {
    if (!isImage(v)) continue;
    for (const alias of aliases) {
      const url = v.variations.find((x) => x.alias === alias)?.url;
      if (url) out.push(url);
    }
    if (v.url && !aliases.length) out.push(v.url);
  }
  return [...new Set(out)];
}

export async function pinContent(site: SiteConfig, content: Content, pin: boolean, imageAlias: string, thumbnailAlias = 'small'): Promise<boolean> {
  if (typeof caches === 'undefined') return false;
  const cache = await caches.open(PINNED_CACHE);
  const list = pinnedEntries(site.id);
  const existing = list.find((e) => e.contentId === content.id);
  if (!pin) {
    if (existing) await Promise.all(existing.urls.map((u) => cache.delete(u, { ignoreVary: true })));
    writeJson(indexKey(site.id), list.filter((e) => e.contentId !== content.id));
    emit();
    return true;
  }
  const aliases = [thumbnailAlias, imageAlias].join(',');
  const urls = [...readerUrls(site, content, aliases), ...imageUrls(content, [imageAlias, thumbnailAlias])];
  let bytes = 0;
  const stored: string[] = [];
  for (const url of urls) {
    try {
      const response = await fetch(url, { headers: { Accept: 'application/json' }, mode: url.includes('/api/') ? 'cors' : 'no-cors' });
      if (!response.ok && response.type !== 'opaque') continue;
      const blob = await response.clone().blob();
      bytes += blob.size;
      await cache.put(url, response);
      stored.push(url);
    } catch {
      /* one missing image does not stop the pin */
    }
  }
  if (!stored.length) return false;
  const entry: OfflineEntry = {
    siteId: site.id,
    key: `content:${content.id}`,
    contentId: content.id,
    locationId: content.location?.id ?? content.mainLocationId ?? null,
    name: content.name,
    bytes,
    fetchedAt: new Date().toISOString(),
    pinned: true,
    urls: stored,
  };
  writeJson(indexKey(site.id), [entry, ...list.filter((e) => e.contentId !== content.id)]);
  emit();
  return true;
}

export async function clearPins(siteId: string) {
  if (typeof caches !== 'undefined') {
    const cache = await caches.open(PINNED_CACHE);
    await Promise.all(pinnedEntries(siteId).flatMap((e) => e.urls.map((u) => cache.delete(u, { ignoreVary: true }))));
  }
  writeJson(indexKey(siteId), []);
  emit();
}

/** Storage in use by the app, from the browser's estimate. */
export async function storageEstimate(): Promise<{ usage: number; quota: number } | null> {
  if (!navigator.storage?.estimate) return null;
  const e = await navigator.storage.estimate();
  return { usage: e.usage ?? 0, quota: e.quota ?? 0 };
}
