// SPDX-License-Identifier: GPL-2.0-or-later
// Sign-in (spec section 6): the site's own login page in the browser (OAuth 2, PKCE S256), or a personal API key.
import { useState, type FormEvent } from 'react';
import { useNavigate, useSearchParams } from 'react-router';
import { AppError } from '../api/errors';
import { beginSignIn, clientIdOf, NO_APP_SIGN_IN } from '../auth/oauth';
import { ErrorState } from '../components/States';
import { sessions } from '../auth/sessionStore';
import { Icon } from '../components/Icon';
import { useDocumentTitle } from '../hooks/useDocumentTitle';
import { useI18n } from '../i18n/i18n';
import { useSite } from '../state/AppContext';

export function SignIn() {
  const { t } = useI18n();
  const site = useSite();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const returnTo = params.get('return')?.startsWith('/') ? params.get('return')! : '/';
  const [keep, setKeep] = useState(false);
  const [busy, setBusy] = useState(false);
  const [key, setKey] = useState('');
  useDocumentTitle(t('auth_sign_in'));

  const [problem, setProblem] = useState<unknown>(null);

  const start = async () => {
    setBusy(true);
    setProblem(null);
    try {
      const url = await beginSignIn(site, { returnTo, keepSignedIn: keep });
      window.location.assign(url);
    } catch (error) {
      // a site without sign-in for apps (before 6.0.15) or out of reach: say so here, never send the user to the
      // site's bare "400 Bad Request"
      setProblem(error);
      setBusy(false);
    }
  };
  const noAppSignIn = problem instanceof AppError && problem.detail === NO_APP_SIGN_IN;
  const useKey = (e: FormEvent) => {
    e.preventDefault();
    if (!key.trim()) return;
    sessions.setApiKey(site.id, key.trim(), keep);
    navigate(returnTo, { replace: true });
  };

  return (
    <div className="page page-narrow">
      <div className="page-header">
        <div>
          <span className="eyebrow">{site.name}</span>
          <h1 className="t-title1">{t('auth_sign_in_title', { site: site.name })}</h1>
        </div>
      </div>
      <div className="stack" style={{ gap: 'var(--exp-space-2xl)' }}>
        <p className="t-callout">{t('auth_sign_in_intro', { host: new URL(site.baseUrl).host })}</p>
        <label className="switch settings-group" style={{ padding: 'var(--exp-space-md) var(--exp-space-xl)' }}>
          <span>
            {t('auth_keep_signed_in')}
            <span className="form-help" style={{ display: 'block' }}>{t('auth_keep_signed_in_help')}</span>
          </span>
          <input type="checkbox" role="switch" checked={keep} onChange={(e) => setKeep(e.target.checked)} />
        </label>
        <div>
          <button type="button" className="btn btn-primary" onClick={() => void start()} disabled={busy} aria-busy={busy}>
            <Icon name="signin" />
            {t('auth_continue_to_site', { host: new URL(site.baseUrl).host })}
          </button>
        </div>
        {noAppSignIn ? (
          <div className="state state-error" role="alert">
            <Icon name="info" />
            <h2>{t('auth_no_app_sign_in_title')}</h2>
            <p>{t('auth_no_app_sign_in_body', { host: new URL(site.baseUrl).host })}</p>
          </div>
        ) : problem ? (
          <ErrorState error={problem} onRetry={() => void start()} />
        ) : null}
        <div className="gap-card">
          <h2><Icon name="info" />{t('auth_client_note_title')}</h2>
          <p>{t('auth_client_note_body', { clientId: clientIdOf(site) })}</p>
        </div>
        <details className="settings-group" open={noAppSignIn || undefined} style={{ padding: 'var(--exp-space-md) var(--exp-space-xl)' }}>
          <summary className="t-headline" style={{ cursor: 'pointer', minHeight: 'var(--exp-touch-target)', display: 'flex', alignItems: 'center' }}>{t('auth_api_key_title')}</summary>
          <form className="stack" onSubmit={useKey} style={{ paddingBottom: 'var(--exp-space-md)', borderTop: 0 }}>
            <p className="muted">{t('auth_api_key_help')}</p>
            <div className="form-field">
              <label htmlFor="api-key">{t('auth_api_key_label')}</label>
              <input id="api-key" className="input" type="password" autoComplete="off" spellCheck={false} value={key} onChange={(e) => setKey(e.target.value)} placeholder="expk_…" />
            </div>
            <div><button type="submit" className="btn" disabled={!key.trim()}>{t('auth_api_key_use')}</button></div>
          </form>
        </details>
      </div>
    </div>
  );
}
