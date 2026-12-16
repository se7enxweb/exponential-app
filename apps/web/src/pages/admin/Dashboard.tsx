// SPDX-License-Identifier: GPL-2.0-or-later
// A1 Dashboard: a tile per feature set that is on; each opens its screen. Refreshes every 60 s while visible.
import { Link } from 'react-router';
import { Icon, type IconName } from '../../components/Icon';
import { useDiscovery } from '../../hooks/queries';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOperation } from '../../hooks/useOperation';
import { useI18n } from '../../i18n/i18n';
import type { HealthStatus } from './System';

function Tile({ icon, title, value, to, state }: { icon: IconName; title: string; value: string; to: string; state?: 'ok' | 'warn' }) {
  return (
    <div className="tile">
      <span className="row muted"><Icon name={icon} size={20} /><Link to={to} className="tile-link">{title}</Link></span>
      <span className="tile-value">{value}</span>
      {state ? <span className={`badge ${state === 'ok' ? 'badge-success' : 'badge-warning'}`}><Icon name={state === 'ok' ? 'success' : 'warning'} size={14} />{state}</span> : null}
    </div>
  );
}

export function Dashboard() {
  const { t, number } = useI18n();
  const discovery = useDiscovery();
  const every = { refetchInterval: 60_000 };
  const health = useOperation<HealthStatus>('health.status', {}, every);
  const unread = useOperation<{ unread?: number; count?: number }>('notifications.unreadCount', {}, every);
  const inbox = useOperation<{ waitingForMe?: number; waiting?: number }>('editorial.inbox', { role: 'approver', limit: 1 }, every);
  const cache = useOperation<{ http?: { enabled?: boolean; hits?: number } }>('cache.status', {}, every);
  useDocumentTitle(t('nav_dashboard'));
  const any = health.available || unread.available || inbox.available || cache.available;
  return (
    <div className="page">
      <div className="page-header"><h1 className="t-title1">{t('nav_dashboard')}</h1></div>
      {!any && !discovery.isPending ? <p className="muted">{t('admin_dashboard_empty', { sets: discovery.data?.sets.join(', ') || '–' })}</p> : null}
      <div className="tile-grid">
        {health.available ? <Tile icon="system" title={t('nav_system')} value={health.data?.status ?? '…'} to="/admin/system" state={health.data ? (health.data.status === 'ok' ? 'ok' : 'warn') : undefined} /> : null}
        {inbox.available ? <Tile icon="approvals" title={t('nav_approvals')} value={inbox.data ? number(inbox.data.waitingForMe ?? 0) : '…'} to="/admin/approvals" /> : null}
        {unread.available ? <Tile icon="notifications" title={t('admin_unread')} value={unread.data ? number(unread.data.unread ?? unread.data.count ?? 0) : '…'} to="/admin/notifications" /> : null}
        {cache.available ? <Tile icon="cache" title={t('nav_cache')} value={cache.data ? (cache.data.http?.enabled ? t('system_on') : t('system_off')) : '…'} to="/admin/cache" /> : null}
        <Tile icon="system" title={t('about_site_kernel')} value={discovery.data ? discovery.data.version.kernel : '…'} to="/admin/system" />
      </div>
    </div>
  );
}
