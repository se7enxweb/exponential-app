// SPDX-License-Identifier: GPL-2.0-or-later
// The local drafts index of spec E1 (DraftRef of section 5.3).
import { useSyncExternalStore } from 'react';
import { readJson, writeJson } from '../lib/persist';

export interface DraftRef {
  contentId: number;
  version: number;
  language: string;
  classIdentifier: string;
  name: string;
  modified: string;
  localOnly: boolean;
}

const key = (siteId: string) => `exp.drafts.${siteId}`;
const listeners = new Set<() => void>();
const subscribe = (l: () => void) => {
  listeners.add(l);
  return () => listeners.delete(l);
};
const snap = new Map<string, { raw: string | null; list: DraftRef[] }>();

export function draftsOf(siteId: string): DraftRef[] {
  const raw = localStorage.getItem(key(siteId));
  const hit = snap.get(siteId);
  if (hit && hit.raw === raw) return hit.list;
  const list = readJson<DraftRef[]>(key(siteId), []).sort((a, b) => b.modified.localeCompare(a.modified));
  snap.set(siteId, { raw, list });
  return list;
}

export function rememberDraft(siteId: string, draft: DraftRef) {
  const list = draftsOf(siteId).filter((d) => !(d.contentId === draft.contentId && d.language === draft.language));
  writeJson(key(siteId), [draft, ...list]);
  listeners.forEach((l) => l());
}

export function forgetDraft(siteId: string, contentId: number, version: number) {
  writeJson(key(siteId), draftsOf(siteId).filter((d) => !(d.contentId === contentId && d.version === version)));
  listeners.forEach((l) => l());
}

export function useDrafts(siteId: string): DraftRef[] {
  return useSyncExternalStore(subscribe, () => draftsOf(siteId), () => []);
}
