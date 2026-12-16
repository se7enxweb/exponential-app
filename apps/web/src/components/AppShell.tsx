// SPDX-License-Identifier: GPL-2.0-or-later
// The app shell (spec section 3): site switcher, mode switcher with only the modes the user has, and the
// destinations of the current mode as a sidebar (expanded), a rail (medium) or a bottom navigation (compact).
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router';
import { useRegisterSW } from 'virtual:pwa-register/react';
import { availableModes } from '../api/discovery';
import { useDiscovery } from '../hooks/queries';
import { useOnline } from '../hooks/useOnline';
import { useI18n } from '../i18n/i18n';
import { useApp } from '../state/AppContext';
import type { Mode } from '../state/prefs';
import { Icon, type IconName } from './Icon';
import { SiteAvatar, SiteSwitcherDialog } from './SiteSwitcher';
import { useToast } from './Toast';
import { docsUrl, hostOf } from '../lib/docs';

interface Destination {
  to: string;
  icon: IconName;
  label: string;
  end?: boolean;
}

export function modeOfPath(path: string): Mode {
  if (path.startsWith('/edit')) return 'editor';
  if (path.startsWith('/admin')) return 'admin';
  return 'reader';
}

function useDestinations(mode: Mode): Destination[] {
  const { t } = useI18n();
  if (mode === 'editor') {
    return [
      { to: '/edit/drafts', icon: 'drafts', label: t('nav_drafts') },
      { to: '/edit/new', icon: 'create', label: t('nav_create') },
      { to: '/edit/media', icon: 'media', label: t('nav_media') },
      { to: '/settings', icon: 'settings', label: t('nav_settings') },
    ];
  }
  if (mode === 'admin') {
    return [
      { to: '/admin', icon: 'dashboard', label: t('nav_dashboard'), end: true },
      { to: '/admin/approvals', icon: 'approvals', label: t('nav_approvals') },
      { to: '/admin/notifications', icon: 'notifications', label: t('nav_notifications') },
      { to: '/admin/users', icon: 'users', label: t('nav_users') },
      { to: '/admin/cache', icon: 'cache', label: t('nav_cache') },
      { to: '/admin/system', icon: 'system', label: t('nav_system') },
    ];
  }
  return [
    { to: '/', icon: 'home', label: t('nav_home'), end: true },
    { to: '/browse', icon: 'browse', label: t('nav_browse') },
    { to: '/search', icon: 'search', label: t('nav_search') },
    { to: '/saved', icon: 'saved', label: t('nav_saved') },
    { to: '/settings', icon: 'settings', label: t('nav_settings') },
  ];
}

function UpdatePrompt() {
  const { t } = useI18n();
  const toast = useToast();
  const {
    needRefresh: [needRefresh],
    updateServiceWorker,
  } = useRegisterSW({ immediate: true });
  useEffect(() => {
    if (needRefresh) toast(t('update_available'), { label: t('update_reload'), run: () => void updateServiceWorker(true) });
  }, [needRefresh, toast, t, updateServiceWorker]);
  return null;
}

export function AppShell({ children }: { children?: ReactNode }) {
  const { t } = useI18n();
  const { site, config, session, setLastMode } = useApp();
  const location = useLocation();
  const navigate = useNavigate();
  const online = useOnline();
  const discovery = useDiscovery();
  const [switcher, setSwitcher] = useState(false);
  const mode = modeOfPath(location.pathname);
  const modes = availableModes(discovery.data, !!session, config.modes);
  const destinations = useDestinations(mode);
  const modeList = (['reader', 'editor', 'admin'] as Mode[]).filter((m) => modes[m] || m === mode);
  const compactNav = destinations.slice(0, 5);

  useEffect(() => setLastMode(mode), [mode]); // eslint-disable-line react-hooks/exhaustive-deps

  // keyboard: "/" opens search (spec section 12)
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      const typing = target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName));
      if (e.key === '/' && !typing && !e.metaKey && !e.ctrlKey && !e.altKey) {
        e.preventDefault();
        navigate('/search');
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [navigate]);

  // move focus to the main heading after a route change (not on the first page), for screen readers and keyboard users
  const firstRoute = useRef(true);
  useEffect(() => {
    if (firstRoute.current) {
      firstRoute.current = false;
      return;
    }
    const main = document.getElementById('main');
    if (!main || location.hash) return;
    window.scrollTo({ top: 0 });
    // a screen that focused its own control (search field) keeps it
    if (document.activeElement && document.activeElement !== document.body && main.contains(document.activeElement)) return;
    const h1 = main.querySelector('h1');
    if (h1) {
      h1.setAttribute('tabindex', '-1');
      h1.focus({ preventScroll: true });
    }
  }, [location.pathname, location.hash]);

  const modeHome: Record<Mode, string> = { reader: '/', editor: '/edit/drafts', admin: '/admin' };
  const modeIcon: Record<Mode, IconName> = { reader: 'home', editor: 'edit', admin: 'dashboard' };

  const modeSwitcher =
    modeList.length > 1 ? (
      <nav aria-label={t('mode_switcher_label')} className="segmented">
        {modeList.map((m) => (
          <NavLink key={m} to={modeHome[m]} aria-current={m === mode ? 'page' : undefined} className={() => ''}>
            <Icon name={modeIcon[m]} size={18} />
            {t(`mode_${m}`)}
          </NavLink>
        ))}
      </nav>
    ) : null;

  return (
    <div className="shell">
      <a className="skip-link" href="#main">{t('skip_to_content')}</a>
      <aside className="sidebar" aria-label={t('nav_primary_label')}>
        {site ? (
          <button type="button" className="site-button" onClick={() => setSwitcher(true)} aria-haspopup="dialog">
            <SiteAvatar site={site} />
            <span className="site-meta">
              <strong>{site.name}</strong>
              <span className="muted t-footnote">{config.app.name}</span>
              <span className="sr-only">, {t('sites_switch_title')}</span>
            </span>
          </button>
        ) : null}
        {modeSwitcher}
        <nav aria-label={t(`mode_${mode}`)}>
          <span className="nav-label eyebrow">{t(`mode_${mode}`)}</span>
          {destinations.map((d) => (
            <NavLink key={d.to} to={d.to} end={d.end ?? false}>
              <Icon name={d.icon} />
              <span className="nav-text">{d.label}</span>
            </NavLink>
          ))}
        </nav>
        <div className="sidebar-spacer" />
        <a href={docsUrl(config)} className="nav-footer-link" target="_blank" rel="noopener noreferrer">{t('docs_title')} · {hostOf(docsUrl(config))}</a>
        <NavLink to="/about" className="nav-footer-link">{t('about_title')}</NavLink>
        {!session && site ? (
          <NavLink to={`/signin?return=${encodeURIComponent(location.pathname + location.search)}`} className="btn btn-ghost">
            <Icon name="signin" />
            <span className="sidebar-footer-text">{t('auth_sign_in')}</span>
          </NavLink>
        ) : null}
      </aside>
      <div className="shell-main">
        {!online ? (
          <div className="banner banner-warning app-banner" role="status">
            <Icon name="offline" />
            <span>{t('offline_banner')}</span>
          </div>
        ) : null}
        <header className="topbar">
          {site ? (
            <button type="button" className="icon-btn" onClick={() => setSwitcher(true)} aria-haspopup="dialog">
              <SiteAvatar site={site} />
              <span className="sr-only">{t('sites_switch_button', { name: site.name })}</span>
            </button>
          ) : null}
          <span className="topbar-title t-headline">{site?.name ?? config.app.name}</span>
          <div className="topbar-actions">
            {modeList.length > 1 ? <div className="compact-modes">{modeSwitcher}</div> : null}
            <a href={docsUrl(config)} className="icon-btn" target="_blank" rel="noopener noreferrer" aria-label={`${t('docs_title')} (${hostOf(docsUrl(config))})`} title={t('docs_title')}>
              <Icon name="info" />
            </a>
            <NavLink to="/search" className="icon-btn" aria-label={t('nav_search')}>
              <Icon name="search" />
            </NavLink>
          </div>
        </header>
        <main id="main" tabIndex={-1}>{children ?? <Outlet />}</main>
      </div>
      <nav className="bottom-nav" aria-label={t('nav_primary_label')}>
        {compactNav.map((d) => (
          <NavLink key={d.to} to={d.to} end={d.end ?? false} title={d.label}>
            <span className="nav-pill"><Icon name={d.icon} /></span>
            <span>{d.label}</span>
          </NavLink>
        ))}
      </nav>
      {switcher ? <SiteSwitcherDialog onClose={() => setSwitcher(false)} /> : null}
      <UpdatePrompt />
    </div>
  );
}
