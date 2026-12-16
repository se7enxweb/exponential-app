// SPDX-License-Identifier: GPL-2.0-or-later
// R4 Search: results as you type (300 ms, at least 2 characters), class filter chips, recent searches; offline it
// searches the content already read.
import { useEffect, useMemo, useRef, useState } from 'react';
import { useSearchParams } from 'react-router';
import { useQueryClient } from '@tanstack/react-query';
import type { Content, ContentPage } from '@exponentialcms/client-typescript';
import { ContentRow } from '../../components/ContentCard';
import { Icon } from '../../components/Icon';
import { LoadMore } from '../../components/InfiniteList';
import { EmptyState, ErrorState, TextSkeleton } from '../../components/States';
import { useClasses, useSearch } from '../../hooks/queries';
import { useDebounced } from '../../hooks/useDebounced';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOnline } from '../../hooks/useOnline';
import { useI18n } from '../../i18n/i18n';
import { useRecentSearches } from '../../lib/bookmarks';
import { useSite } from '../../state/AppContext';
import { searchCached } from '../../offline/localSearch';

export function Search() {
  const { t, number } = useI18n();
  const site = useSite();
  const online = useOnline();
  const client = useQueryClient();
  const [params, setParams] = useSearchParams();
  const [text, setText] = useState(params.get('q') ?? '');
  const classFilter = params.get('classes');
  const q = useDebounced(text, 300);
  const results = useSearch(online ? q : '', classFilter);
  const classes = useClasses();
  const recent = useRecentSearches(site.id);
  const input = useRef<HTMLInputElement>(null);
  useDocumentTitle(q ? t('search_title_with', { q }) : t('nav_search'));

  useEffect(() => {
    input.current?.focus();
  }, []);

  useEffect(() => {
    const next = new URLSearchParams(params);
    if (q.trim()) next.set('q', q.trim());
    else next.delete('q');
    if (next.toString() !== params.toString()) setParams(next, { replace: true });
    if (q.trim().length >= 2) recent.add(q);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [q]);

  const offlineHits = useMemo<Content[]>(() => (!online && q.trim().length >= 2 ? searchCached(client, site.id, q) : []), [online, q, client, site.id]);
  const items: Content[] = online ? (results.data?.pages.flatMap((p: ContentPage) => p.items) ?? []) : offlineHits;
  const total = online ? (results.data?.pages[0]?.total ?? 0) : offlineHits.length;
  const filterable = classes.data?.items.filter((c) => !c.identifier.startsWith('user')).slice(0, 12) ?? [];

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1 className="t-title1">{t('nav_search')}</h1>
      </div>
      <form role="search" className="stack" onSubmit={(e) => e.preventDefault()}>
        <div className="search-input">
          <Icon name="search" />
          <label htmlFor="search-q" className="sr-only">{t('search_field_label')}</label>
          <input
            ref={input}
            id="search-q"
            className="input"
            type="search"
            enterKeyHint="search"
            autoComplete="off"
            placeholder={t('search_placeholder')}
            value={text}
            onChange={(e) => setText(e.target.value)}
            aria-describedby="search-status"
          />
        </div>
        {filterable.length ? (
          <div className="chips" role="group" aria-label={t('search_class_filter_label')}>
            {filterable.map((c) => (
              <button
                key={c.identifier}
                type="button"
                className="chip"
                aria-pressed={classFilter === c.identifier}
                onClick={() => {
                  const next = new URLSearchParams(params);
                  if (classFilter === c.identifier) next.delete('classes');
                  else next.set('classes', c.identifier);
                  setParams(next, { replace: true });
                }}
              >
                {c.name}
              </button>
            ))}
          </div>
        ) : null}
      </form>
      <p id="search-status" className="sr-only" aria-live="polite">
        {q.trim().length >= 2 && !results.isFetching ? t('search_result_count', { count: total, formatted: number(total) }) : ''}
      </p>
      <div className="section" style={{ marginTop: 'var(--exp-space-2xl)' }}>
        {!online ? (
          <div className="banner banner-warning" role="status" style={{ marginBottom: 'var(--exp-space-lg)' }}>
            <Icon name="offline" />
            <span>{t('search_offline_note')}</span>
          </div>
        ) : null}
        {q.trim().length < 2 ? (
          recent.list.length ? (
            <section aria-labelledby="recent-title" className="stack">
              <div className="row" style={{ justifyContent: 'space-between' }}>
                <h2 id="recent-title" className="t-headline">{t('search_recent_title')}</h2>
                <button type="button" className="btn btn-ghost" onClick={recent.clear}>{t('search_recent_clear')}</button>
              </div>
              <div className="chips">
                {recent.list.map((r) => (
                  <button key={r} type="button" className="chip" onClick={() => setText(r)}>
                    <Icon name="versions" size={16} />{r}
                  </button>
                ))}
              </div>
            </section>
          ) : (
            <EmptyState icon="search" title={t('search_start_title')}>
              <p>{t('search_start_body')}</p>
            </EmptyState>
          )
        ) : online && results.isError ? (
          <ErrorState error={results.error} onRetry={() => void results.refetch()} />
        ) : online && results.isPending ? (
          <TextSkeleton />
        ) : items.length === 0 ? (
          <EmptyState icon="search" title={t('search_empty_title', { q })} />
        ) : (
          <>
            <p className="muted t-subhead" style={{ marginBottom: 'var(--exp-space-md)' }}>{t('search_result_count', { count: total, formatted: number(total) })}</p>
            <ul className="list" aria-label={t('search_results_label')}>
              {items.map((item) => <ContentRow key={`${item.id}-${item.location?.id ?? ''}`} content={item} />)}
            </ul>
            {online ? <LoadMore hasMore={!!results.hasNextPage} loading={results.isFetchingNextPage} onMore={() => void results.fetchNextPage()} /> : null}
          </>
        )}
      </div>
    </div>
  );
}
