// SPDX-License-Identifier: GPL-2.0-or-later
// The white-label configuration (spec section 14): built in from config/app.config.json, and read again from
// <base>/app.config.json at start, so one web bundle is rebranded by replacing that file.
import builtIn from '../../../../config/app.config.json';

export interface SiteConfig {
  id: string;
  name: string;
  baseUrl: string;
  siteaccess?: string | null;
  oauth?: { clientId?: string } | null;
  logoUrl?: string | null;
  color?: string | null;
}

export interface AppConfig {
  app: {
    name: string;
    shortName: string;
    bundleId: string;
    urlScheme: string;
    webOrigin: string | null;
    supportUrl: string | null;
    privacyUrl: string | null;
    sourceUrl: string | null;
    copyrightHolder: string;
    copyrightStartYear: number;
  };
  brand: {
    primary: string;
    secondary: string;
    logo: string | null;
    logoDark: string | null;
    appIcon: string | null;
    fontFamily: string | null;
  };
  sites: { default: string | null; allowUserSites: boolean; list: SiteConfig[] };
  modes: { reader: boolean; editor: boolean; admin: boolean };
  features: { offline: boolean; bookmarks: boolean; share: boolean; requireAltText: boolean };
  media: { defaultParentLocationId: number | null; imageAlias: string; thumbnailAlias: string };
  locales: string[];
  defaultLocale: string;
  /** the separate native Apple app; not used by the web app, read so a shared configuration gives no warning */
  apple: { nativeBundleId: string | null; nativeUrlScheme: string | null };
  support: {
    forumUrl: string | null;
    wikiUrl: string | null;
    issuesUrl: string | null;
    commercialUrl: string | null;
    websiteUrl: string | null;
    docsUrl: string | null;
    headlessGuideUrl: string | null;
    oauthGuideUrl: string | null;
    flutterWebUrl: string | null;
    webAppUrl: string | null;
    webAppAboutUrl: string | null;
  };
}

/** The defaults of spec section 14: every missing key takes these. */
export const DEFAULT_CONFIG: AppConfig = {
  app: {
    name: 'Exponential',
    shortName: 'Exponential',
    bundleId: 'earth.exponential.app',
    urlScheme: 'earth.exponential.app',
    webOrigin: 'https://app.exponential.earth',
    supportUrl: 'https://exponential.earth/support',
    privacyUrl: 'https://github.com/se7enxweb/exponential-app/blob/main/docs/privacy.md',
    sourceUrl: 'https://github.com/se7enxweb/exponential-app',
    copyrightHolder: 'Exponential Foundation and 7x',
    copyrightStartYear: 1998,
  },
  brand: { primary: '#F15A28', secondary: '#1F5FD6', logo: null, logoDark: null, appIcon: null, fontFamily: null },
  sites: {
    default: 'demo',
    allowUserSites: true,
    list: [{ id: 'demo', name: 'Exponential Demo', baseUrl: 'https://demo.exponential.earth', siteaccess: null, oauth: { clientId: 'exponential-app' } }],
  },
  modes: { reader: true, editor: true, admin: true },
  features: { offline: true, bookmarks: true, share: true, requireAltText: true },
  media: { defaultParentLocationId: null, imageAlias: 'large', thumbnailAlias: 'small' },
  locales: ['en', 'de'],
  defaultLocale: 'en',
  apple: { nativeBundleId: null, nativeUrlScheme: null },
  support: {
    forumUrl: 'https://share.exponential.earth',
    wikiUrl: 'https://ezpedia.exponential.earth',
    issuesUrl: 'https://github.com/se7enxweb/exponential-app/issues',
    commercialUrl: 'https://se7enx.com',
    websiteUrl: 'https://exponential.earth',
    docsUrl: 'https://doc.exponential.earth',
    headlessGuideUrl: 'https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md',
    oauthGuideUrl: 'https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md',
    flutterWebUrl: 'https://se7enxweb.github.io/exponential-app/',
    webAppUrl: 'https://se7enxweb.github.io/exponential-app/web/',
    webAppAboutUrl: 'https://se7enxweb.github.io/exponential-app/web/about',
  },
};

type Json = Record<string, unknown>;
const isObject = (v: unknown): v is Json => typeof v === 'object' && v !== null && !Array.isArray(v);

/**
 * Merges a configuration over the defaults. Unknown keys are ignored with a warning; values of the wrong type are
 * ignored with a warning and keep the default.
 */
export function mergeConfig(input: unknown, warn: (message: string) => void = console.warn): AppConfig {
  const result = structuredClone(DEFAULT_CONFIG) as unknown as Json;
  if (!isObject(input)) {
    warn('app.config.json: not an object, defaults used');
    return result as unknown as AppConfig;
  }
  const walk = (target: Json, source: Json, path: string) => {
    for (const [key, value] of Object.entries(source)) {
      if (key === '$schema') continue;
      const where = path ? `${path}.${key}` : key;
      if (!(key in target)) {
        warn(`app.config.json: unknown key ${where} ignored`);
        continue;
      }
      const current = target[key];
      if (isObject(current) && !Array.isArray(current)) {
        if (isObject(value)) walk(current, value, where);
        else warn(`app.config.json: ${where} must be an object, default kept`);
        continue;
      }
      const okType =
        value === null
          ? current === null || /^(app|brand|media|apple|support)\./.test(where) || where === 'sites.default'
          : Array.isArray(current)
            ? Array.isArray(value)
            : current === null || typeof current === typeof value;
      if (!okType) {
        warn(`app.config.json: ${where} has the wrong type, default kept`);
        continue;
      }
      target[key] = value;
    }
  };
  walk(result, input, '');
  const config = result as unknown as AppConfig;
  config.sites.list = config.sites.list.filter((site) => {
    const ok = isObject(site) && typeof site.id === 'string' && typeof site.name === 'string' && typeof site.baseUrl === 'string' && /^https:\/\//.test(site.baseUrl);
    if (!ok) warn(`app.config.json: a site entry without id, name or an https baseUrl was ignored`);
    return ok;
  });
  if (!/^#[0-9a-f]{6}$/i.test(config.brand.primary)) {
    warn('app.config.json: brand.primary is not #RRGGBB, default kept');
    config.brand.primary = DEFAULT_CONFIG.brand.primary;
  }
  if (!config.locales.includes(config.defaultLocale)) config.defaultLocale = config.locales[0] ?? 'en';
  return config;
}

export const BUILT_IN_CONFIG: AppConfig = mergeConfig(builtIn, () => undefined);

/** Reads <base>/app.config.json; falls back to the built-in configuration when it cannot be read. */
export async function loadConfig(fetchImpl: typeof fetch = fetch): Promise<AppConfig> {
  try {
    const response = await fetchImpl(`${import.meta.env.BASE_URL}app.config.json`, { cache: 'no-cache' });
    if (!response.ok) return BUILT_IN_CONFIG;
    return mergeConfig(await response.json());
  } catch {
    return BUILT_IN_CONFIG;
  }
}
