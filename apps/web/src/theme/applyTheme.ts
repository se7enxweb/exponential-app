// SPDX-License-Identifier: GPL-2.0-or-later
import tokens from './tokens.generated.json';
import { ensureContrast, onColor } from './color';
import type { Preferences } from '../state/prefs';

export interface BrandColors {
  light: { primary: string; onPrimary: string; secondary: string };
  dark: { primary: string; onPrimary: string; secondary: string };
}

/**
 * The brand colors made accessible (spec section 11): text-strength contrast (4.5:1) against the background of
 * each scheme, and the label color with the better contrast on a primary fill. The dark primary of the tokens is
 * used for the default brand; a white-label primary is shifted lighter for dark.
 */
export function brandColors(primary: string, secondary: string, highContrast = false): BrandColors {
  const ratio = highContrast ? 7 : 4.5;
  const lightBg = tokens.light['--exp-color-background'];
  const darkBg = tokens.dark['--exp-color-background'];
  const isDefault = primary.toUpperCase() === tokens.light['--exp-color-primary'].toUpperCase();
  const lightPrimary = ensureContrast(primary, lightBg, ratio);
  const darkPrimary = ensureContrast(isDefault ? tokens.dark['--exp-color-primary'] : primary, darkBg, ratio);
  return {
    light: { primary: lightPrimary, onPrimary: onColor(lightPrimary), secondary: ensureContrast(secondary, lightBg, 3) },
    dark: { primary: darkPrimary, onPrimary: onColor(darkPrimary), secondary: ensureContrast(secondary, darkBg, 3) },
  };
}

export function resolvedScheme(theme: Preferences['theme'], media: Pick<MediaQueryList, 'matches'> | null): 'light' | 'dark' {
  if (theme === 'light' || theme === 'dark') return theme;
  return media?.matches ? 'dark' : 'light';
}

export function applyTheme(root: HTMLElement, prefs: Preferences, brand: { primary: string; secondary: string; fontFamily: string | null }) {
  const media = typeof matchMedia === 'function' ? matchMedia('(prefers-color-scheme: dark)') : null;
  const scheme = resolvedScheme(prefs.theme, media);
  root.dataset.theme = scheme;
  root.dataset.contrast = prefs.highContrast ? 'high' : 'normal';
  const colors = brandColors(brand.primary, brand.secondary, prefs.highContrast)[scheme];
  root.style.setProperty('--exp-color-primary', colors.primary);
  root.style.setProperty('--exp-color-focus', colors.primary);
  root.style.setProperty('--exp-color-text-on-primary', colors.onPrimary);
  root.style.setProperty('--exp-color-secondary', colors.secondary);
  if (brand.fontFamily) root.style.setProperty('--exp-font-ui', `${brand.fontFamily}, var(--exp-font-ui-fallback)`);
  // rem-based tokens: the in-app text size scales the root font size (100% = the browser's own size)
  root.style.fontSize = prefs.textScale ? `${prefs.textScale * 100}%` : '';
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.setAttribute('content', scheme === 'dark' ? tokens.dark['--exp-color-surface'] : tokens.light['--exp-color-surface']);
}
