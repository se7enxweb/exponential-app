// SPDX-License-Identifier: GPL-2.0-or-later
// R5 Saved: bookmarks (local) and the content saved for offline reading.
import { useState } from 'react';
import { Link } from 'react-router';
import { Icon } from '../../components/Icon';
import { EmptyState } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';
import { useBookmarks } from '../../lib/bookmarks';
import { clearPins, pinnedEntries, usePinned } from '../../offline/pins';
import { useSite } from '../../state/AppContext';

export function Saved() {
  const { t, date, bytes } = useI18n();
  const site = useSite();
  const toast = useToast();
  const [tab, setTab] = useState<'bookmarks' | 'offline'>('bookmarks');
  const bookmarks = useBookmarks(site.id);
  const pins = usePinned(site.id);
  useDocumentTitle(t('nav_saved'));

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1 className="t-title1">{t('nav_saved')}</h1>
        <div role="tablist" aria-label={t('saved_tabs_label')} className="segmented">
          {(['bookmarks', 'offline'] as const).map((k) => (
            <button key={k} id={`tab-${k}`} type="button" role="tab" aria-selected={tab === k} aria-controls={`panel-${k}`} aria-pressed={tab === k} onClick={() => setTab(k)}>
              {t(`saved_tab_${k}`)}
            </button>
          ))}
        </div>
      </div>
      {tab === 'bookmarks' ? (
        <section id="panel-bookmarks" role="tabpanel" aria-labelledby="tab-bookmarks">
          {bookmarks.list.length === 0 ? (
            <EmptyState icon="bookmark" title={t('saved_bookmarks_empty_title')}>
              <p>{t('saved_bookmarks_empty_body')}</p>
            </EmptyState>
          ) : (
            <ul className="list">
              {bookmarks.list.map((b) => (
                <li key={b.contentId} className="row" style={{ flexWrap: 'nowrap' }}>
                  <Link className="list-row" style={{ flex: 1 }} to={b.locationId ? `/location/${b.locationId}` : `/content/${b.contentId}`}>
                    <span className="list-thumb"><Icon name="bookmarked" /></span>
                    <span className="list-text">
                      <strong>{b.name}</strong>
                      <span>{t('saved_added', { date: date(b.addedAt) })}{b.className ? ` · ${b.className}` : ''}</span>
                    </span>
                  </Link>
                  <button type="button" className="icon-btn" aria-label={t('saved_remove_named', { name: b.name })} onClick={() => { bookmarks.remove(b.contentId); toast(t('content_bookmark_removed')); }}>
                    <Icon name="discard" />
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>
      ) : (
        <section id="panel-offline" role="tabpanel" aria-labelledby="tab-offline" className="stack">
          {pins.length === 0 ? (
            <EmptyState icon="download" title={t('saved_offline_empty_title')}>
              <p>{t('saved_offline_empty_body')}</p>
            </EmptyState>
          ) : (
            <>
              <div className="row" style={{ justifyContent: 'space-between' }}>
                <p className="muted">{t('saved_offline_total', { size: bytes(pins.reduce((s, p) => s + p.bytes, 0)), count: pins.length })}</p>
                <button type="button" className="btn btn-ghost btn-danger" onClick={() => void clearPins(site.id).then(() => toast(t('saved_offline_cleared')))}>
                  {t('saved_offline_remove_all')}
                </button>
              </div>
              <ul className="list">
                {pinnedEntries(site.id).map((p) => (
                  <li key={p.contentId}>
                    <Link className="list-row" to={p.locationId ? `/location/${p.locationId}` : `/content/${p.contentId}`}>
                      <span className="list-thumb"><Icon name="offline" /></span>
                      <span className="list-text">
                        <strong>{p.name}</strong>
                        <span>{bytes(p.bytes)} · {t('saved_fetched', { date: date(p.fetchedAt) })}</span>
                      </span>
                      <Icon name="chevron" className="list-chevron" />
                    </Link>
                  </li>
                ))}
              </ul>
            </>
          )}
        </section>
      )}
    </div>
  );
}
