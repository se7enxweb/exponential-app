// SPDX-License-Identifier: GPL-2.0-or-later
// S1 Settings: sites, account, appearance, language, text size, offline storage, data saver, about.
import { useEffect, useRef, useState, type FormEvent } from 'react';
import { Link, useLocation, useNavigate } from 'react-router';
import { useQueryClient } from '@tanstack/react-query';
import { SCHEMA_HASH } from '@exponentialcms/client-typescript';
import { schemaDrift } from '../api/content';
import { probeSite } from '../api/probe';
import { slugFromUrl } from '../api/site';
import { sessions } from '../auth/sessionStore';
import { Icon } from '../components/Icon';
import { SiteAvatar } from '../components/SiteSwitcher';
import { useToast } from '../components/Toast';
import { useDiscovery } from '../hooks/queries';
import { useDocumentTitle } from '../hooks/useDocumentTitle';
import { SHIPPED_LOCALES, useI18n } from '../i18n/i18n';
import { clearPins, storageEstimate, usePinned } from '../offline/pins';
import { useApp } from '../state/AppContext';
import { clampTextScale, type ThemePreference } from '../state/prefs';
import { normalizeSiteUrl, uniqueSiteId } from '../state/sites';
import { docLinks, hostOf } from '../lib/docs';

export function AddSite({ initialUrl = '', autoCheck = false, onAdded }: { initialUrl?: string; autoCheck?: boolean; onAdded?: (id: string) => void }) {
  const { t } = useI18n();
  const { addSite, sites } = useApp();
  const toast = useToast();
  const [url, setUrl] = useState(initialUrl);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [found, setFound] = useState<{ baseUrl: string; name: string } | null>(null);
  const submit = async (e?: FormEvent) => {
    e?.preventDefault();
    setError(null);
    const baseUrl = normalizeSiteUrl(url);
    if (!baseUrl) {
      setError(t('sites_add_error_invalid'));
      return;
    }
    setBusy(true);
    const result = await probeSite(baseUrl);
    setBusy(false);
    if (!result.ok) {
      setError(t(`sites_add_error_${result.reason}`));
      return;
    }
    const existing = sites.find((x) => x.baseUrl.replace(/\/+$/, '') === baseUrl);
    if (existing) {
      setError(t('sites_add_error_exists', { name: existing.name }));
      return;
    }
    setFound({ baseUrl, name: result.name });
  };
  const started = useRef(false);
  useEffect(() => {
    if (autoCheck && initialUrl && !started.current) {
      started.current = true;
      void submit();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [autoCheck, initialUrl]);
  if (found) {
    return (
      <div className="stack" role="group" aria-labelledby="confirm-site">
        <p id="confirm-site">{t('sites_add_confirm', { name: found.name, host: new URL(found.baseUrl).host })}</p>
        <div className="row">
          <button
            type="button"
            className="btn btn-primary"
            onClick={() => {
              const id = uniqueSiteId(slugFromUrl(found.baseUrl), sites.map((s) => s.id));
              addSite({ id, name: found.name, baseUrl: found.baseUrl, siteaccess: null, oauth: null });
              toast(t('sites_added', { name: found.name }));
              onAdded?.(id);
              setFound(null);
              setUrl('');
            }}
          >
            {t('sites_add_button')}
          </button>
          <button type="button" className="btn" onClick={() => setFound(null)}>{t('common_cancel')}</button>
        </div>
      </div>
    );
  }
  return (
    <form className="stack" onSubmit={(e) => void submit(e)} noValidate>
      <div className="form-field">
        <label htmlFor="site-url">{t('sites_add_label')}</label>
        <input id="site-url" className="input" type="url" inputMode="url" autoComplete="url" placeholder="https://www.example.com" value={url} onChange={(e) => setUrl(e.target.value)} aria-invalid={!!error} aria-describedby={error ? 'site-url-error' : 'site-url-help'} />
        {error ? <span id="site-url-error" className="form-error"><Icon name="warning" size={16} />{error}</span> : <span id="site-url-help" className="form-help">{t('sites_add_help')}</span>}
      </div>
      <div><button type="submit" className="btn" disabled={busy || !url.trim()}>{busy ? t('sites_add_checking') : t('sites_add_check')}</button></div>
    </form>
  );
}

export function Settings() {
  const { t, bytes, locale } = useI18n();
  const app = useApp();
  const { config, prefs, setPrefs, sites, site, session, removeSite, moveSite, selectSite } = app;
  const discovery = useDiscovery();
  const navigate = useNavigate();
  const location = useLocation();
  const client = useQueryClient();
  const toast = useToast();
  const pins = usePinned(site?.id ?? '');
  const [estimate, setEstimate] = useState<{ usage: number; quota: number } | null>(null);
  useDocumentTitle(t('nav_settings'));

  useEffect(() => {
    void storageEstimate().then(setEstimate);
  }, [pins.length]);
  useEffect(() => {
    if (location.hash) document.getElementById(location.hash.slice(1))?.scrollIntoView();
  }, [location.hash]);

  const drift = schemaDrift();
  const themes: { value: ThemePreference; icon: 'themeSystem' | 'themeLight' | 'themeDark' }[] = [
    { value: 'system', icon: 'themeSystem' },
    { value: 'light', icon: 'themeLight' },
    { value: 'dark', icon: 'themeDark' },
  ];
  const userSiteIds = new Set(sites.filter((s) => !config.sites.list.some((c) => c.id === s.id)).map((s) => s.id));

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1 className="t-title1">{t('nav_settings')}</h1>
      </div>
      <div className="stack" style={{ gap: 'var(--exp-space-3xl)' }}>
        <section id="sites" aria-labelledby="sites-title" className="stack">
          <h2 id="sites-title" className="t-title3">{t('settings_sites_title')}</h2>
          <div className="settings-group">
            {sites.map((s, i) => (
              <div key={s.id} className="settings-item">
                <div className="row" style={{ flexWrap: 'nowrap' }}>
                  <SiteAvatar site={s} />
                  <div style={{ minWidth: 0 }}>
                    <strong>{s.name}</strong>
                    <div className="muted t-footnote">{new URL(s.baseUrl).host}{s.id === site?.id ? ` · ${t('sites_current')}` : ''}</div>
                  </div>
                </div>
                <div className="row">
                  {s.id !== site?.id ? <button type="button" className="btn btn-ghost" onClick={() => { selectSite(s.id); navigate('/'); }}>{t('sites_open')}</button> : null}
                  <button type="button" className="icon-btn" disabled={i === 0} aria-label={t('sites_move_up', { name: s.name })} onClick={() => moveSite(s.id, -1)}><Icon name="chevron" className="rot-up" /></button>
                  <button type="button" className="icon-btn" disabled={i === sites.length - 1} aria-label={t('sites_move_down', { name: s.name })} onClick={() => moveSite(s.id, 1)}><Icon name="chevron" className="rot-down" /></button>
                  {userSiteIds.has(s.id) ? (
                    <button type="button" className="icon-btn" aria-label={t('sites_remove', { name: s.name })} onClick={() => { removeSite(s.id); toast(t('sites_removed', { name: s.name })); }}><Icon name="discard" /></button>
                  ) : null}
                </div>
              </div>
            ))}
          </div>
          {config.sites.allowUserSites ? <AddSite /> : null}
        </section>

        <section id="account" aria-labelledby="account-title" className="stack">
          <h2 id="account-title" className="t-title3">{t('settings_account_title')}</h2>
          <div className="settings-group">
            <div className="settings-item">
              <div>
                {session ? (
                  <>
                    <strong>{discovery.data?.session?.currentUser?.name ?? t('account_signed_in')}</strong>
                    <div className="muted t-footnote">{session.kind === 'apikey' ? t('account_signed_in_with_key') : t('account_signed_in_oauth', { site: site?.name ?? '' })}</div>
                  </>
                ) : (
                  <>
                    <strong>{t('account_anonymous')}</strong>
                    <div className="muted t-footnote">{t('account_anonymous_help')}</div>
                  </>
                )}
              </div>
              {session && site ? (
                <button
                  type="button"
                  className="btn"
                  onClick={() => {
                    sessions.signOut(site.id);
                    // spec section 8: sign-out deletes the site's private cache
                    client.removeQueries({ predicate: (q) => q.queryKey[1] === site.id && q.queryKey[2] !== 'anon' });
                    toast(t('account_signed_out'));
                  }}
                >
                  <Icon name="signout" />{t('auth_sign_out')}
                </button>
              ) : (
                <Link className="btn btn-primary" to="/signin"><Icon name="signin" />{t('auth_sign_in')}</Link>
              )}
            </div>
          </div>
        </section>

        <section aria-labelledby="appearance-title" className="stack">
          <h2 id="appearance-title" className="t-title3">{t('settings_appearance_title')}</h2>
          <div className="settings-group">
            <div className="settings-item">
              <span id="theme-label">{t('settings_theme')}</span>
              <div role="radiogroup" aria-labelledby="theme-label" className="segmented">
                {themes.map((th) => (
                  <button key={th.value} type="button" role="radio" aria-checked={prefs.theme === th.value} onClick={() => setPrefs({ theme: th.value })}>
                    <Icon name={th.icon} size={18} />{t(`settings_theme_${th.value}`)}
                  </button>
                ))}
              </div>
            </div>
            <label className="switch settings-item">
              <span>
                {t('settings_high_contrast')}
                <span className="form-help" style={{ display: 'block' }}>{t('settings_high_contrast_help')}</span>
              </span>
              <input type="checkbox" role="switch" checked={prefs.highContrast} onChange={(e) => setPrefs({ highContrast: e.target.checked })} />
            </label>
            <div className="settings-item">
              <label htmlFor="text-size">{t('settings_text_size')}</label>
              <div className="row">
                <input
                  id="text-size"
                  type="range"
                  min={85}
                  max={200}
                  step={5}
                  value={Math.round((prefs.textScale ?? 1) * 100)}
                  aria-valuetext={`${Math.round((prefs.textScale ?? 1) * 100)} %`}
                  onChange={(e) => setPrefs({ textScale: clampTextScale(Number(e.target.value) / 100) })}
                />
                <output htmlFor="text-size" className="t-subhead" style={{ minWidth: '3.5rem' }}>{Math.round((prefs.textScale ?? 1) * 100)} %</output>
                <button type="button" className="btn btn-ghost" disabled={prefs.textScale === null} onClick={() => setPrefs({ textScale: null })}>{t('settings_text_size_follow')}</button>
              </div>
            </div>
          </div>
        </section>

        <section aria-labelledby="language-title" className="stack">
          <h2 id="language-title" className="t-title3">{t('settings_language_title')}</h2>
          <div className="settings-group">
            <div className="settings-item">
              <label htmlFor="ui-language">{t('settings_language')}</label>
              <select id="ui-language" className="select" style={{ maxWidth: '16rem' }} value={prefs.locale ?? ''} onChange={(e) => setPrefs({ locale: e.target.value || null })}>
                <option value="">{t('settings_language_system')}</option>
                {SHIPPED_LOCALES.filter((l) => config.locales.includes(l)).map((l) => (
                  <option key={l} value={l} lang={l}>{new Intl.DisplayNames([l], { type: 'language' }).of(l)}</option>
                ))}
              </select>
            </div>
          </div>
        </section>

        <section aria-labelledby="data-title" className="stack">
          <h2 id="data-title" className="t-title3">{t('settings_data_title')}</h2>
          <div className="settings-group">
            <label className="switch settings-item">
              <span>
                {t('settings_data_saver')}
                <span className="form-help" style={{ display: 'block' }}>{t('settings_data_saver_help')}</span>
              </span>
              <input type="checkbox" role="switch" checked={prefs.dataSaver} onChange={(e) => setPrefs({ dataSaver: e.target.checked })} />
            </label>
            <div className="settings-item">
              <div>
                {t('settings_offline_storage')}
                <div className="form-help">
                  {estimate ? t('settings_offline_usage', { used: bytes(estimate.usage), quota: bytes(estimate.quota) }) : t('settings_offline_usage_unknown')}
                  {' · '}
                  {t('settings_offline_pins', { count: pins.length })}
                </div>
              </div>
              <button
                type="button"
                className="btn btn-danger"
                onClick={() => {
                  void (async () => {
                    if (site) await clearPins(site.id);
                    if (typeof caches !== 'undefined') await Promise.all(['exp-api', 'exp-images'].map((c) => caches.delete(c)));
                    client.clear();
                    localStorage.removeItem('exp.query-cache');
                    setEstimate(await storageEstimate());
                    toast(t('settings_offline_cleared'));
                  })();
                }}
              >
                {t('settings_offline_clear')}
              </button>
            </div>
          </div>
        </section>

        <section id="help" aria-labelledby="help-title" className="stack">
          <h2 id="help-title" className="t-title3">{t('settings_help_title')}</h2>
          <div className="settings-group">
            {docLinks(config).map((l) => (
              <div key={l.key} className="settings-item">
                <a href={l.url} target="_blank" rel="noopener noreferrer">
                  {l.key === 'docs_main' ? `${hostOf(l.url)} — ${t('docs_title')}` : t(l.key)} <Icon name="openExternal" size={16} />
                </a>
              </div>
            ))}
          </div>
        </section>

        <section id="about" aria-labelledby="about-title" className="stack">
          <h2 id="about-title" className="t-title3">{t('settings_about_title')}</h2>
          <div className="settings-group">
            <dl className="facts settings-item" style={{ display: 'grid' }}>
              <dt>{t('about_app')}</dt>
              <dd>{config.app.name} {__APP_VERSION__} ({__APP_COMMIT__})</dd>
              {discovery.data ? (
                <>
                  <dt>{t('about_site_kernel')}</dt>
                  <dd>Exponential {discovery.data.version.kernel} · {t('about_api_version', { version: discovery.data.version.api })}</dd>
                  <dt>{t('about_schema')}</dt>
                  <dd>
                    {discovery.data.version.schemaHash}
                    {drift || discovery.data.version.schemaHash !== SCHEMA_HASH ? <span className="muted"> · {t('about_schema_client', { hash: SCHEMA_HASH })}</span> : null}
                  </dd>
                  <dt>{t('about_feature_sets')}</dt>
                  <dd>{discovery.data.sets.length ? discovery.data.sets.join(', ') : t('about_feature_sets_none')}</dd>
                </>
              ) : null}
              <dt>{t('about_language')}</dt>
              <dd>{locale}</dd>
              <dt>{t('about_license')}</dt>
              <dd>GPL-2.0-or-later</dd>
            </dl>
            <div className="settings-item row">
              <Link className="btn" to="/about"><Icon name="info" />{t('about_title')}</Link>
              {config.app.sourceUrl ? <a className="btn btn-ghost" href={config.app.sourceUrl} target="_blank" rel="noopener noreferrer"><Icon name="openExternal" />{t('about_source')}</a> : null}
              <a className="btn btn-ghost" href={`${import.meta.env.BASE_URL}licenses.txt`} target="_blank" rel="noopener noreferrer"><Icon name="info" />{t('about_licenses')}</a>
              {config.app.privacyUrl ? <a className="btn btn-ghost" href={config.app.privacyUrl} target="_blank" rel="noopener noreferrer"><Icon name="lock" />{t('about_privacy')}</a> : null}
              {config.app.supportUrl ? <a className="btn btn-ghost" href={config.app.supportUrl} target="_blank" rel="noopener noreferrer"><Icon name="info" />{t('about_support')}</a> : null}
            </div>
          </div>
        </section>
      </div>
    </div>
  );
}
