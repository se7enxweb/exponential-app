import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import en from '../../src/i18n/en.json';
import de from '../../src/i18n/de.json';
import { formatMessage } from '../../src/i18n/format';
import { createI18n } from '../../src/i18n/i18n';

describe('message format', () => {
  it('fills placeholders and plurals', () => {
    const m = '{count, plural, =0 {No items} one {1 item} other {# items}} in {name}';
    expect(formatMessage(m, { count: 0, name: 'A' }, 'en')).toBe('No items in A');
    expect(formatMessage(m, { count: 1, name: 'A' }, 'en')).toBe('1 item in A');
    expect(formatMessage(m, { count: 1234, name: 'A' }, 'en')).toBe('1,234 items in A');
    expect(formatMessage(m, { count: 1234, name: 'A' }, 'de')).toBe('1.234 items in A');
  });
  it('supports select', () => {
    expect(formatMessage('{g, select, a {Alpha} other {Other}}', { g: 'a' }, 'en')).toBe('Alpha');
    expect(formatMessage('{g, select, a {Alpha} other {Other}}', { g: 'z' }, 'en')).toBe('Other');
  });
  it('formats every message of both catalogs without leftovers', () => {
    for (const [locale, catalog] of [['en', en], ['de', de]] as const) {
      const i18n = createI18n(locale);
      for (const key of Object.keys(catalog)) {
        const out = i18n.t(key, { count: 2, formatted: '2', name: 'N', q: 'q', site: 'S', host: 'h', date: 'd', size: 's', used: 'u', quota: 'q', current: 1, total: 2, average: 4, version: 1, hash: 'h', clientId: 'c', seconds: 5 });
        expect(out, `${locale}:${key}`).not.toMatch(/[{}]/);
      }
    }
  });
});

describe('catalogs', () => {
  it('have the same keys in English and German', () => {
    expect(Object.keys(de).sort()).toEqual(Object.keys(en).sort());
  });
  it('use key names screen_element_meaning (spec section 13)', () => {
    for (const key of Object.keys(en)) expect(key).toMatch(/^[a-z0-9]+(_[a-z0-9]+)+$/);
  });
  it('German uses the formal Sie, never du', () => {
    for (const value of Object.values(de)) expect(value).not.toMatch(/\b(du|dich|dir|dein|deine)\b/i);
  });
  it('contain every key the code uses', () => {
    const src = join(import.meta.dirname, '../../src');
    const files: string[] = [];
    const walk = (dir: string) => {
      for (const f of readdirSync(dir)) {
        const p = join(dir, f);
        if (statSync(p).isDirectory()) walk(p);
        else if (/\.tsx?$/.test(f)) files.push(p);
      }
    };
    walk(src);
    const missing: string[] = [];
    for (const file of files) {
      const text = readFileSync(file, 'utf8');
      for (const m of text.matchAll(/\bt\('([a-z0-9_]+)'/g)) if (!(m[1]! in en)) missing.push(`${m[1]} (${file})`);
    }
    expect(missing).toEqual([]);
  });
});
