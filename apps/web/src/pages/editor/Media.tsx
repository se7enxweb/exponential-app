// SPDX-License-Identifier: GPL-2.0-or-later
// E4 Media: images from files into a folder, with alt text (required unless decorative), one upload per file with
// its own state; failed uploads stay for a retry (spec section 8: uploads are never retried on their own).
import { useState } from 'react';
import { graphqlUpload } from '../../api/graphql';
import { toAppError } from '../../api/errors';
import { Icon } from '../../components/Icon';
import { useToast } from '../../components/Toast';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useRoot } from '../../hooks/queries';
import { useI18n } from '../../i18n/i18n';
import { useApp, useSite } from '../../state/AppContext';
import type { Payload } from '../../editor/api';

interface Item { file: File; alt: string; decorative: boolean; name: string; state: 'ready' | 'uploading' | 'done' | 'failed'; message?: string; preview: string }

export function Media() {
  const { t, bytes } = useI18n();
  const site = useSite();
  const { config } = useApp();
  const toast = useToast();
  const root = useRoot();
  const [items, setItems] = useState<Item[]>([]);
  const [parent, setParent] = useState<string>(config.media.defaultParentLocationId ? String(config.media.defaultParentLocationId) : '');
  useDocumentTitle(t('nav_media'));
  const parentId = Number(parent) || root.data?.location?.id || null;

  const update = (i: number, patch: Partial<Item>) => setItems((list) => list.map((x, j) => (j === i ? { ...x, ...patch } : x)));
  const upload = async (i: number) => {
    const item = items[i];
    if (!item || !parentId) return;
    if (config.features.requireAltText && !item.decorative && !item.alt.trim()) {
      update(i, { message: t('editor_error_alt') });
      return;
    }
    update(i, { state: 'uploading', message: undefined });
    try {
      const result = await graphqlUpload<{ uploadImage: Payload }>(site, 'UploadImage', { parentId, name: item.name || item.file.name, alt: item.decorative ? '' : item.alt, publish: true }, item.file);
      update(i, { state: 'done', message: result.uploadImage.status === 'PENDING' ? t('editor_pending') : t('media_uploaded') });
    } catch (e) {
      const err = toAppError(e);
      update(i, { state: 'failed', message: err.detail ?? t(`error_${err.kind}_message`) });
    }
  };

  return (
    <div className="page page-narrow">
      <div className="page-header"><h1 className="t-title1">{t('nav_media')}</h1></div>
      <div className="stack" style={{ gap: 'var(--exp-space-2xl)' }}>
        <div className="form-field">
          <label htmlFor="media-parent">{t('media_folder')}</label>
          <input id="media-parent" className="input" inputMode="numeric" value={parent} placeholder={String(root.data?.location?.id ?? '')} onChange={(e) => setParent(e.target.value.replace(/\D/g, ''))} aria-describedby="media-parent-help" />
          <span id="media-parent-help" className="form-help">{t('media_folder_help')}</span>
        </div>
        <div className="form-field">
          <label htmlFor="media-files">{t('media_pick')}</label>
          <input
            id="media-files"
            type="file"
            accept="image/*"
            multiple
            onChange={(e) => {
              const files = [...(e.target.files ?? [])];
              setItems((list) => [...list, ...files.map((file) => ({ file, alt: '', decorative: false, name: file.name.replace(/\.[^.]+$/, ''), state: 'ready' as const, preview: URL.createObjectURL(file) }))]);
              e.target.value = '';
            }}
          />
        </div>
        {items.length ? (
          <ul className="stack" style={{ listStyle: 'none', margin: 0, padding: 0 }} aria-live="polite">
            {items.map((item, i) => (
              <li key={`${item.file.name}-${i}`} className="settings-group" style={{ padding: 'var(--exp-space-lg)' }}>
                <div className="row" style={{ alignItems: 'flex-start', flexWrap: 'nowrap' }}>
                  <img src={item.preview} alt="" width={96} height={96} style={{ objectFit: 'cover', borderRadius: 'var(--exp-radius-md)', flex: 'none' }} />
                  <div className="stack" style={{ flex: 1, gap: 'var(--exp-space-sm)', minWidth: 0 }}>
                    <span className="muted t-footnote">{item.file.name} · {bytes(item.file.size)}</span>
                    <input className="input" aria-label={t('media_name', { file: item.file.name })} value={item.name} onChange={(e) => update(i, { name: e.target.value })} disabled={item.state === 'done'} />
                    <input className="input" aria-label={t('editor_alt_text', { name: item.file.name })} placeholder={t('editor_alt_text_placeholder')} value={item.alt} onChange={(e) => update(i, { alt: e.target.value, message: undefined })} disabled={item.decorative || item.state === 'done'} />
                    <label className="row t-subhead"><input type="checkbox" checked={item.decorative} onChange={(e) => update(i, { decorative: e.target.checked })} disabled={item.state === 'done'} />{t('media_decorative')}</label>
                    {item.message ? <span className={item.state === 'done' ? 'form-help' : 'form-error'}>{item.message}</span> : null}
                    <div className="row">
                      {item.state !== 'done' ? (
                        <button type="button" className="btn btn-primary" disabled={item.state === 'uploading' || !parentId} aria-busy={item.state === 'uploading'} onClick={() => void upload(i)}>
                          <Icon name="media" />{item.state === 'failed' ? t('media_retry') : item.state === 'uploading' ? t('media_uploading') : t('media_upload')}
                        </button>
                      ) : <span className="badge badge-success"><Icon name="success" size={14} />{t('media_uploaded')}</span>}
                    </div>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        ) : null}
        {items.some((x) => x.state === 'ready' || x.state === 'failed') ? (
          <div><button type="button" className="btn" onClick={() => { items.forEach((x, i) => (x.state === 'ready' || x.state === 'failed') && void upload(i)); toast(t('media_uploading')); }}>{t('media_upload_all')}</button></div>
        ) : null}
      </div>
    </div>
  );
}
