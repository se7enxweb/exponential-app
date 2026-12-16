// SPDX-License-Identifier: GPL-2.0-or-later
import { createContext, useCallback, useContext, useEffect, useMemo, useState, useSyncExternalStore, type ReactNode } from 'react';
import type { AppConfig, SiteConfig } from '../config/config';
import { I18nProvider, SHIPPED_LOCALES } from '../i18n/i18n';
import { applyTheme } from '../theme/applyTheme';
import { readJson, writeJson } from '../lib/persist';
import { sessions, type Session } from '../auth/sessionStore';
import { DEFAULT_PREFERENCES, pickLocale, type Mode, type Preferences } from './prefs';
import { allSites, currentSite, type SitesState } from './sites';

interface AppContextValue {
  config: AppConfig;
  prefs: Preferences;
  setPrefs: (patch: Partial<Preferences>) => void;
  locale: string;
  sites: SiteConfig[];
  site: SiteConfig | null;
  selectSite: (id: string) => void;
  addSite: (site: SiteConfig) => void;
  removeSite: (id: string) => void;
  moveSite: (id: string, delta: -1 | 1) => void;
  session: Session | null;
  lastMode: Mode;
  setLastMode: (mode: Mode) => void;
}

const AppContext = createContext<AppContextValue | null>(null);

const PREFS_KEY = 'exp.prefs';
const SITES_KEY = 'exp.sites';
const MODE_KEY = 'exp.mode';

export function AppProvider({ config, children }: { config: AppConfig; children: ReactNode }) {
  const [prefs, setPrefsState] = useState<Preferences>(() => ({ ...DEFAULT_PREFERENCES, ...readJson<Partial<Preferences>>(PREFS_KEY, {}) }));
  const [sitesState, setSitesState] = useState<SitesState>(() => ({ userSites: [], currentId: null, order: [], ...readJson<Partial<SitesState>>(SITES_KEY, {}) }));
  const [modes, setModes] = useState<Record<string, Mode>>(() => readJson(MODE_KEY, {}));
  const sessionVersion = useSyncExternalStore(sessions.subscribe, sessions.getVersion, sessions.getVersion);

  const setPrefs = useCallback((patch: Partial<Preferences>) => {
    setPrefsState((p) => {
      const next = { ...p, ...patch };
      writeJson(PREFS_KEY, next);
      return next;
    });
  }, []);
  const updateSites = useCallback((fn: (s: SitesState) => SitesState) => {
    setSitesState((s) => {
      const next = fn(s);
      writeJson(SITES_KEY, next);
      return next;
    });
  }, []);

  const shipped = config.locales.filter((l) => SHIPPED_LOCALES.includes(l));
  const locale = pickLocale(prefs.locale, typeof navigator === 'undefined' ? [] : navigator.languages, shipped.length ? shipped : SHIPPED_LOCALES, config.defaultLocale);

  useEffect(() => {
    const root = document.documentElement;
    root.lang = locale;
    applyTheme(root, prefs, config.brand);
    const media = matchMedia('(prefers-color-scheme: dark)');
    const onChange = () => applyTheme(root, prefs, config.brand);
    media.addEventListener('change', onChange);
    return () => media.removeEventListener('change', onChange);
  }, [prefs, config.brand, locale]);

  const sites = useMemo(() => allSites(config, sitesState), [config, sitesState]);
  const site = useMemo(() => currentSite(config, sitesState), [config, sitesState]);

  useEffect(() => {
    if (site) void sessions.restore(site);
  }, [site]);

  const value = useMemo<AppContextValue>(
    () => ({
      config,
      prefs,
      setPrefs,
      locale,
      sites,
      site,
      selectSite: (id) => updateSites((s) => ({ ...s, currentId: id })),
      addSite: (newSite) => updateSites((s) => ({ ...s, userSites: [...s.userSites.filter((u) => u.id !== newSite.id), newSite], currentId: newSite.id })),
      removeSite: (id) => {
        sessions.signOut(id);
        updateSites((s) => ({ ...s, userSites: s.userSites.filter((u) => u.id !== id), currentId: s.currentId === id ? null : s.currentId, order: s.order.filter((o) => o !== id) }));
      },
      moveSite: (id, delta) =>
        updateSites((s) => {
          const order = allSites(config, s).map((x) => x.id);
          const i = order.indexOf(id);
          const j = i + delta;
          if (i < 0 || j < 0 || j >= order.length) return s;
          [order[i], order[j]] = [order[j]!, order[i]!];
          return { ...s, order };
        }),
      session: site ? sessions.get(site.id) : null,
      lastMode: (site && modes[site.id]) || 'reader',
      setLastMode: (mode) => {
        if (!site) return;
        setModes((m) => {
          const next = { ...m, [site.id]: mode };
          writeJson(MODE_KEY, next);
          return next;
        });
      },
    }),
    // sessionVersion: a sign-in or refresh re-renders the consumers
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [config, prefs, setPrefs, locale, sites, site, modes, updateSites, sessionVersion],
  );

  return (
    <AppContext.Provider value={value}>
      <I18nProvider locale={locale}>{children}</I18nProvider>
    </AppContext.Provider>
  );
}

export function useApp(): AppContextValue {
  const value = useContext(AppContext);
  if (!value) throw new Error('useApp outside AppProvider');
  return value;
}

/** The current site; screens are only rendered when there is one. */
export function useSite(): SiteConfig {
  const { site } = useApp();
  if (!site) throw new Error('no site');
  return site;
}
