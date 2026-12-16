// SPDX-License-Identifier: GPL-2.0-or-later
// A5 Cache: status and purge (everything, or by cache tags) after a confirmation that says exactly what is purged.
import { useState } from 'react';
import { ErrorState, TextSkeleton } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOperation, useOperationMutation } from '../../hooks/useOperation';
import { useI18n } from '../../i18n/i18n';
import { Icon } from '../../components/Icon';
import { SetMissing } from './SetMissing';

const TAG = /^[a-z][a-z0-9_:-]{0,63}$/;

export function Cache() {
  const { t } = useI18n();
  const toast = useToast();
  const status = useOperation<Record<string, unknown>>('cache.status');
  const purge = useOperationMutation<{ http?: string; responses?: string }>('cache.purge', ['cache.status']);
  const [tags, setTags] = useState('');
  useDocumentTitle(t('nav_cache'));
  if (!status.available && !status.discoveryPending) return <SetMissing set="cache" />;
  const list = tags.split(/[\s,]+/).filter(Boolean);
  const invalid = list.filter((x) => !TAG.test(x));
  const run = (all: boolean) => {
    const what = all ? t('admin_cache_confirm_all') : t('admin_cache_confirm_tags', { tags: list.join(', ') });
    if (!window.confirm(what)) return;
    purge.mutate({ body: all ? { all: true } : { tags: list } }, { onSuccess: () => toast(t('admin_cache_purged')), onError: () => toast(t('error_server_message')) });
  };
  return (
    <div className="page page-narrow">
      <div className="page-header"><h1 className="t-title1">{t('nav_cache')}</h1></div>
      <section className="stack" aria-labelledby="cache-status">
        <h2 id="cache-status" className="t-title3">{t('admin_cache_status')}</h2>
        {status.isError ? <ErrorState error={status.error} /> : !status.data ? <TextSkeleton lines={3} /> : (
          <div className="settings-group">
            <dl className="facts settings-item" style={{ display: 'grid' }}>
              {Object.entries(status.data).map(([k, v]) => (
                <div key={k} style={{ display: 'contents' }}>
                  <dt>{k}</dt>
                  <dd>{typeof v === 'object' && v !== null ? Object.entries(v as Record<string, unknown>).map(([a, b]) => `${a}: ${typeof b === 'object' ? JSON.stringify(b) : String(b)}`).join(' · ') : String(v)}</dd>
                </div>
              ))}
            </dl>
          </div>
        )}
      </section>
      <section className="stack section" aria-labelledby="cache-purge">
        <h2 id="cache-purge" className="t-title3">{t('admin_cache_purge')}</h2>
        <div className="form-field">
          <label htmlFor="cache-tags">{t('admin_cache_tags')}</label>
          <input id="cache-tags" className="input" value={tags} onChange={(e) => setTags(e.target.value)} placeholder="c329, l331" aria-invalid={invalid.length > 0} aria-describedby="cache-tags-help" />
          <span id="cache-tags-help" className={invalid.length ? 'form-error' : 'form-help'}>{invalid.length ? t('admin_cache_tags_invalid', { tags: invalid.join(', ') }) : t('admin_cache_tags_help')}</span>
        </div>
        <div className="row">
          <button type="button" className="btn" disabled={!list.length || invalid.length > 0 || purge.isPending} onClick={() => run(false)}><Icon name="cache" />{t('admin_cache_purge_tags')}</button>
          <button type="button" className="btn btn-danger" disabled={purge.isPending} onClick={() => run(true)}><Icon name="warning" />{t('admin_cache_purge_all')}</button>
        </div>
      </section>
    </div>
  );
}
