// SPDX-License-Identifier: GPL-2.0-or-later
// E2 Create: pick the parent location (tree), then the class, then the form opens on a new in-memory draft; the
// object is created on the first save. Without the "access" feature set every class is offered and the server's
// refusal is shown (spec E2).
import { useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router';
import { Icon } from '../../components/Icon';
import { ErrorState, TextSkeleton } from '../../components/States';
import { useChildren, useClasses, useLocation, useRoot } from '../../hooks/queries';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';

export function Create() {
  const { t } = useI18n();
  const navigate = useNavigate();
  const [search] = useSearchParams();
  const root = useRoot();
  const [parent, setParent] = useState<number | null>(search.get('parent') ? Number(search.get('parent')) : null);
  const parentId = parent ?? root.data?.location?.id ?? null;
  const location = useLocation(parentId);
  const children = useChildren(parentId);
  const classes = useClasses();
  const [classId, setClassId] = useState('');
  useDocumentTitle(t('nav_create'));

  return (
    <div className="page page-narrow">
      <div className="page-header"><h1 className="t-title1">{t('create_title')}</h1></div>
      <div className="stack" style={{ gap: 'var(--exp-space-3xl)' }}>
        <section aria-labelledby="create-parent" className="stack">
          <h2 id="create-parent" className="t-title3">{t('create_step_parent')}</h2>
          {location.data ? (
            <div className="row">
              <Icon name="location" />
              <strong>{location.data.name}</strong>
              {location.data.location?.parentId && location.data.location.depth > 1 ? (
                <button type="button" className="btn btn-ghost" onClick={() => setParent(location.data!.location!.parentId)}>{t('create_parent_up')}</button>
              ) : null}
            </div>
          ) : <TextSkeleton lines={1} />}
          {children.data ? (
            <ul className="list" aria-label={t('create_parent_children')}>
              {children.data.pages.flatMap((p) => p.items).map((c) => (
                <li key={c.location?.id ?? c.id}>
                  <button type="button" className="list-row" style={{ width: '100%', border: 0, background: 'none', textAlign: 'start', cursor: 'pointer' }} onClick={() => setParent(c.location?.id ?? c.mainLocationId)}>
                    <span className="list-thumb"><Icon name="browse" /></span>
                    <span className="list-text"><strong>{c.name}</strong><span>{c.className}</span></span>
                    <Icon name="chevron" className="list-chevron" />
                  </button>
                </li>
              ))}
            </ul>
          ) : null}
        </section>
        <section aria-labelledby="create-class" className="stack">
          <h2 id="create-class" className="t-title3">{t('create_step_class')}</h2>
          {classes.isError ? <ErrorState error={classes.error} onRetry={() => void classes.refetch()} /> : null}
          <div className="form-field">
            <label htmlFor="create-class-select">{t('create_class_label')}</label>
            <select id="create-class-select" className="select" value={classId} onChange={(e) => setClassId(e.target.value)} disabled={!classes.data}>
              <option value="">{t('create_class_choose')}</option>
              {(classes.data?.items ?? []).slice().sort((a, b) => a.name.localeCompare(b.name)).map((c) => (
                <option key={c.identifier} value={c.identifier}>{c.name}</option>
              ))}
            </select>
          </div>
          <div>
            <button type="button" className="btn btn-primary" disabled={!classId || !parentId} onClick={() => navigate(`/edit/new?parent=${parentId}&class=${encodeURIComponent(classId)}`)}>
              <Icon name="create" />{t('create_continue')}
            </button>
          </div>
        </section>
      </div>
    </div>
  );
}
