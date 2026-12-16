// SPDX-License-Identifier: GPL-2.0-or-later
import { useEffect, useRef } from 'react';
import { useNavigate } from 'react-router';
import { useI18n } from '../i18n/i18n';
import { useApp } from '../state/AppContext';
import type { SiteConfig } from '../config/config';
import { Icon } from './Icon';

export function SiteAvatar({ site }: { site: SiteConfig }) {
  const logo = site.logoUrl ?? null;
  const letters = site.name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]!.toUpperCase()).join('');
  return (
    <span className="site-avatar" aria-hidden="true" style={site.color ? { background: site.color } : undefined}>
      {logo ? <img src={logo} alt="" /> : letters}
    </span>
  );
}

export function SiteSwitcherDialog({ onClose }: { onClose: () => void }) {
  const { t } = useI18n();
  const { sites, site, selectSite, config } = useApp();
  const navigate = useNavigate();
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current;
    if (d && !d.open) d.showModal?.();
    return () => d?.close?.();
  }, []);
  return (
    <dialog ref={ref} className="sheet" aria-labelledby="site-switcher-title" onClose={onClose} onCancel={(e) => { e.preventDefault(); onClose(); }}>
      <div className="sheet-header">
        <h2 id="site-switcher-title" className="t-title3">{t('sites_switch_title')}</h2>
        <button type="button" className="icon-btn" onClick={onClose} aria-label={t('common_close')}><Icon name="close" /></button>
      </div>
      <div className="sheet-body">
        <ul className="site-list">
          {sites.map((s) => (
            <li key={s.id}>
              <button
                type="button"
                className="site-button"
                aria-current={s.id === site?.id ? 'true' : undefined}
                onClick={() => {
                  selectSite(s.id);
                  onClose();
                  navigate('/');
                }}
              >
                <SiteAvatar site={s} />
                <span className="site-meta">
                  <strong>{s.name}</strong>
                  <span className="muted t-footnote">{new URL(s.baseUrl).host}</span>
                </span>
                {s.id === site?.id ? <Icon name="success" label={t('sites_current')} /> : null}
              </button>
            </li>
          ))}
        </ul>
      </div>
      <div className="sheet-footer">
        <button type="button" className="btn" onClick={() => { onClose(); navigate('/settings#sites'); }}>
          <Icon name="settings" />
          {config.sites.allowUserSites ? t('sites_manage') : t('nav_settings')}
        </button>
      </div>
    </dialog>
  );
}
