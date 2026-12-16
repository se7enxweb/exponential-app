// SPDX-License-Identifier: GPL-2.0-or-later
// Documentation and "Try it online" links of spec S2, from support.* of the configuration (defaults in config.ts).
// One list, used by About, Settings and the navigation (doc.exponential.earth in three places).
import { DEFAULT_CONFIG, type AppConfig } from '../config/config';

export interface DocLink {
  key: string;
  url: string;
}

const pick = (value: string | null, fallback: string | null) => (value || fallback || '').replace(/\/+$/, '') || null;

export function docsUrl(config: AppConfig): string {
  return pick(config.support.docsUrl, DEFAULT_CONFIG.support.docsUrl)!;
}

/** The documentation links in the order of spec S2; doc.exponential.earth first. */
export function docLinks(config: AppConfig): DocLink[] {
  const s = config.support;
  const d = DEFAULT_CONFIG.support;
  const links: (DocLink | null)[] = [
    { key: 'docs_main', url: docsUrl(config) },
    s.headlessGuideUrl !== null ? { key: 'docs_headless', url: pick(s.headlessGuideUrl, d.headlessGuideUrl)! } : null,
    s.oauthGuideUrl !== null ? { key: 'docs_oauth', url: pick(s.oauthGuideUrl, d.oauthGuideUrl)! } : null,
    s.wikiUrl ? { key: 'docs_wiki', url: s.wikiUrl } : null,
    s.websiteUrl ? { key: 'docs_website', url: s.websiteUrl } : null,
  ];
  return links.filter((l): l is DocLink => l !== null);
}

/** The online demos ("Try it online"). */
export function tryOnline(config: AppConfig): DocLink[] {
  const s = config.support;
  const d = DEFAULT_CONFIG.support;
  return [
    { key: 'try_app', url: s.flutterWebUrl ?? d.flutterWebUrl! },
    { key: 'try_web', url: s.webAppUrl ?? d.webAppUrl! },
    { key: 'try_web_about', url: s.webAppAboutUrl ?? d.webAppAboutUrl! },
  ];
}

export const hostOf = (url: string) => url.replace(/^https?:\/\//, '').replace(/\/$/, '');
