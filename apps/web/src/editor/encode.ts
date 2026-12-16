// SPDX-License-Identifier: GPL-2.0-or-later
// Field values of the editor as FieldInput (spec section 9): the datatype's string format of the kernel
// (kernel doc/eng-us/headless/datatypes.md, "Writing fields").
export interface FieldInput {
  identifier: string;
  value?: string | null;
  format?: 'RAW' | 'TEXT' | 'HTML';
  upload?: null;
}

export type EditorValue =
  | { kind: 'text'; text: string }
  | { kind: 'richtext'; html: string }
  | { kind: 'integer'; value: number | null }
  | { kind: 'float'; value: number | null }
  | { kind: 'boolean'; value: boolean }
  | { kind: 'date'; date: string | null }          // yyyy-mm-dd, local
  | { kind: 'datetime'; datetime: string | null }  // yyyy-mm-ddThh:mm, local
  | { kind: 'time'; time: string | null }          // hh:mm
  | { kind: 'url'; url: string; label: string }
  | { kind: 'selection'; names: string[] }
  | { kind: 'relations'; ids: number[] }
  | { kind: 'keywords'; words: string[] }
  | { kind: 'file'; file: Blob | null; alt?: string };

export const CORE_DATATYPES = [
  'ezstring', 'eztext', 'ezxmltext', 'ezinteger', 'ezfloat', 'ezboolean', 'ezdate', 'ezdatetime', 'eztime', 'ezemail', 'ezurl',
  'ezimage', 'ezbinaryfile', 'ezselection', 'ezobjectrelation', 'ezobjectrelationlist', 'ezkeyword',
] as const;
export const HIDDEN_DATATYPES = ['ezuser', 'ezpassword'];

const unix = (d: Date) => String(Math.floor(d.getTime() / 1000));

/** The FieldInput of one field, or null when the field is left out (an empty file field keeps its file). */
export function encodeField(identifier: string, datatype: string, v: EditorValue): FieldInput | null {
  switch (v.kind) {
    case 'text':
      return { identifier, value: v.text };
    case 'richtext':
      return { identifier, value: v.html, format: 'HTML' };
    case 'integer':
      return { identifier, value: v.value === null || Number.isNaN(v.value) ? '' : String(Math.trunc(v.value)) };
    case 'float':
      return { identifier, value: v.value === null || Number.isNaN(v.value) ? '' : String(v.value) };
    case 'boolean':
      return { identifier, value: v.value ? '1' : '0' };
    case 'date': {
      if (!v.date) return { identifier, value: '' };
      const [y, m, d] = v.date.split('-').map(Number);
      return { identifier, value: unix(new Date(y!, m! - 1, d!)) };
    }
    case 'datetime':
      return { identifier, value: v.datetime ? unix(new Date(v.datetime)) : '' };
    case 'time': {
      if (!v.time) return { identifier, value: '' };
      return { identifier, value: v.time };
    }
    case 'url':
      return { identifier, value: v.url ? (v.label ? `${v.url}|${v.label}` : v.url) : '' };
    case 'selection':
      return { identifier, value: v.names.join('|') };
    case 'relations':
      return { identifier, value: datatype === 'ezobjectrelation' ? String(v.ids[0] ?? '') : v.ids.join('-') };
    case 'keywords':
      return { identifier, value: v.words.map((w) => w.trim()).filter(Boolean).join(', ') };
    case 'file':
      return v.file ? { identifier, upload: null, ...(v.alt ? { value: v.alt } : {}) } : null;
  }
}

/** The editor value of a datatype from the stored string of GraphQL formFields (value). */
export function decodeField(datatype: string, stored: string | null): EditorValue {
  const s = stored ?? '';
  switch (datatype) {
    case 'ezxmltext':
      return { kind: 'richtext', html: s };
    case 'ezinteger':
      return { kind: 'integer', value: s === '' ? null : Number(s) };
    case 'ezfloat':
      return { kind: 'float', value: s === '' ? null : Number(s) };
    case 'ezboolean':
      return { kind: 'boolean', value: s === '1' };
    case 'ezdate': {
      const n = Number(s);
      if (!s || !n) return { kind: 'date', date: null };
      const d = new Date(n * 1000);
      return { kind: 'date', date: `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` };
    }
    case 'ezdatetime': {
      const n = Number(s);
      if (!s || !n) return { kind: 'datetime', datetime: null };
      const d = new Date(n * 1000);
      const p = (x: number) => String(x).padStart(2, '0');
      return { kind: 'datetime', datetime: `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}` };
    }
    case 'eztime': {
      if (s === '') return { kind: 'time', time: null };
      const hm = /^(\d{1,2}):(\d{2})/.exec(s);
      if (hm) return { kind: 'time', time: `${hm[1]!.padStart(2, '0')}:${hm[2]}` };
      const n = Number(s); // seconds since midnight, as older kernels stored it
      return { kind: 'time', time: `${String(Math.floor(n / 3600)).padStart(2, '0')}:${String(Math.floor((n % 3600) / 60)).padStart(2, '0')}` };
    }
    case 'ezurl': {
      const [url = '', ...rest] = s.split('|');
      return { kind: 'url', url, label: rest.join('|') };
    }
    case 'ezselection':
      return { kind: 'selection', names: s ? s.split('|').filter(Boolean) : [] };
    case 'ezobjectrelation':
    case 'ezobjectrelationlist':
      return { kind: 'relations', ids: s ? s.split('-').map(Number).filter((n) => Number.isFinite(n) && n > 0) : [] };
    case 'ezkeyword':
      return { kind: 'keywords', words: s ? s.split(',').map((w) => w.trim()).filter(Boolean) : [] };
    case 'ezimage':
    case 'ezbinaryfile':
    case 'ezmedia':
      return { kind: 'file', file: null };
    default:
      return { kind: 'text', text: s };
  }
}
