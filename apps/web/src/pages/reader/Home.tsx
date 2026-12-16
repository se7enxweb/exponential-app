// SPDX-License-Identifier: GPL-2.0-or-later
// R1 Home: the site root, its hero image and its children as cards.
import { ContentCard } from '../../components/ContentCard';
import { LoadMore } from '../../components/InfiniteList';
import { CardSkeletons, EmptyState, ErrorState } from '../../components/States';
import { useChildren, useRoot } from '../../hooks/queries';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';
import { bestImageUrl, primaryImage, teaserText } from '../../lib/fields';
import { useApp } from '../../state/AppContext';

export function Home() {
  const { t } = useI18n();
  const { site, prefs } = useApp();
  const root = useRoot();
  const locationId = root.data?.location?.id ?? root.data?.mainLocationId ?? null;
  const children = useChildren(locationId);
  useDocumentTitle(site?.name ?? null);

  if (root.isError) return <div className="page"><ErrorState level={1} error={root.error} onRetry={() => void root.refetch()} /></div>;
  const hero = root.data && !prefs.dataSaver ? primaryImage(root.data) : null;
  const intro = root.data ? teaserText(root.data, 260) : null;
  const items = children.data?.pages.flatMap((p) => p.items) ?? [];

  return (
    <div className="page">
      <section className={hero ? 'hero' : 'hero hero-plain'} aria-labelledby="home-title">
        {hero ? <img src={bestImageUrl(hero.image, 1600) ?? undefined} alt="" fetchPriority="high" /> : null}
        <div className="hero-text">
          <span className="eyebrow">{site?.name}</span>
          <h1 id="home-title" className="t-display">{root.data?.name ?? <span className="sr-only">{t('common_loading')}</span>}</h1>
          {intro ? <p>{intro}</p> : null}
        </div>
      </section>
      <section aria-labelledby="home-children" className="stack">
        <h2 id="home-children" className="t-title2 section-title">{t('home_children_title')}</h2>
        {children.isPending || root.isPending ? (
          <CardSkeletons />
        ) : children.isError ? (
          <ErrorState error={children.error} onRetry={() => void children.refetch()} />
        ) : items.length === 0 ? (
          <EmptyState icon="info" title={t('home_empty_title')} />
        ) : (
          <>
            <div className="card-grid">
              {items.map((item) => <ContentCard key={item.location?.id ?? item.id} content={item} />)}
            </div>
            <LoadMore hasMore={!!children.hasNextPage} loading={children.isFetchingNextPage} onMore={() => void children.fetchNextPage()} />
          </>
        )}
      </section>
    </div>
  );
}
