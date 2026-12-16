// SPDX-License-Identifier: GPL-2.0-or-later
// R3 Content: title, meta line, the fields through their renderers, actions, and the children of a container.
import { useMemo, useState } from 'react';
import { Link, useParams } from 'react-router';
import type { Content, Image } from '@exponentialcms/client-typescript';
import { availableModes } from '../../api/discovery';
import { Breadcrumb } from '../../components/Breadcrumb';
import { ContentCard } from '../../components/ContentCard';
import { FieldView } from '../../components/FieldView';
import { Icon } from '../../components/Icon';
import { LoadMore } from '../../components/InfiniteList';
import { Lightbox } from '../../components/Lightbox';
import { RichText } from '../../components/RichText';
import { ErrorState, TextSkeleton } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useChildren, useContentById, useDiscovery, useLocation, useResolvePath, useRoot } from '../../hooks/queries';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';
import { useBookmarks } from '../../lib/bookmarks';
import { articleParts, bestImageUrl, fieldKind, humanize, isImage, srcSet } from '../../lib/fields';
import { useApp, useSite } from '../../state/AppContext';
import { pinContent, useIsPinned } from '../../offline/pins';

function useContentFromRoute() {
  const params = useParams();
  const locationId = params.locationId ? Number(params.locationId) : null;
  const contentId = params.contentId ? Number(params.contentId) : null;
  const path = params['*'] !== undefined && !locationId && !contentId ? `/${params['*']}` : null;
  const byLocation = useLocation(locationId);
  const byId = useContentById(contentId);
  const byPath = useResolvePath(path);
  return locationId !== null ? byLocation : contentId !== null ? byId : byPath;
}

export function ContentView() {
  const query = useContentFromRoute();
  if (query.isError) return <div className="page page-narrow"><ErrorState level={1} error={query.error} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) return <div className="page page-narrow"><TextSkeleton lines={10} /></div>;
  return <Article content={query.data} />;
}

function Article({ content }: { content: Content }) {
  const { t, date } = useI18n();
  const site = useSite();
  const { config, session, prefs } = useApp();
  const toast = useToast();
  const root = useRoot();
  const discovery = useDiscovery();
  const bookmarks = useBookmarks(site.id);
  const pinned = useIsPinned(site.id, content.id);
  const [gallery, setGallery] = useState<number | null>(null);
  const parts = useMemo(() => articleParts(content), [content]);
  const locationId = content.location?.id ?? content.mainLocationId ?? null;
  const children = useChildren(locationId);
  const rootId = discovery.data?.session?.siteaccess?.rootNodeId ?? root.data?.location?.id ?? null;
  const modes = availableModes(discovery.data, !!session, config.modes);
  useDocumentTitle(parts.metadata?.title || content.name, parts.metadata?.description ?? null);

  const images = useMemo(() => {
    const list: { image: Image; label: string }[] = [];
    for (const [name, value] of Object.entries(content.fields)) if (isImage(value) && value.url && name !== 'teaser_image') list.push({ image: value, label: humanize(name) });
    return list;
  }, [content]);
  const openImage = (image: Image) => setGallery(Math.max(0, images.findIndex((i) => i.image === image)));
  const bookmarked = bookmarks.isBookmarked(content.id);
  const childItems = children.data?.pages.flatMap((p) => p.items) ?? [];

  const share = async () => {
    const url = content.url ?? site.baseUrl;
    if (navigator.share) {
      try {
        await navigator.share({ title: content.name, url });
        return;
      } catch (e) {
        if ((e as DOMException).name === 'AbortError') return;
      }
    }
    await navigator.clipboard?.writeText(url);
    toast(t('content_link_copied'));
  };

  return (
    <div className="page">
      <article className="article" lang={content.language ? content.language.slice(0, 2) : undefined}>
        {content.location && content.location.id !== rootId ? <Breadcrumb content={content} rootId={rootId} /> : null}
        <header className="article-header">
          <span className="eyebrow">{content.className}</span>
          <h1 className="t-display">{content.name}</h1>
          <div className="article-meta">
            {content.published ? <span>{t('content_published', { date: date(content.published) })}</span> : null}
            {content.modified && content.modified !== content.published ? <span>{t('content_modified', { date: date(content.modified) })}</span> : null}
            {content.languages.length > 1 ? <span>{t('content_languages', { count: content.languages.length })}</span> : null}
            {content.location?.hidden ? <span className="badge badge-warning"><Icon name="hide" size={14} />{t('content_hidden_badge')}</span> : null}
          </div>
          <div className="article-actions">
            {config.features.share ? (
              <button type="button" className="btn" onClick={() => void share()}>
                <Icon name="share" />{t('content_share')}
              </button>
            ) : null}
            {config.features.bookmarks ? (
              <button
                type="button"
                className="btn"
                aria-pressed={bookmarked}
                onClick={() => {
                  const now = bookmarks.toggle({ contentId: content.id, locationId, name: content.name, classIdentifier: content.classIdentifier, className: content.className });
                  toast(now ? t('content_bookmark_added') : t('content_bookmark_removed'));
                }}
              >
                <Icon name={bookmarked ? 'bookmarked' : 'bookmark'} />
                {bookmarked ? t('content_bookmarked') : t('content_bookmark')}
              </button>
            ) : null}
            {config.features.offline ? (
              <button
                type="button"
                className="btn"
                aria-pressed={pinned}
                onClick={() => {
                  void pinContent(site, content, !pinned, config.media.imageAlias).then(
                    (ok) => toast(ok ? (pinned ? t('offline_unpinned') : t('offline_pinned')) : t('offline_pin_failed')),
                  );
                }}
              >
                <Icon name={pinned ? 'success' : 'download'} />
                {pinned ? t('offline_saved') : t('offline_save')}
              </button>
            ) : null}
            {content.url ? (
              <a className="btn btn-ghost" href={content.url} target="_blank" rel="noopener noreferrer">
                <Icon name="openExternal" />{t('content_open_in_browser')}
              </a>
            ) : null}
            {modes.editor ? (
              <Link className="btn btn-primary" to={`/edit/${content.id}/current`}>
                <Icon name="edit" />{t('content_edit')}
              </Link>
            ) : null}
            {modes.editor ? (
              <Link className="btn btn-ghost" to={`/edit/${content.id}/versions`}>
                <Icon name="versions" />{t('content_manage')}
              </Link>
            ) : null}
          </div>
        </header>
        {parts.image && !prefs.dataSaver ? (
          <figure className="article-figure">
            <button type="button" onClick={() => openImage(parts.image!.image)} aria-label={t('gallery_open', { name: parts.image.image.alt || content.name })}>
              <img
                src={bestImageUrl(parts.image.image, 1440) ?? undefined}
                srcSet={srcSet(parts.image.image)}
                sizes="(min-width: 760px) 720px, 100vw"
                alt={parts.image.image.alt ?? ''}
                width={parts.image.image.width ?? undefined}
                height={parts.image.image.height ?? undefined}
                fetchPriority="high"
              />
            </button>
            {parts.image.image.alt ? <figcaption>{parts.image.image.alt}</figcaption> : null}
          </figure>
        ) : null}
        {parts.lead?.value.html ? <RichText html={parts.lead.value.html} className="lead prose" /> : null}
        {parts.rest.map(([name, value]) =>
          prefs.dataSaver && fieldKind(value) === 'image' ? null : <FieldView key={name} name={name} value={value} onOpenImage={openImage} />,
        )}
      </article>
      {childItems.length > 0 ? (
        <section className="section" aria-labelledby="children-title">
          <div className="page-header">
            <h2 id="children-title" className="t-title2">{t('content_children_title')}</h2>
            {locationId ? <Link className="btn btn-ghost" to={`/browse/${locationId}`}><Icon name="browse" />{t('content_browse_children')}</Link> : null}
          </div>
          <div className="card-grid">
            {childItems.map((item) => <ContentCard key={item.location?.id ?? item.id} content={item} />)}
          </div>
          <LoadMore hasMore={!!children.hasNextPage} loading={children.isFetchingNextPage} onMore={() => void children.fetchNextPage()} />
        </section>
      ) : null}
      {gallery !== null && images.length ? <Lightbox images={images} index={gallery} onClose={() => setGallery(null)} /> : null}
    </div>
  );
}
