// SPDX-License-Identifier: GPL-2.0-or-later
// Documentation and "Try it online" links (spec S2): one list, used by About, Settings and the navigation.
import type { AppConfig } from '../config/config';

export const DOCS_FALLBACK = 'https://doc.exponential.earth';
export const TRY_ONLINE = {
  app: 'https://se7enxweb.github.io/exponential-app/',
  web: 'https://se7enxweb.github.io/exponential-app/web/',
  webAbout: 'https://se7enxweb.github.io/exponential-app/web/about',
};

export interface DocLink {
  key: string;
  url: string;
}

export function docsUrl(config: AppConfig): string {
  return (config.support.docsUrl || DOCS_FALLBACK).replace(/\/+$/, '');
}

/** The documentation links in their order of importance; doc.exponential.earth first. */
export function docLinks(config: AppConfig): DocLink[] {
  const docs = docsUrl(config);
  const links: DocLink[] = [
    { key: 'docs_main', url: docs },
    { key: 'docs_headless', url: `${docs}/exphelp/viewer/headless/headless-contract.md` },
    // the guide for app sign-in (OAuth): published on doc.exponential.earth as headless/authentication.md
    { key: 'docs_oauth', url: `${docs}/exphelp/viewer/headless/authentication.md` },
  ];
  if (config.support.wikiUrl) links.push({ key: 'docs_wiki', url: config.support.wikiUrl });
  if (config.support.websiteUrl) links.push({ key: 'docs_website', url: config.support.websiteUrl });
  return links;
}

export const hostOf = (url: string) => url.replace(/^https?:\/\//, '').replace(/\/$/, '');
