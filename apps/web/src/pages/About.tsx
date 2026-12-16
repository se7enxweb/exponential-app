// SPDX-License-Identifier: GPL-2.0-or-later
// S2 About (spec section 4): program, version, copyright, license (full text in the app), credits, support,
// extending, build your own, links. Every value comes from the build-info file or the configuration.
import { useEffect, useState } from 'react';
import buildInfo from '../build/build_info.json';
import { Icon } from '../components/Icon';
import { useToast } from '../components/Toast';
import { useDocumentTitle } from '../hooks/useDocumentTitle';
import { useI18n } from '../i18n/i18n';
import { useApp } from '../state/AppContext';
import { docLinks, docsUrl, hostOf, TRY_ONLINE } from '../lib/docs';

function useText(path: string) {
  const [text, setText] = useState<string | null>(null);
  useEffect(() => {
    let alive = true;
    fetch(`${import.meta.env.BASE_URL}${path}`)
      .then((r) => (r.ok ? r.text() : null))
      .then((t) => alive && setText(t))
      .catch(() => alive && setText(null));
    return () => {
      alive = false;
    };
  }, [path]);
  return text;
}

function ExternalLink({ href, children }: { href: string | null; children: React.ReactNode }) {
  if (!href) return null;
  return <li><a href={href} target="_blank" rel="noopener noreferrer">{children} <Icon name="openExternal" size={16} /></a></li>;
}

export function About() {
  const { t, date } = useI18n();
  const { config } = useApp();
  const toast = useToast();
  const license = useText('LICENSE.txt');
  useDocumentTitle(t('about_title'));
  const year = new Date(buildInfo.buildDate).getFullYear();
  const versionLines = [
    t('about_version_line', { version: buildInfo.version }),
    t('about_branch_line', { line: buildInfo.line, branch: buildInfo.branch ?? '', commit: buildInfo.commit ?? '' }),
    buildInfo.tag ? t('about_release_line', { tag: buildInfo.tag }) : t('about_development_build'),
    t('about_released_line', { date: date(buildInfo.released) }),
  ];
  const s = config.support;
  return (
    <div className="page page-narrow">
      <div className="stack" style={{ gap: 'var(--exp-space-3xl)' }}>
        <section aria-labelledby="about-program" className="row" style={{ flexWrap: 'nowrap', gap: 'var(--exp-space-xl)' }}>
          <img src={`${import.meta.env.BASE_URL}icons/icon-192.png`} alt="" width={72} height={72} style={{ borderRadius: 'var(--exp-radius-lg)' }} />
          <div>
            <h1 id="about-program" className="t-title1">{config.app.name}</h1>
            <p className="muted" style={{ margin: 0 }}>{t('about_built_on')}</p>
          </div>
        </section>

        <section aria-labelledby="about-version" className="stack">
          <h2 id="about-version" className="t-title3">{t('about_version_title')}</h2>
          <p style={{ margin: 0 }}>{versionLines.join('. ')}.</p>
          <div><button type="button" className="btn" onClick={() => void navigator.clipboard?.writeText(versionLines.join('\n')).then(() => toast(t('common_copied')))}>{t('common_copy')}</button></div>
        </section>

        <section aria-labelledby="about-docs" className="stack">
          <h2 id="about-docs" className="t-title3">{t('docs_title')}</h2>
          <a className="docs-card" href={docsUrl(config)} target="_blank" rel="noopener noreferrer">
            <Icon name="info" />
            <span>
              <strong>{hostOf(docsUrl(config))} — {t('docs_title')}</strong>
              <span className="muted t-footnote">{t('docs_main_help')}</span>
            </span>
            <Icon name="openExternal" size={18} />
          </a>
          <ul className="bullets">
            {docLinks(config).slice(1).map((l) => (
              <ExternalLink key={l.key} href={l.url}>{t(l.key)}</ExternalLink>
            ))}
          </ul>
        </section>

        <section aria-labelledby="about-try" className="stack">
          <h2 id="about-try" className="t-title3">{t('try_title')}</h2>
          <ul className="bullets">
            <ExternalLink href={TRY_ONLINE.app}>{t('try_app')}</ExternalLink>
            <ExternalLink href={TRY_ONLINE.web}>{t('try_web')}</ExternalLink>
            <ExternalLink href={TRY_ONLINE.webAbout}>{t('try_web_about')}</ExternalLink>
          </ul>
        </section>

        <section aria-labelledby="about-copyright" className="stack">
          <h2 id="about-copyright" className="t-title3">{t('about_copyright_title')}</h2>
          <p style={{ margin: 0 }}>Copyright (C) {config.app.copyrightStartYear} - {year} {config.app.copyrightHolder} {t('about_and_contributors')}</p>
        </section>

        <section aria-labelledby="about-license" className="stack">
          <h2 id="about-license" className="t-title3">{t('about_license_title')}</h2>
          <p style={{ margin: 0 }}>{t('about_license_name')}</p>
          <details className="settings-group" style={{ padding: 'var(--exp-space-md) var(--exp-space-xl)' }}>
            <summary style={{ cursor: 'pointer', minHeight: 'var(--exp-touch-target)', display: 'flex', alignItems: 'center' }}>{t('about_license_show')}</summary>
            <pre className="license-text" tabIndex={0} role="region" aria-label={t('about_license_title')}>{license ?? t('common_loading')}</pre>
          </details>
        </section>

        <section aria-labelledby="about-credits" className="stack">
          <h2 id="about-credits" className="t-title3">{t('about_credits_title')}</h2>
          <ul className="bullets">
            <li>7x</li>
            <li>{t('about_contributors', { names: buildInfo.contributors.join(', ') })}</li>
            <li>{t('about_community')}</li>
            <li><a href={`${import.meta.env.BASE_URL}licenses.txt`} target="_blank" rel="noopener noreferrer">{t('about_licenses')}</a></li>
          </ul>
        </section>

        <section aria-labelledby="about-support" className="stack">
          <h2 id="about-support" className="t-title3">{t('about_support_title')}</h2>
          <ul className="bullets">
            <ExternalLink href={s.forumUrl}>{t('about_support_forum')}</ExternalLink>
            <ExternalLink href={s.wikiUrl}>{t('about_support_wiki')}</ExternalLink>
            <ExternalLink href={s.issuesUrl}>{t('about_support_issues')}</ExternalLink>
            <ExternalLink href={s.commercialUrl}>{t('about_support_commercial')}</ExternalLink>
          </ul>
        </section>

        <section aria-labelledby="about-extending" className="stack">
          <h2 id="about-extending" className="t-title3">{t('about_extending_title')}</h2>
          <ul className="bullets">
            <li>{t('about_extending_config')}</li>
            <li>{t('about_extending_editor')}</li>
            <li>{t('about_extending_client')}</li>
          </ul>
        </section>

        <section aria-labelledby="about-build" className="stack">
          <h2 id="about-build" className="t-title3">{t('about_build_title')}</h2>
          <ol className="bullets">
            <li>{t('about_build_clone')}</li>
            <li>{t('about_build_config')}</li>
            <li>{t('about_build_run')}</li>
            <li>{t('about_build_checklist')}</li>
          </ol>
        </section>

        <section aria-labelledby="about-links" className="stack">
          <h2 id="about-links" className="t-title3">{t('about_links_title')}</h2>
          <ul className="bullets">
            <ExternalLink href={s.websiteUrl}>{s.websiteUrl?.replace(/^https:\/\//, '')}</ExternalLink>
            <ExternalLink href={s.docsUrl}>{s.docsUrl?.replace(/^https:\/\//, '')}</ExternalLink>
            <ExternalLink href={config.app.sourceUrl}>{t('about_source')}</ExternalLink>
            <ExternalLink href={config.app.privacyUrl}>{t('about_privacy')}</ExternalLink>
          </ul>
        </section>
      </div>
    </div>
  );
}
