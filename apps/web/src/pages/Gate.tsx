// SPDX-License-Identifier: GPL-2.0-or-later
// Editor and Admin screens exist only for users who have the mode (spec section 2); anyone else gets an
// explanation naming what is missing, never a broken or faked screen (spec section 15).
import type { ReactNode } from 'react';
import { Link, useLocation } from 'react-router';
import { availableModes } from '../api/discovery';
import { Icon } from '../components/Icon';
import { ErrorState, TextSkeleton } from '../components/States';
import { useDiscovery } from '../hooks/queries';
import { useI18n } from '../i18n/i18n';
import { useApp } from '../state/AppContext';

export function ModeGate({ mode, children }: { mode: 'editor' | 'admin'; children: ReactNode }) {
  const { t } = useI18n();
  const { session, config } = useApp();
  const location = useLocation();
  const discovery = useDiscovery();
  if (!config.modes[mode]) return <Explain title={t('gate_mode_off_title')} body={t('gate_mode_off_body')} />;
  if (!session) {
    return (
      <Explain title={t(`gate_${mode}_signin_title`)} body={t(`gate_${mode}_signin_body`)}>
        <Link className="btn btn-primary" to={`/signin?return=${encodeURIComponent(location.pathname + location.search)}`}>
          <Icon name="signin" />{t('auth_sign_in')}
        </Link>
      </Explain>
    );
  }
  if (discovery.isPending) return <div className="page page-narrow"><TextSkeleton lines={3} /></div>;
  if (discovery.isError) return <div className="page page-narrow"><ErrorState error={discovery.error} onRetry={() => void discovery.refetch()} /></div>;
  const modes = availableModes(discovery.data, true, config.modes);
  if (!modes[mode]) {
    if (mode === 'editor') {
      const reason = discovery.data.graphqlError ? 'graphql' : 'rights';
      return <Explain title={t('gate_editor_unavailable_title')} body={t(`gate_editor_unavailable_${reason}`)} code={reason === 'graphql' ? 'graphql.ini [GraphQLSettings] Enabled=enabled' : null} />;
    }
    return <Explain title={t('gate_admin_unavailable_title')} body={t('gate_admin_unavailable_body')} code="rest.ini [ApiOperationSettings] EnabledSetList[]=health" />;
  }
  return <>{children}</>;
}

export function Explain({ title, body, code, children }: { title: string; body: string; code?: string | null; children?: ReactNode }) {
  return (
    <div className="page page-narrow">
      <div className="gap-card stack">
        <h1 className="t-title2" style={{ display: 'flex', gap: 'var(--exp-space-sm)', alignItems: 'center' }}><Icon name="info" />{title}</h1>
        <p>{body}</p>
        {code ? <p><code>{code}</code></p> : null}
        {children ? <div>{children}</div> : null}
      </div>
    </div>
  );
}
