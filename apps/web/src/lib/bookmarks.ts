// SPDX-License-Identifier: GPL-2.0-or-later
// Local bookmarks and recent searches, per site (spec R4, R5 and section 5.3 Bookmark).
import { useCallback, useSyncExternalStore } from 'react';
import { readJson, writeJson } from './persist';

export interface Bookmark {
  siteId: string;
  contentId: number;
  locationId: number | null;
  name: string;
  classIdentifier: string;
  className?: string;
  addedAt: string;
  serverId?: string | null;
}

const listeners = new Set<() => void>();
const emit = () => listeners.forEach((l) => l());
const subscribe = (l: () => void) => {
  listeners.add(l);
  const onStorage = (e: StorageEvent) => {
    if (e.key?.startsWith('exp.bookmarks.') || e.key?.startsWith('exp.recent.')) l();
  };
  window.addEventListener('storage', onStorage);
  return () => {
    listeners.delete(l);
    window.removeEventListener('storage', onStorage);
  };
};

const snapshots = new Map<string, { raw: string | null; value: unknown }>();
function snapshot<T>(key: string, fallback: T): T {
  const raw = localStorage.getItem(key);
  const cached = snapshots.get(key);
  if (cached && cached.raw === raw) return cached.value as T;
  const value = raw === null ? fallback : readJson<T>(key, fallback);
  snapshots.set(key, { raw, value });
  return value;
}

const EMPTY: never[] = [];

export function useBookmarks(siteId: string) {
  const key = `exp.bookmarks.${siteId}`;
  const list = useSyncExternalStore(subscribe, () => snapshot<Bookmark[]>(key, EMPTY), () => EMPTY);
  const isBookmarked = useCallback((contentId: number) => list.some((b) => b.contentId === contentId), [list]);
  const toggle = useCallback(
    (b: Omit<Bookmark, 'siteId' | 'addedAt'>) => {
      const current = readJson<Bookmark[]>(key, []);
      const next = current.some((x) => x.contentId === b.contentId)
        ? current.filter((x) => x.contentId !== b.contentId)
        : [{ ...b, siteId, addedAt: new Date().toISOString() }, ...current];
      writeJson(key, next);
      emit();
      return next.some((x) => x.contentId === b.contentId);
    },
    [key, siteId],
  );
  const remove = useCallback(
    (contentId: number) => {
      writeJson(key, readJson<Bookmark[]>(key, []).filter((x) => x.contentId !== contentId));
      emit();
    },
    [key],
  );
  return { list, isBookmarked, toggle, remove };
}

export const RECENT_MAX = 20;

export function addRecent(list: string[], q: string): string[] {
  const term = q.trim();
  if (term.length < 2) return list;
  return [term, ...list.filter((x) => x.toLowerCase() !== term.toLowerCase())].slice(0, RECENT_MAX);
}

export function useRecentSearches(siteId: string) {
  const key = `exp.recent.${siteId}`;
  const list = useSyncExternalStore(subscribe, () => snapshot<string[]>(key, EMPTY), () => EMPTY);
  const add = useCallback(
    (q: string) => {
      writeJson(key, addRecent(readJson<string[]>(key, []), q));
      emit();
    },
    [key],
  );
  const clear = useCallback(() => {
    writeJson(key, []);
    emit();
  }, [key]);
  return { list, add, clear };
}
