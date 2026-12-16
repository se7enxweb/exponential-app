// SPDX-License-Identifier: GPL-2.0-or-later
// E5 Locations, E6 Translations and E7 Versions of one object. Each action is offered only where the site has the
// operation; a refusal of the server is shown as it is.
import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { graphql } from '../../api/graphql';
import { toAppError } from '../../api/errors';
import { Icon } from '../../components/Icon';
import { ErrorState, TextSkeleton } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useDiscovery } from '../../hooks/queries';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOperation, useOperationMutation } from '../../hooks/useOperation';
import { useI18n } from '../../i18n/i18n';
import { useSite } from '../../state/AppContext';
import { loadVersion, type Payload } from '../../editor/api';
import { rememberDraft } from '../../editor/drafts';

interface Version { version: number; status: string; creatorName?: string | null; creator?: string | null; modified?: string | number | null; languages?: string[] }

export type ToolsTab = 'locations' | 'translations' | 'versions';

export function ObjectTools({ tab }: { tab: ToolsTab }) {
  const { t, date } = useI18n();
  const site = useSite();
  const toast = useToast();
  const navigate = useNavigate();
  const client = useQueryClient();
  const discovery = useDiscovery();
  const contentId = Number(useParams().contentId);
  const content = useQuery({ queryKey: ['object', site.id, contentId], queryFn: () => loadVersion(site, contentId, null, null), meta: { persist: false } });
  const versions = useOperation<{ items?: Version[]; versions?: Version[] }>('editorial.versions', { objectId: contentId, limit: 50 });
  const [newParent, setNewParent] = useState('');
  const [busy, setBusy] = useState(false);
  const [compare, setCompare] = useState<number[]>([]);
  const diff = useOperation<{ fields?: { identifier: string; datatype?: string; from: string | null; to: string | null; changed: boolean }[] }>(
    'editorial.diff',
    { objectId: contentId, from: compare[0] ?? null, to: compare[1] ?? null },
    { enabled: compare.length === 2 },
  );
  const restore = useOperationMutation<{ version?: number }>('editorial.drafts.create', ['editorial.versions']);
  useDocumentTitle(content.data?.content?.name ?? t('tools_title'));

  if (content.isError) return <div className="page page-narrow"><ErrorState level={1} error={content.error} onRetry={() => void content.refetch()} /></div>;
  const c = content.data?.content;
  if (!c) return <div className="page page-narrow"><TextSkeleton /></div>;
  const languages = discovery.data?.session?.translations ?? [];

  const run = async (op: string, vars: Record<string, unknown>, done: string) => {
    setBusy(true);
    try {
      await graphql<Record<string, Payload>>(site, op, vars);
      toast(done);
      void client.invalidateQueries({ queryKey: ['object', site.id, contentId] });
    } catch (e) {
      const err = toAppError(e);
      toast(err.detail ?? t(`error_${err.kind}_message`));
    } finally {
      setBusy(false);
    }
  };
  const translate = async (language: string) => {
    setBusy(true);
    try {
      const r = (await graphql<{ translateContent: Payload }>(site, 'TranslateContent', { id: contentId, language, publish: false })).translateContent;
      if (r.version) {
        rememberDraft(site.id, { contentId, version: r.version, language, classIdentifier: c.classIdentifier, name: c.name, modified: new Date().toISOString(), localOnly: false });
        navigate(`/edit/${contentId}/${r.version}?language=${encodeURIComponent(language)}`);
      }
    } catch (e) {
      const err = toAppError(e);
      toast(err.detail ?? t(`error_${err.kind}_message`));
    } finally {
      setBusy(false);
    }
  };
  const list = versions.data?.items ?? versions.data?.versions ?? [];
  const locs = (c as unknown as { locations?: { id: number; pathString: string; hidden: boolean; urlAlias: string | null }[] }).locations ?? [];

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <div>
          <span className="eyebrow">{c.classIdentifier}</span>
          <h1 className="t-title1">{c.name}</h1>
        </div>
        <Link className="btn btn-primary" to={`/edit/${contentId}/current`}><Icon name="edit" />{t('content_edit')}</Link>
      </div>
      <nav aria-label={t('tools_title')} className="segmented" style={{ marginBottom: 'var(--exp-space-2xl)' }}>
        {(['locations', 'translations', 'versions'] as const).map((k) => (
          <Link key={k} to={`/edit/${contentId}/${k}`} replace aria-current={tab === k ? 'page' : undefined}>
            <Icon name={k === 'locations' ? 'location' : k === 'translations' ? 'translate' : 'versions'} size={18} />
            {t(`tools_${k}`)}
          </Link>
        ))}
      </nav>
      <div className="stack" style={{ gap: 'var(--exp-space-3xl)' }}>
        {tab === 'locations' ? (
        <section className="stack" aria-labelledby="tools-locations">
          <h2 id="tools-locations" className="t-title3">{t('tools_locations')}</h2>
          <ul className="list">
            {locs.map((l) => (
              <li key={l.id} className="list-row">
                <Icon name="location" />
                <span className="list-text">
                  <strong>/{l.urlAlias ?? l.pathString}</strong>
                  <span>{l.id === c.mainLocation?.id ? t('tools_main_location') : t('tools_location')}{l.hidden ? ` · ${t('content_hidden_badge')}` : ''}</span>
                </span>
                <button type="button" className="btn btn-ghost" disabled={busy} onClick={() => void run(l.hidden ? 'RevealContent' : 'HideContent', { nodeId: l.id }, l.hidden ? t('tools_revealed') : t('tools_hidden'))}>
                  <Icon name={l.hidden ? 'preview' : 'hide'} />{l.hidden ? t('tools_reveal') : t('tools_hide')}
                </button>
                <button type="button" className="btn btn-ghost btn-danger" disabled={busy} onClick={() => window.confirm(t('tools_trash_confirm', { path: l.urlAlias ?? l.pathString })) && void run('DeleteLocation', { nodeId: l.id, trash: true }, t('tools_trashed'))}>
                  <Icon name="discard" />{t('tools_trash')}
                </button>
              </li>
            ))}
          </ul>
          <form className="row" onSubmit={(e) => { e.preventDefault(); if (Number(newParent)) void run('AddLocation', { id: contentId, parentId: Number(newParent) }, t('tools_location_added')); }}>
            <label htmlFor="new-parent" className="form-label">{t('tools_add_location')}</label>
            <input id="new-parent" className="input" style={{ maxWidth: '10rem' }} inputMode="numeric" placeholder={t('tools_parent_id')} value={newParent} onChange={(e) => setNewParent(e.target.value.replace(/\D/g, ''))} />
            <button type="submit" className="btn" disabled={busy || !newParent}>{t('tools_add')}</button>
            {c.mainLocation ? <button type="button" className="btn" disabled={busy || !newParent} onClick={() => void run('MoveContent', { nodeId: c.mainLocation!.id, newParentId: Number(newParent) }, t('tools_moved'))}>{t('tools_move_here')}</button> : null}
          </form>
        </section>
        ) : null}

        {tab === 'translations' ? (
        <section className="stack" aria-labelledby="tools-translations">
          <h2 id="tools-translations" className="t-title3">{t('tools_translations')}</h2>
          <ul className="list">
            {(languages.length ? languages : c.languages.map((code) => ({ code, name: code }))).map((l) => {
              const has = c.languages.includes(l.code);
              return (
                <li key={l.code} className="list-row">
                  <Icon name="translate" />
                  <span className="list-text"><strong>{l.name}</strong><span>{l.code}{l.code === c.mainLanguage ? ` · ${t('tools_main_language')}` : ''}</span></span>
                  {has ? (
                    <Link className="btn btn-ghost" to={`/edit/${contentId}/current?language=${encodeURIComponent(l.code)}`}>{t('content_edit')}</Link>
                  ) : (
                    <button type="button" className="btn" disabled={busy} onClick={() => void translate(l.code)}>{t('tools_translate')}</button>
                  )}
                </li>
              );
            })}
          </ul>
          <p className="muted t-footnote">{t('tools_remove_translation_gap')}</p>
        </section>
        ) : null}

        {tab === 'versions' ? (
        <section className="stack" aria-labelledby="tools-versions">
          <h2 id="tools-versions" className="t-title3">{t('tools_versions')}</h2>
          {!versions.available ? (
            <p className="muted">{t('admin_set_missing_body', { set: 'editorial' })}</p>
          ) : versions.isError ? <ErrorState error={versions.error} /> : !versions.data ? <TextSkeleton lines={3} /> : (
            <ul className="list">
              {list.map((v) => (
                <li key={v.version} className="list-row">
                  <Icon name="versions" />
                  <span className="list-text">
                    <strong>{t('admin_version', { version: v.version })} <span className="badge">{v.status}</span></strong>
                    <span>{[v.creatorName ?? v.creator, v.modified ? date(typeof v.modified === 'number' ? v.modified * 1000 : v.modified, 'long') : null, v.languages?.join(', ')].filter(Boolean).join(' · ')}</span>
                  </span>
                  <label className="row t-subhead">
                    <input type="checkbox" checked={compare.includes(v.version)} onChange={(e) => setCompare((c) => (e.target.checked ? [...c, v.version].slice(-2).sort((a, b) => a - b) : c.filter((x) => x !== v.version)))} />
                    {t('tools_compare')}
                  </label>
                  {v.status === 'draft' ? <Link className="btn btn-ghost" to={`/edit/${contentId}/${v.version}`}>{t('tools_open_draft')}</Link> : null}
                  {v.status === 'archived' && restore ? (
                    <button
                      type="button"
                      className="btn btn-ghost"
                      disabled={restore.isPending}
                      onClick={() =>
                        restore.mutate(
                          { params: { objectId: contentId }, body: { fromVersion: v.version } },
                          { onSuccess: (r) => r.version ? navigate(`/edit/${contentId}/${r.version}`) : toast(t('editor_saved')), onError: (e) => toast(toAppError(e).detail ?? t('error_server_message')) },
                        )
                      }
                    >
                      {t('tools_restore')}
                    </button>
                  ) : null}
                </li>
              ))}
            </ul>
          )}
          {compare.length === 2 ? (
            diff.isError ? <ErrorState error={diff.error} /> : !diff.data ? <TextSkeleton lines={3} /> : (
              <div className="prose" aria-live="polite">
                <div className="table-scroll" role="region" tabIndex={0} aria-label={t('tools_diff_label', { from: compare[0]!, to: compare[1]! })}>
                  <table>
                    <thead><tr><th scope="col">{t('tools_diff_field')}</th><th scope="col">{t('admin_version', { version: compare[0]! })}</th><th scope="col">{t('admin_version', { version: compare[1]! })}</th></tr></thead>
                    <tbody>
                      {(diff.data.fields ?? []).filter((f) => f.changed).map((f) => (
                        <tr key={f.identifier}><th scope="row">{f.identifier}</th><td><del>{f.from}</del></td><td><ins>{f.to}</ins></td></tr>
                      ))}
                    </tbody>
                  </table>
                </div>
                {!(diff.data.fields ?? []).some((f) => f.changed) ? <p>{t('tools_diff_none')}</p> : null}
              </div>
            )
          ) : null}
        </section>
        ) : null}
      </div>
    </div>
  );
}
