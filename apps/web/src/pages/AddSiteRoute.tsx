// SPDX-License-Identifier: GPL-2.0-or-later
// /add-site?url=<site> (spec section 3.3): checks the site (section 7) and offers to add it. Setup > App Connect of a
// site links here.
import { Link, useNavigate, useSearchParams } from 'react-router';
import { useDocumentTitle } from '../hooks/useDocumentTitle';
import { useI18n } from '../i18n/i18n';
import { useApp } from '../state/AppContext';
import { Explain } from './Gate';
import { AddSite } from './Settings';

export function AddSiteRoute() {
  const { t } = useI18n();
  const { config } = useApp();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const url = params.get('url') ?? '';
  useDocumentTitle(t('sites_add_label'));
  if (!config.sites.allowUserSites) return <Explain title={t('sites_add_locked_title')} body={t('sites_add_locked_body', { app: config.app.name })} />;
  return (
    <div className="page page-narrow">
      <div className="page-header"><h1 className="t-title1">{t('sites_add_label')}</h1></div>
      <div className="stack">
        <AddSite initialUrl={url} autoCheck={!!url} onAdded={() => navigate('/', { replace: true })} />
        <div><Link className="btn btn-ghost" to="/">{t('common_cancel')}</Link></div>
      </div>
    </div>
  );
}
