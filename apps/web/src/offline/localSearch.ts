// SPDX-License-Identifier: GPL-2.0-or-later
// Offline search (spec section 8): names and text of the content already in the query cache of this site.
import type { QueryClient } from '@tanstack/react-query';
import type { Content, ContentPage } from '@exponentialcms/client-typescript';
import { isRichText } from '../lib/fields';

function textOf(content: Content): string {
  const parts = [content.name, content.className];
  for (const v of Object.values(content.fields)) {
    if (typeof v === 'string') parts.push(v);
    else if (isRichText(v) && v.text) parts.push(v.text);
  }
  return parts.join(' ').toLowerCase();
}

export function matches(content: Content, q: string): boolean {
  const text = textOf(content);
  return q.toLowerCase().split(/\s+/).filter(Boolean).every((w) => text.includes(w));
}

export function searchCached(client: QueryClient, siteId: string, q: string, limit = 50): Content[] {
  const seen = new Map<number, Content>();
  const add = (c: Content) => {
    if (!seen.has(c.id) && matches(c, q)) seen.set(c.id, c);
  };
  for (const query of client.getQueryCache().getAll()) {
    const key = query.queryKey as unknown[];
    if (key[1] !== siteId) continue;
    const data = query.state.data as unknown;
    if (!data) continue;
    if (key[0] === 'children' || key[0] === 'search') {
      for (const page of (data as { pages: ContentPage[] }).pages ?? []) page.items.forEach(add);
    } else if (key[0] === 'location' || key[0] === 'content' || key[0] === 'resolve') {
      add(data as Content);
    }
    if (seen.size >= limit) break;
  }
  return [...seen.values()];
}
