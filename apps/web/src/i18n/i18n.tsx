// SPDX-License-Identifier: GPL-2.0-or-later
import { createContext, useContext, useMemo, type ReactNode } from 'react';
import en from './en.json';
import de from './de.json';
import { formatMessage, type Params } from './format';

export const CATALOGS: Record<string, Record<string, string>> = { en, de };
export const SHIPPED_LOCALES = Object.keys(CATALOGS);

export interface I18n {
  locale: string;
  t: (key: string, params?: Params) => string;
  date: (value: string | number | Date | null | undefined, style?: 'short' | 'medium' | 'long') => string;
  relative: (value: string | number | Date) => string;
  number: (value: number) => string;
  bytes: (value: number) => string;
}

export function createI18n(locale: string): I18n {
  const catalog: Record<string, string> = CATALOGS[locale] ?? en;
  const t = (key: string, params: Params = {}) => {
    const message = catalog[key] ?? (en as Record<string, string>)[key];
    if (message === undefined) {
      if (import.meta.env.DEV) console.warn(`i18n: missing key ${key}`);
      return key;
    }
    return formatMessage(message, params, locale);
  };
  const dateFormats = {
    short: new Intl.DateTimeFormat(locale, { dateStyle: 'short' }),
    medium: new Intl.DateTimeFormat(locale, { dateStyle: 'medium' }),
    long: new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeStyle: 'short' }),
  };
  const rtf = new Intl.RelativeTimeFormat(locale, { numeric: 'auto' });
  const nf = new Intl.NumberFormat(locale);
  return {
    locale,
    t,
    date: (value, style = 'medium') => {
      if (value === null || value === undefined || value === '') return '';
      const d = value instanceof Date ? value : new Date(value);
      return Number.isNaN(d.getTime()) ? '' : dateFormats[style].format(d);
    },
    relative: (value) => {
      const d = value instanceof Date ? value : new Date(value);
      const seconds = Math.round((d.getTime() - Date.now()) / 1000);
      const abs = Math.abs(seconds);
      if (abs < 60) return rtf.format(seconds, 'second');
      if (abs < 3600) return rtf.format(Math.round(seconds / 60), 'minute');
      if (abs < 86400) return rtf.format(Math.round(seconds / 3600), 'hour');
      if (abs < 86400 * 30) return rtf.format(Math.round(seconds / 86400), 'day');
      if (abs < 86400 * 365) return rtf.format(Math.round(seconds / (86400 * 30)), 'month');
      return rtf.format(Math.round(seconds / (86400 * 365)), 'year');
    },
    number: (value) => nf.format(value),
    bytes: (value) => {
      const units = ['byte', 'kilobyte', 'megabyte', 'gigabyte'] as const;
      let v = value;
      let i = 0;
      while (v >= 1024 && i < units.length - 1) {
        v /= 1024;
        i++;
      }
      return new Intl.NumberFormat(locale, { style: 'unit', unit: units[i], unitDisplay: 'short', maximumFractionDigits: i === 0 ? 0 : 1 }).format(v);
    },
  };
}

const I18nContext = createContext<I18n>(createI18n('en'));

export function I18nProvider({ locale, children }: { locale: string; children: ReactNode }) {
  const value = useMemo(() => createI18n(locale), [locale]);
  return <I18nContext.Provider value={value}>{children}</I18nContext.Provider>;
}

export function useI18n(): I18n {
  return useContext(I18nContext);
}
