// SPDX-License-Identifier: GPL-2.0-or-later
// E2/E3 Create and Edit (spec section 4): the form of the class contract, autosaved on this device every 5 s, saved as
// a server draft, published with expectedVersion (a newer published version opens the conflict dialog).
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate, useParams, useSearchParams } from 'react-router';
import { useQuery } from '@tanstack/react-query';
import { contentApi } from '../../api/content';
import { AppError, toAppError } from '../../api/errors';
import { publicOrigin } from '../../api/site';
import { Icon } from '../../components/Icon';
import { ErrorState, TextSkeleton } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useI18n } from '../../i18n/i18n';
import { readJson, removeKey, writeJson } from '../../lib/persist';
import { useApp, useSite } from '../../state/AppContext';
import { createContent, loadVersion, updateContent, type Payload } from '../../editor/api';
import { discardDraftAnyWay, publishDraftAnyWay, writeDraftInPlace } from '../../editor/writes';
import { useDiscovery } from '../../hooks/queries';
import { forgetDraft, rememberDraft } from '../../editor/drafts';
import { decodeField, encodeField, HIDDEN_DATATYPES, type EditorValue, type FieldInput } from '../../editor/encode';
import { FieldEditor, type FormField } from '../../editor/FieldEditor';

interface FormState {
  fields: FormField[];
  values: Record<string, EditorValue>;
  stored: Record<string, string | null>;
  name: string;
  classIdentifier: string;
  currentVersion: number | null;
  language: string | null;
}

function uuid() {
  return crypto.randomUUID?.() ?? `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}`;
}

function useForm(contentId: number | null, versionParam: string | undefined, classIdentifier: string | null, language: string | null) {
  const site = useSite();
  return useQuery<FormState>({
    queryKey: ['edit-form', site.id, contentId, versionParam, classIdentifier, language],
    queryFn: async () => {
      const api = contentApi(site);
      if (contentId) {
        const version = versionParam && /^\d+$/.test(versionParam) ? Number(versionParam) : null;
        const data = await loadVersion(site, contentId, version, language);
        if (!data.content) throw new AppError('not_found');
        const contract = await api.getClass({ identifier: data.content.classIdentifier }).catch(() => null);
        const byId = new Map(contract?.fields.map((f) => [f.identifier, f]) ?? []);
        const fields = data.content.formFields
          .filter((f) => !HIDDEN_DATATYPES.includes(f.datatype))
          .map((f) => ({ identifier: f.identifier, name: f.name, datatype: f.datatype, required: f.required, description: byId.get(f.identifier)?.description ?? null, options: byId.get(f.identifier)?.options ?? [] }));
        return {
          fields,
          values: Object.fromEntries(data.content.formFields.map((f) => [f.identifier, decodeField(f.datatype, f.value)])),
          stored: Object.fromEntries(data.content.formFields.map((f) => [f.identifier, f.value])),
          name: data.content.name,
          classIdentifier: data.content.classIdentifier,
          currentVersion: data.content.currentVersion,
          language: language ?? data.content.language,
        };
      }
      if (!classIdentifier) throw new AppError('bad_input', { detail: 'class' });
      const contract = await api.getClass({ identifier: classIdentifier });
      const fields = contract.fields
        .filter((f) => !HIDDEN_DATATYPES.includes(f.datatype))
        .map((f) => ({ identifier: f.identifier, name: f.name, datatype: f.datatype, required: f.required, description: f.description ?? null, options: f.options ?? [] }));
      return {
        fields,
        values: Object.fromEntries(fields.map((f) => [f.identifier, decodeField(f.datatype, null)])),
        stored: {},
        name: contract.name,
        classIdentifier,
        currentVersion: null,
        language,
      };
    },
    staleTime: Infinity,
    gcTime: 0,
    retry: false,
  });
}

export function Edit() {
  const params = useParams();
  const [search] = useSearchParams();
  const contentId = params.contentId ? Number(params.contentId) : null;
  const parentId = search.get('parent') ? Number(search.get('parent')) : null;
  const classIdentifier = search.get('class');
  const language = search.get('language');
  const form = useForm(contentId, params.version, classIdentifier, language);
  if (form.isError) return <div className="page page-narrow"><ErrorState level={1} error={form.error} onRetry={() => void form.refetch()} /></div>;
  if (!form.data) return <div className="page page-narrow"><TextSkeleton lines={8} /></div>;
  return <EditForm key={`${contentId}-${params.version}-${classIdentifier}`} initial={form.data} contentId={contentId} version={params.version && /^\d+$/.test(params.version) ? Number(params.version) : null} parentId={parentId} />;
}

function EditForm({ initial, contentId: initialId, version: initialVersion, parentId }: { initial: FormState; contentId: number | null; version: number | null; parentId: number | null }) {
  const { t } = useI18n();
  const site = useSite();
  const { config } = useApp();
  const toast = useToast();
  const navigate = useNavigate();
  const discovery = useDiscovery();
  const autosaveKey = `exp.autosave.${site.id}.${initialId ?? `new-${parentId}-${initial.classIdentifier}`}.${initial.language ?? ''}`;
  const [values, setValues] = useState<Record<string, EditorValue>>(() => {
    const saved = readJson<Record<string, EditorValue> | null>(autosaveKey, null);
    return saved ? { ...initial.values, ...Object.fromEntries(Object.entries(saved).filter(([, v]) => v.kind !== 'file')) } : initial.values;
  });
  const [restored] = useState(() => readJson(autosaveKey, null) !== null);
  const [dirty, setDirty] = useState(false);
  const [busy, setBusy] = useState<null | 'save' | 'publish' | 'discard'>(null);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [conflict, setConflict] = useState(false);
  const [server, setServer] = useState<{ id: number | null; version: number | null }>({ id: initialId, version: initialVersion });
  const remoteId = useRef(`app-${uuid()}`);
  useDocumentTitle(t('editor_title', { name: initial.name }));

  // never lose typing: autosave on this device every 5 s and when the page is hidden
  const latest = useRef(values);
  latest.current = values;
  useEffect(() => {
    if (!dirty) return;
    const save = () => writeJson(autosaveKey, latest.current);
    const id = window.setInterval(save, 5000);
    const onHide = () => document.visibilityState === 'hidden' && save();
    document.addEventListener('visibilitychange', onHide);
    window.addEventListener('pagehide', save);
    return () => {
      window.clearInterval(id);
      document.removeEventListener('visibilitychange', onHide);
      window.removeEventListener('pagehide', save);
    };
  }, [dirty, autosaveKey]);

  const set = (identifier: string, v: EditorValue) => {
    setValues((all) => ({ ...all, [identifier]: v }));
    setDirty(true);
    setErrors((e) => {
      if (!e[identifier]) return e;
      const next = { ...e };
      delete next[identifier];
      return next;
    });
  };

  const validate = (): boolean => {
    const next: Record<string, string> = {};
    for (const f of initial.fields) {
      const v = values[f.identifier];
      if (!v) continue;
      const empty =
        (v.kind === 'text' && !v.text.trim()) || (v.kind === 'richtext' && !v.html.replace(/<[^>]+>/g, '').trim()) ||
        ((v.kind === 'integer' || v.kind === 'float') && v.value === null) || (v.kind === 'file' && !v.file && !initial.stored[f.identifier]) ||
        (v.kind === 'selection' && !v.names.length) || (v.kind === 'relations' && !v.ids.length) || (v.kind === 'url' && !v.url);
      if (f.required && empty) next[f.identifier] = t('editor_error_required');
      if (v.kind === 'file' && v.file && f.datatype === 'ezimage' && config.features.requireAltText && !v.alt?.trim()) next[f.identifier] = t('editor_error_alt');
      if (v.kind === 'url' && v.url && !/^(https?:|mailto:|\/)/i.test(v.url)) next[f.identifier] = t('editor_error_url');
    }
    setErrors(next);
    const first = Object.keys(next)[0];
    if (first) toast(t('editor_errors_count', { count: Object.keys(next).length }));
    return !first;
  };

  const payload = useCallback(() => {
    const fields: FieldInput[] = [];
    const files = new Map<string, Blob>();
    for (const f of initial.fields) {
      const v = values[f.identifier];
      if (!v) continue;
      if (v.kind === 'text' && !['ezstring', 'eztext', 'ezemail', 'ezisbn'].includes(f.datatype)) continue; // generic: not written
      const input = encodeField(f.identifier, f.datatype, v);
      if (!input) continue;
      if (v.kind === 'file' && v.file) files.set(f.identifier, v.file);
      fields.push(input);
    }
    return { fields, files };
  }, [initial.fields, values]);

  const handleError = (e: unknown) => {
    const err = toAppError(e);
    if (err.kind === 'conflict') setConflict(true);
    else if (err.kind === 'bad_input' && err.field) setErrors((x) => ({ ...x, [err.field!]: err.detail ?? t('editor_error_invalid') }));
    else toast(err.detail ? `${t(`error_${err.kind}_title`)}: ${err.detail}` : t(`error_${err.kind}_message`));
  };

  /**
   * Saves to the server as a draft; returns the draft's version, or 'local' when the site cannot edit a draft in
   * place (graphql.ini DraftEditing off, gap G4): the changes stay on this device until publishing, so the site gets
   * one draft per editing session instead of a new version on every save.
   */
  const saveDraft = async (forPublish = false): Promise<{ id: number; version: number } | 'local' | null> => {
    const { fields, files } = payload();
    let result: Payload;
    let replaced: { id: number; version: number } | null = null;
    if (!server.id) {
      if (!parentId) throw new AppError('bad_input', { detail: 'parent' });
      result = await createContent(site, { parentId, classIdentifier: initial.classIdentifier, language: initial.language, remoteId: remoteId.current, publish: false }, fields, files);
    } else if (server.version && server.version !== initial.currentVersion) {
      const inPlace = await writeDraftInPlace(site, { id: server.id, version: server.version, language: initial.language }, fields, files);
      if (inPlace) {
        result = inPlace;
      } else if (!forPublish) {
        writeJson(autosaveKey, values);
        return 'local';
      } else {
        // a new draft with the changes, then the earlier one of this session goes
        replaced = { id: server.id, version: server.version };
        result = await updateContent(site, { id: server.id, language: initial.language, publish: false }, fields, files);
      }
    } else {
      result = await updateContent(site, { id: server.id, language: initial.language, publish: false }, fields, files);
    }
    if (!result.contentId || !result.version) return null;
    if (replaced && replaced.version !== result.version) {
      await discardDraftAnyWay(site, discovery.data, replaced).catch(() => 'kept');
      forgetDraft(site.id, replaced.id, replaced.version);
    }
    setServer({ id: result.contentId, version: result.version });
    rememberDraft(site.id, { contentId: result.contentId, version: result.version, language: initial.language ?? '', classIdentifier: initial.classIdentifier, name: initial.name, modified: new Date().toISOString(), localOnly: false });
    removeKey(autosaveKey);
    setDirty(false);
    if (result.contentId !== initialId || result.version !== initialVersion) {
      navigate(`/edit/${result.contentId}/${result.version}${initial.language ? `?language=${encodeURIComponent(initial.language)}` : ''}`, { replace: true });
    }
    return { id: result.contentId, version: result.version };
  };

  const onSave = async () => {
    if (!validate()) return;
    setBusy('save');
    try {
      const saved = await saveDraft();
      if (saved === 'local') {
        setDirty(false);
        toast(t('editor_saved_locally'));
      } else if (saved) toast(t('editor_saved'));
    } catch (e) {
      handleError(e);
    } finally {
      setBusy(null);
    }
  };

  const onPublish = async (force = false) => {
    if (!validate()) return;
    setBusy('publish');
    setConflict(false);
    try {
      const hasLocal = readJson(autosaveKey, null) !== null;
      const onServer = server.version && server.version !== initial.currentVersion;
      const saved = dirty || hasLocal || !onServer ? await saveDraft(true) : { id: server.id!, version: server.version! };
      if (!saved || saved === 'local') return;
      const draft = saved;
      let result = await publishDraftAnyWay(site, discovery.data, { id: draft.id, version: draft.version, expectedVersion: force ? null : initial.currentVersion });
      if (!result) {
        // neither publishDraft nor the editorial set: publish the fields as a new version, then drop the draft
        const { fields, files } = payload();
        result = await updateContent(site, { id: draft.id, language: initial.language, publish: true }, fields, files);
        await discardDraftAnyWay(site, discovery.data, draft).catch(() => 'kept');
      }
      removeKey(autosaveKey);
      forgetDraft(site.id, draft.id, draft.version);
      if (result.status === 'PUBLISHED') {
        toast(t('editor_published'));
        navigate(result.nodeId ? `/location/${result.nodeId}` : `/content/${draft.id}`);
      } else if (result.status === 'PENDING') {
        toast(t('editor_pending'));
        navigate('/edit/drafts');
      } else if (result.status === 'CANCELLED') {
        toast(t('editor_cancelled'));
      } else {
        toast(t('editor_saved'));
      }
    } catch (e) {
      handleError(e);
    } finally {
      setBusy(null);
    }
  };

  const onDiscard = async () => {
    if (!window.confirm(t('editor_discard_confirm'))) return;
    setBusy('discard');
    // discarding always leaves the editor: the local changes go, and the server draft goes where the site allows it
    let message = t('editor_discarded');
    try {
      if (server.id && server.version && server.version !== initial.currentVersion) {
        const outcome = await discardDraftAnyWay(site, discovery.data, { id: server.id, version: server.version });
        if (outcome === 'kept') message = t('editor_discard_kept');
      }
    } catch (e) {
      const err = toAppError(e);
      message = t('editor_discard_failed', { reason: err.detail ?? t(`error_${err.kind}_title`) });
    }
    if (server.id && server.version) forgetDraft(site.id, server.id, server.version);
    removeKey(autosaveKey);
    setDirty(false);
    setBusy(null);
    toast(message);
    navigate(initial.currentVersion && server.id ? `/content/${server.id}` : '/edit/drafts', { replace: true });
  };

  // keyboard: Ctrl/Cmd+S saves, Ctrl/Cmd+Enter publishes (spec section 12)
  const handlers = useRef({ onSave, onPublish });
  handlers.current = { onSave, onPublish };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (!(e.ctrlKey || e.metaKey)) return;
      if (e.key === 's') {
        e.preventDefault();
        void handlers.current.onSave();
      } else if (e.key === 'Enter') {
        e.preventDefault();
        void handlers.current.onPublish();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const editOnSite = useMemo(() => (server.id ? `${publicOrigin(site)}/content/edit/${server.id}` : null), [server.id, site]);

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <div>
          <span className="eyebrow">{server.id ? t('editor_editing', { version: server.version ?? initial.currentVersion ?? '' }) : t('editor_new', { class: initial.name })}</span>
          <h1 className="t-title1">{server.id ? initial.name : t('editor_new_title', { class: initial.name })}</h1>
        </div>
      </div>
      <div className="editor-toolbar" role="toolbar" aria-label={t('editor_toolbar_label')}>
        <button type="button" className="btn" onClick={() => void onSave()} disabled={!!busy} aria-busy={busy === 'save'}>
          <Icon name="drafts" />{t('editor_save_draft')}
        </button>
        <button type="button" className="btn btn-primary" onClick={() => void onPublish()} disabled={!!busy} aria-busy={busy === 'publish'}>
          <Icon name="publish" />{t('editor_publish')}
        </button>
        <span className="spacer" />
        <span className="muted t-footnote" aria-live="polite">{dirty ? t('editor_unsaved') : server.version ? t('editor_all_saved') : ''}</span>
        <button type="button" className="btn btn-ghost btn-danger" onClick={() => void onDiscard()} disabled={!!busy}>
          <Icon name="discard" />{t('editor_discard')}
        </button>
      </div>
      {restored ? (
        <div className="banner" role="status" style={{ marginBottom: 'var(--exp-space-xl)' }}>
          <Icon name="info" /><span>{t('editor_restored')}</span>
        </div>
      ) : null}
      {conflict ? (
        <div className="banner banner-warning" role="alertdialog" aria-labelledby="conflict-title" style={{ marginBottom: 'var(--exp-space-xl)' }}>
          <Icon name="warning" />
          <div>
            <strong id="conflict-title">{t('editor_conflict_title')}</strong>
            <p style={{ margin: 0 }}>{t('editor_conflict_body')}</p>
          </div>
          <button type="button" className="btn" onClick={() => window.location.reload()}>{t('editor_conflict_reload')}</button>
          <button type="button" className="btn btn-primary" onClick={() => void onPublish(true)}>{t('editor_conflict_publish_anyway')}</button>
        </div>
      ) : null}
      <form className="stack" style={{ gap: 'var(--exp-space-2xl)' }} onSubmit={(e) => { e.preventDefault(); void onSave(); }} noValidate>
        {initial.fields.map((f) => (
          <FieldEditor
            key={f.identifier}
            field={f}
            value={values[f.identifier] ?? decodeField(f.datatype, null)}
            stored={initial.stored[f.identifier] ?? null}
            error={errors[f.identifier] ?? null}
            onChange={(v) => set(f.identifier, v)}
            editOnSiteUrl={editOnSite}
            requireAlt={config.features.requireAltText}
          />
        ))}
      </form>
    </div>
  );
}
