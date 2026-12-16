// SPDX-License-Identifier: GPL-2.0-or-later
// Reader queries (spec section 5.2). Keys carry the site and who reads (spec section 8: site + request + user), so
// sites and sessions never mix; only anonymous answers are kept across reloads (meta.persist).
import { keepPreviousData, useInfiniteQuery, useQuery } from '@tanstack/react-query';
import type { Content, ContentPage } from '@exponentialcms/client-typescript';
import { contentApi } from '../api/content';
import { discover, type Discovery } from '../api/discovery';
import { toAppError } from '../api/errors';
import { useApp, useSite } from '../state/AppContext';

export const PAGE_SIZE = 25;

function useReader() {
  const site = useSite();
  const { session, config } = useApp();
  const who = session ? `u:${session.user?.id ?? session.accessToken.slice(-6)}` : 'anon';
  return { site, who, persist: !session, aliases: [config.media.thumbnailAlias, config.media.imageAlias].join(',') };
}

const wrap = async <T,>(p: Promise<T>) => {
  try {
    return await p;
  } catch (e) {
    throw toAppError(e);
  }
};

export function useDiscovery() {
  const { site, who } = useReader();
  return useQuery<Discovery>({
    queryKey: ['discovery', site.id, who],
    queryFn: ({ signal }) => discover(site, signal),
    staleTime: 30 * 60 * 1000,
    refetchInterval: 30 * 60 * 1000,
    meta: { persist: false },
  });
}

export function useRoot() {
  const { site, who, persist, aliases } = useReader();
  return useQuery<Content>({
    queryKey: ['resolve', site.id, who, '/'],
    queryFn: ({ signal }) => wrap(contentApi(site).resolvePath({ path: '/', imageAliases: aliases }, { signal })),
    meta: { persist },
  });
}

export function useLocation(locationId: number | null) {
  const { site, who, persist, aliases } = useReader();
  return useQuery<Content>({
    queryKey: ['location', site.id, who, locationId],
    queryFn: ({ signal }) => wrap(contentApi(site).getLocation({ locationId: locationId!, imageAliases: aliases }, { signal })),
    enabled: locationId !== null && Number.isFinite(locationId),
    meta: { persist },
  });
}

export function useContentById(contentId: number | null) {
  const { site, who, persist, aliases } = useReader();
  return useQuery<Content>({
    queryKey: ['content', site.id, who, contentId],
    queryFn: ({ signal }) => wrap(contentApi(site).getContent({ contentId: contentId!, imageAliases: aliases }, { signal })),
    enabled: contentId !== null && Number.isFinite(contentId),
    meta: { persist },
  });
}

export function useResolvePath(path: string | null) {
  const { site, who, persist, aliases } = useReader();
  return useQuery<Content>({
    queryKey: ['resolve', site.id, who, path],
    queryFn: ({ signal }) => wrap(contentApi(site).resolvePath({ path: path!, imageAliases: aliases }, { signal })),
    enabled: !!path,
    meta: { persist },
  });
}

export type ChildSort = 'default' | 'NAME' | 'PUBLISHED';

export function useChildren(locationId: number | null, sort: ChildSort = 'default') {
  const { site, who, persist, aliases } = useReader();
  return useInfiniteQuery<ContentPage>({
    queryKey: ['children', site.id, who, locationId, sort],
    initialPageParam: 0,
    queryFn: ({ pageParam, signal }) =>
      wrap(
        contentApi(site).listChildren(
          {
            locationId: locationId!,
            limit: PAGE_SIZE,
            offset: pageParam as number,
            imageAliases: aliases,
            ...(sort === 'NAME' ? { sort: 'NAME' as const, order: 'ASC' as const } : sort === 'PUBLISHED' ? { sort: 'PUBLISHED' as const, order: 'DESC' as const } : {}),
          },
          { signal },
        ),
      ),
    getNextPageParam: (last) => (last.offset + last.items.length < last.total && last.items.length > 0 ? last.offset + last.items.length : undefined),
    enabled: locationId !== null && Number.isFinite(locationId),
    meta: { persist },
  });
}

export function useSearch(q: string, classIdentifier: string | null) {
  const { site, who, aliases } = useReader();
  return useInfiniteQuery<ContentPage>({
    queryKey: ['search', site.id, who, q, classIdentifier],
    initialPageParam: 0,
    queryFn: ({ pageParam, signal }) =>
      wrap(contentApi(site).search({ q, limit: PAGE_SIZE, offset: pageParam as number, imageAliases: aliases, ...(classIdentifier ? { class: classIdentifier } : {}) }, { signal })),
    getNextPageParam: (last) => (last.offset + last.items.length < last.total && last.items.length > 0 ? last.offset + last.items.length : undefined),
    enabled: q.trim().length >= 2,
    placeholderData: keepPreviousData,
    meta: { persist: false },
  });
}

export function useClasses() {
  const { site, who } = useReader();
  return useQuery({
    queryKey: ['classes', site.id, who],
    queryFn: ({ signal }) => wrap(contentApi(site).listClasses(undefined, { signal })),
    staleTime: 60 * 60 * 1000,
    retry: false,
    meta: { persist: false },
  });
}
