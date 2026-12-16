// SPDX-License-Identifier: GPL-2.0-or-later
import { useEffect, useRef, useState } from 'react';
import { Link, useNavigate } from 'react-router';
import { completeSignIn } from '../auth/oauth';
import { sessions } from '../auth/sessionStore';
import { ErrorState, TextSkeleton } from '../components/States';
import { useI18n } from '../i18n/i18n';
import { useApp } from '../state/AppContext';

export function OAuthCallback() {
  const { t } = useI18n();
  const { sites, selectSite } = useApp();
  const navigate = useNavigate();
  const [error, setError] = useState<unknown>(null);
  const started = useRef(false);
  useEffect(() => {
    if (started.current) return;
    started.current = true;
    completeSignIn(window.location.search, sites)
      .then((result) => {
        sessions.setTokens(result.siteId, result.tokens, result.keepSignedIn);
        selectSite(result.siteId);
        navigate(result.returnTo, { replace: true });
      })
      .catch(setError);
  }, [sites, selectSite, navigate]);
  return (
    <div className="page page-narrow">
      <h1 className="t-title1" style={{ marginBottom: 'var(--exp-space-2xl)' }}>{t('auth_callback_title')}</h1>
      {error ? (
        <div className="stack">
          <ErrorState error={error} />
          <Link className="btn" to="/signin">{t('auth_try_again')}</Link>
        </div>
      ) : (
        <TextSkeleton lines={2} />
      )}
    </div>
  );
}
