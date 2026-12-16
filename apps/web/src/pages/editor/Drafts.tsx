// SPDX-License-Identifier: GPL-2.0-or-later
// E1 My drafts: drafts this app created or opened (gap G3: no server-wide "my drafts" operation).
import { Link } from 'react-router';
import { Icon } from '../../components/Icon';
import { EmptyState } from '../../components/States';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';
import { useDrafts } from '../../editor/drafts';
import { useSite } from '../../state/AppContext';

export function Drafts() {
  const { t, date } = useI18n();
  const site = useSite();
  const drafts = useDrafts(site.id);
  useDocumentTitle(t('nav_drafts'));
  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1 className="t-title1">{t('nav_drafts')}</h1>
      </div>
      <p className="muted" style={{ marginBottom: 'var(--exp-space-xl)' }}>{t('drafts_local_note')}</p>
      {drafts.length === 0 ? (
        <EmptyState icon="drafts" title={t('drafts_empty_title')}><p>{t('drafts_empty_body')}</p></EmptyState>
      ) : (
        <ul className="list">
          {drafts.map((d) => (
            <li key={`${d.contentId}-${d.version}-${d.language}`}>
              <Link className="list-row" to={`/edit/${d.contentId}/${d.version}?language=${encodeURIComponent(d.language)}`}>
                <span className="list-thumb"><Icon name={d.localOnly ? 'offline' : 'drafts'} /></span>
                <span className="list-text">
                  <strong>{d.name}</strong>
                  <span>{d.classIdentifier} · {d.language} · {date(d.modified)}</span>
                </span>
                {d.localOnly ? <span className="badge badge-warning">{t('drafts_local_only')}</span> : null}
                <Icon name="chevron" className="list-chevron" />
              </Link>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
