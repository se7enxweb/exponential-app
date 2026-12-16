// SPDX-License-Identifier: GPL-2.0-or-later
export type ThemePreference = 'system' | 'light' | 'dark';
export type Mode = 'reader' | 'editor' | 'admin';

export interface Preferences {
  theme: ThemePreference;
  highContrast: boolean;
  /** in-app text size override, 0.85 to 2 (spec S1); null follows the browser */
  textScale: number | null;
  /** UI language; null follows the browser */
  locale: string | null;
  dataSaver: boolean;
  /** offline storage limit in MB (spec section 8: 50 MB to 2 GB, default 200) */
  offlineLimitMb: number;
}

export const DEFAULT_PREFERENCES: Preferences = {
  theme: 'system',
  highContrast: false,
  textScale: null,
  locale: null,
  dataSaver: false,
  offlineLimitMb: 200,
};

export function clampTextScale(value: number): number {
  return Math.min(2, Math.max(0.85, Math.round(value * 100) / 100));
}

/** The UI language: the user's choice, else the first browser language the app ships, else the default. */
export function pickLocale(choice: string | null, browser: readonly string[], shipped: readonly string[], fallback: string): string {
  if (choice && shipped.includes(choice)) return choice;
  for (const tag of browser) {
    const base = tag.toLowerCase().split('-')[0]!;
    if (shipped.includes(base)) return base;
  }
  return shipped.includes(fallback) ? fallback : (shipped[0] ?? 'en');
}
