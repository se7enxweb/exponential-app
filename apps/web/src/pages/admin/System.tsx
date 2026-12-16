// SPDX-License-Identifier: GPL-2.0-or-later
// A6 System: version, schema hash, the feature sets on, siteaccess and languages; a diagnostic summary to copy
// (no secrets, no personal data).
import { SCHEMA_HASH } from '@exponentialcms/client-typescript';
import { Icon } from '../../components/Icon';
import { ErrorState, TextSkeleton } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useDiscovery } from '../../hooks/queries';
import { useOperation } from '../../hooks/useOperation';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';
import { useSite } from '../../state/AppContext';

export interface HealthStatus {
  status: string;
  kernel?: string;
  php?: string;
  checks?: { name: string; ok: boolean; ms?: number; message?: string | null }[];
  queue?: { available?: boolean; workers?: number };
  search?: { engine?: string };
}

export function System() {
  const { t } = useI18n();
  const site = useSite();
  const toast = useToast();
  const d = useDiscovery();
  const health = useOperation<HealthStatus>('health.status');
  useDocumentTitle(t('nav_system'));
  if (d.isError) return <div className="page page-narrow"><ErrorState level={1} error={d.error} onRetry={() => void d.refetch()} /></div>;
  if (!d.data) return <div className="page page-narrow"><TextSkeleton /></div>;
  const v = d.data.version;
  const sa = d.data.session?.siteaccess;
  const summary = [
    `site: ${new URL(site.baseUrl).host}`,
    `kernel: ${v.kernel}`,
    `api: ${v.api} (${v.apiVersions.join(', ')})`,
    `schema: ${v.schemaHash} (client ${SCHEMA_HASH})`,
    `graphql: ${v.graphql.enabled ? 'on' : 'off'} ${v.graphql.schemaHash ?? ''}`,
    `siteaccess: ${sa?.name ?? v.siteaccess}`,
    `languages: ${sa?.languages.join(', ') ?? ''}`,
    `feature sets: ${d.data.sets.join(', ') || 'none'}`,
    `app: ${__APP_VERSION__} (${__APP_COMMIT__})`,
  ].join('\n');
  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1 className="t-title1">{t('nav_system')}</h1>
        <button type="button" className="btn" onClick={() => void navigator.clipboard?.writeText(summary).then(() => toast(t('system_copied')))}>
          <Icon name="share" />{t('system_copy_summary')}
        </button>
      </div>
      <div className="settings-group">
        <dl className="facts settings-item" style={{ display: 'grid' }}>
          <dt>{t('about_site_kernel')}</dt><dd>Exponential {v.kernel}</dd>
          <dt>{t('system_api')}</dt><dd>{v.apiVersions.join(', ')}</dd>
          <dt>{t('about_schema')}</dt><dd>{v.schemaHash}{v.schemaHash !== SCHEMA_HASH ? <span className="muted"> · {t('about_schema_client', { hash: SCHEMA_HASH })}</span> : null}</dd>
          <dt>GraphQL</dt><dd>{v.graphql.enabled ? t('system_on') : t('system_off')}</dd>
          <dt>{t('system_siteaccess')}</dt><dd>{sa?.name ?? v.siteaccess}</dd>
          <dt>{t('system_languages')}</dt><dd>{(d.data.session?.translations ?? []).map((l) => l.name).join(', ') || '–'}</dd>
          <dt>{t('about_feature_sets')}</dt><dd>{d.data.sets.join(', ') || t('about_feature_sets_none')}</dd>
        </dl>
      </div>
      {health.data?.checks?.length ? (
        <section className="section stack" aria-labelledby="health-title">
          <h2 id="health-title" className="t-title3">{t('system_health', { status: health.data.status })}</h2>
          <ul className="list">
            {health.data.checks.map((c) => (
              <li key={c.name} className="list-row">
                <Icon name={c.ok ? 'success' : 'error'} label={c.ok ? t('system_check_ok') : t('system_check_failed')} />
                <span className="list-text"><strong>{c.name}</strong>{c.message ? <span>{c.message}</span> : null}</span>
                {c.ms !== undefined ? <span className="muted t-footnote">{c.ms} ms</span> : null}
              </li>
            ))}
          </ul>
        </section>
      ) : null}
    </div>
  );
}
