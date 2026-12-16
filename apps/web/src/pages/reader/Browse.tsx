// SPDX-License-Identifier: GPL-2.0-or-later
// R2 Browse: the children of a location, paginated, sortable, with the breadcrumb.
import { useParams, useSearchParams } from 'react-router';
import { Breadcrumb } from '../../components/Breadcrumb';
import { ContentRow } from '../../components/ContentCard';
import { LoadMore } from '../../components/InfiniteList';
import { EmptyState, ErrorState, TextSkeleton } from '../../components/States';
import { useChildren, useDiscovery, useLocation, useRoot, type ChildSort } from '../../hooks/queries';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';

const SORTS: ChildSort[] = ['default', 'NAME', 'PUBLISHED'];

export function Browse() {
  const { t, number } = useI18n();
  const params = useParams();
  const [search, setSearch] = useSearchParams();
  const sort = (SORTS as string[]).includes(search.get('sort') ?? '') ? (search.get('sort') as ChildSort) : 'default';
  const root = useRoot();
  const discovery = useDiscovery();
  const requested = params.locationId ? Number(params.locationId) : null;
  const locationId = requested ?? root.data?.location?.id ?? null;
  const location = useLocation(locationId);
  const children = useChildren(locationId, sort);
  const rootId = discovery.data?.session?.siteaccess?.rootNodeId ?? root.data?.location?.id ?? null;
  useDocumentTitle(location.data?.name ?? t('nav_browse'));

  if (location.isError) return <div className="page page-narrow"><ErrorState level={1} error={location.error} onRetry={() => void location.refetch()} /></div>;
  const items = children.data?.pages.flatMap((p) => p.items) ?? [];
  const total = children.data?.pages[0]?.total ?? 0;

  return (
    <div className="page page-narrow">
      {location.data && location.data.location?.id !== rootId ? <Breadcrumb content={location.data} rootId={rootId} mode="browse" /> : null}
      <div className="page-header">
        <div>
          <span className="eyebrow">{location.data?.className ?? t('nav_browse')}</span>
          <h1 className="t-title1">{location.data?.name ?? t('nav_browse')}</h1>
          {children.data ? <p className="muted t-subhead">{t('browse_count', { count: total, formatted: number(total) })}</p> : null}
        </div>
        <div role="radiogroup" aria-label={t('browse_sort_label')} className="segmented">
          {SORTS.map((s) => (
            <button
              key={s}
              type="button"
              role="radio"
              aria-checked={sort === s}
              onClick={() => {
                const next = new URLSearchParams(search);
                if (s === 'default') next.delete('sort');
                else next.set('sort', s);
                setSearch(next, { replace: true });
              }}
            >
              {t(`browse_sort_${s.toLowerCase()}`)}
            </button>
          ))}
        </div>
      </div>
      {children.isPending || location.isPending ? (
        <TextSkeleton />
      ) : children.isError ? (
        <ErrorState error={children.error} onRetry={() => void children.refetch()} />
      ) : items.length === 0 ? (
        <EmptyState icon="browse" title={t('browse_empty_title')} />
      ) : (
        <>
          <ul className="list" aria-label={t('browse_list_label', { name: location.data?.name ?? '' })}>
            {items.map((item) => <ContentRow key={item.location?.id ?? item.id} content={item} />)}
          </ul>
          <LoadMore hasMore={!!children.hasNextPage} loading={children.isFetchingNextPage} onMore={() => void children.fetchNextPage()} />
        </>
      )}
    </div>
  );
}
