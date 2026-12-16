// SPDX-License-Identifier: GPL-2.0-or-later
// One field editor per datatype (spec section 9). Core datatypes are edited here; others show the stored value and
// a link to edit them on the website (the Generic editor).
import { useId } from 'react';
import { useI18n } from '../i18n/i18n';
import { Icon } from '../components/Icon';
import type { EditorValue } from './encode';
import { RichTextEditor } from './RichTextEditor';

export interface FormField {
  identifier: string;
  name: string;
  datatype: string;
  required: boolean;
  description?: string | null;
  options?: { id: number; name: string | null }[];
}

interface Props {
  field: FormField;
  value: EditorValue;
  stored: string | null;
  error?: string | null;
  onChange: (value: EditorValue) => void;
  editOnSiteUrl?: string | null;
  requireAlt?: boolean;
}

export function FieldEditor({ field, value, stored, error, onChange, editOnSiteUrl, requireAlt }: Props) {
  const { t } = useI18n();
  const id = useId();
  const labelId = `${id}-label`;
  const helpId = `${id}-help`;
  const errId = `${id}-error`;
  const describedBy = [field.description ? helpId : null, error ? errId : null].filter(Boolean).join(' ') || undefined;
  const common = { id, 'aria-describedby': describedBy, 'aria-invalid': error ? true : undefined, required: field.required } as const;
  const label = (
    <label id={labelId} htmlFor={id} className="form-label">
      {field.name}
      {field.required ? <span className="required-mark" aria-hidden="true">*</span> : null}
      {field.required ? <span className="sr-only"> ({t('editor_required')})</span> : null}
    </label>
  );

  let control: React.ReactNode;
  switch (value.kind) {
    case 'text':
      control =
        field.datatype === 'eztext' ? (
          <textarea {...common} className="textarea" value={value.text} onChange={(e) => onChange({ kind: 'text', text: e.target.value })} />
        ) : field.datatype === 'ezstring' || field.datatype === 'ezemail' || field.datatype === 'ezisbn' ? (
          <input {...common} className="input" type={field.datatype === 'ezemail' ? 'email' : 'text'} value={value.text} onChange={(e) => onChange({ kind: 'text', text: e.target.value })} />
        ) : (
          <div className="gap-card">
            <p>{stored || t('editor_generic_empty')}</p>
            {editOnSiteUrl ? (
              <a className="btn btn-ghost" href={editOnSiteUrl} target="_blank" rel="noopener noreferrer"><Icon name="openExternal" />{t('editor_generic_edit_on_site')}</a>
            ) : null}
          </div>
        );
      break;
    case 'richtext':
      control = <RichTextEditor id={id} value={value.html} labelledBy={labelId} {...(describedBy ? { describedBy } : {})} invalid={!!error} onChange={(html) => onChange({ kind: 'richtext', html })} />;
      break;
    case 'integer':
    case 'float':
      control = (
        <input
          {...common}
          className="input"
          type="number"
          inputMode={value.kind === 'integer' ? 'numeric' : 'decimal'}
          step={value.kind === 'integer' ? 1 : 'any'}
          value={value.value ?? ''}
          onChange={(e) => onChange({ kind: value.kind, value: e.target.value === '' ? null : Number(e.target.value) })}
        />
      );
      break;
    case 'boolean':
      return (
        <div className="form-field">
          <label className="switch">
            <span>{field.name}</span>
            <input type="checkbox" role="switch" checked={value.value} onChange={(e) => onChange({ kind: 'boolean', value: e.target.checked })} aria-describedby={describedBy} />
          </label>
          {field.description ? <span id={helpId} className="form-help">{field.description}</span> : null}
        </div>
      );
    case 'date':
      control = <input {...common} className="input" type="date" value={value.date ?? ''} onChange={(e) => onChange({ kind: 'date', date: e.target.value || null })} />;
      break;
    case 'datetime':
      control = (
        <>
          <input {...common} className="input" type="datetime-local" value={value.datetime ?? ''} onChange={(e) => onChange({ kind: 'datetime', datetime: e.target.value || null })} />
          <span className="form-help">{t('editor_time_zone', { zone: Intl.DateTimeFormat().resolvedOptions().timeZone })}</span>
        </>
      );
      break;
    case 'time':
      control = <input {...common} className="input" type="time" value={value.time ?? ''} onChange={(e) => onChange({ kind: 'time', time: e.target.value || null })} />;
      break;
    case 'url':
      control = (
        <div className="stack" style={{ gap: 'var(--exp-space-sm)' }}>
          <input {...common} className="input" type="url" inputMode="url" placeholder="https://" value={value.url} onChange={(e) => onChange({ ...value, url: e.target.value })} />
          <input className="input" type="text" aria-label={t('editor_url_label', { name: field.name })} placeholder={t('editor_url_label_placeholder')} value={value.label} onChange={(e) => onChange({ ...value, label: e.target.value })} />
        </div>
      );
      break;
    case 'selection':
      control = (
        <select {...common} className="select" multiple={value.names.length > 1} value={value.names} onChange={(e) => onChange({ kind: 'selection', names: [...e.target.selectedOptions].map((o) => o.value).filter(Boolean) })}>
          {!field.required ? <option value="">{t('editor_none')}</option> : null}
          {(field.options ?? []).map((o) => <option key={o.id} value={o.name ?? ''}>{o.name}</option>)}
        </select>
      );
      break;
    case 'keywords':
      control = <input {...common} className="input" type="text" value={value.words.join(', ')} onChange={(e) => onChange({ kind: 'keywords', words: e.target.value.split(',') })} />;
      break;
    case 'relations':
      control = (
        <input
          {...common}
          className="input"
          type="text"
          inputMode="numeric"
          value={value.ids.join(', ')}
          onChange={(e) => onChange({ kind: 'relations', ids: e.target.value.split(/[\s,-]+/).map(Number).filter((n) => Number.isFinite(n) && n > 0) })}
        />
      );
      break;
    case 'file':
      control = (
        <div className="stack" style={{ gap: 'var(--exp-space-sm)' }}>
          <input {...common} type="file" accept={field.datatype === 'ezimage' ? 'image/*' : undefined} onChange={(e) => onChange({ ...value, file: e.target.files?.[0] ?? null })} />
          {field.datatype === 'ezimage' && value.file ? (
            <input
              className="input"
              type="text"
              required={requireAlt}
              aria-label={t('editor_alt_text', { name: field.name })}
              placeholder={t('editor_alt_text_placeholder')}
              value={value.alt ?? ''}
              onChange={(e) => onChange({ ...value, alt: e.target.value })}
            />
          ) : null}
          {stored && !value.file ? <span className="form-help">{t('editor_file_current', { name: stored })}</span> : null}
        </div>
      );
      break;
  }

  return (
    <div className="form-field">
      {label}
      {field.description ? <span id={helpId} className="form-help">{field.description}</span> : null}
      {control}
      {error ? <span id={errId} className="form-error" role="alert"><Icon name="warning" size={16} />{error}</span> : null}
    </div>
  );
}
