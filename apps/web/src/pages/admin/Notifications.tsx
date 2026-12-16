// SPDX-License-Identifier: GPL-2.0-or-later
// A3 Notifications: list (unread filter), mark read, mark all read, dismiss.
import { useState } from 'react';
import { Icon } from '../../components/Icon';
import { EmptyState, ErrorState, TextSkeleton } from '../../components/States';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOperation, useOperationMutation } from '../../hooks/useOperation';
import { useI18n } from '../../i18n/i18n';
import { SetMissing } from './SetMissing';

interface Notification { id: number; type: string; label?: string | null; title?: string | null; text?: string | null; url?: string | null; created?: string | number | null; read: boolean }

export function Notifications() {
  const { t, date } = useI18n();
  const [unreadOnly, setUnreadOnly] = useState(false);
  const list = useOperation<{ items?: Notification[]; notifications?: Notification[]; total?: number; unread?: number }>('notifications.list', { state: unreadOnly ? 'unread' : null, limit: 50 });
  const markRead = useOperationMutation('notifications.markRead', ['notifications.list', 'notifications.unreadCount']);
  const markAll = useOperationMutation('notifications.markAllRead', ['notifications.list', 'notifications.unreadCount']);
  const dismiss = useOperationMutation('notifications.dismiss', ['notifications.list', 'notifications.unreadCount']);
  useDocumentTitle(t('nav_notifications'));
  if (!list.available && !list.discoveryPending) return <SetMissing set="notifications" />;
  const items = list.data?.items ?? list.data?.notifications ?? [];
  return (
    <div className="page page-narrow">
      <div className="page-header">
        <h1 className="t-title1">{t('nav_notifications')}</h1>
        <div className="row">
          <div role="radiogroup" aria-label={t('admin_filter')} className="segmented">
            <button type="button" role="radio" aria-checked={!unreadOnly} onClick={() => setUnreadOnly(false)}>{t('admin_all')}</button>
            <button type="button" role="radio" aria-checked={unreadOnly} onClick={() => setUnreadOnly(true)}>{t('admin_unread')}</button>
          </div>
          <button type="button" className="btn" disabled={markAll.isPending || !items.some((n) => !n.read)} onClick={() => markAll.mutate({ body: {} })}>{t('admin_mark_all_read')}</button>
        </div>
      </div>
      {list.isError ? <ErrorState error={list.error} onRetry={() => void list.refetch()} /> : !list.data ? <TextSkeleton /> : items.length === 0 ? (
        <EmptyState icon="notifications" title={t('admin_notifications_empty')} />
      ) : (
        <ul className="list">
          {items.map((n) => (
            <li key={n.id} className="list-row" style={{ alignItems: 'flex-start' }}>
              <span className="list-thumb"><Icon name={n.read ? 'notifications' : 'info'} /></span>
              <span className="list-text">
                <strong>{n.title ?? n.label ?? n.type}{!n.read ? <span className="badge" style={{ marginInlineStart: 8 }}>{t('admin_unread_badge')}</span> : null}</strong>
                {n.text ? <span>{n.text}</span> : null}
                <span>{n.created ? date(typeof n.created === 'number' ? n.created * 1000 : n.created, 'long') : ''}</span>
              </span>
              <span className="row">
                {n.url ? <a className="icon-btn" href={n.url} target="_blank" rel="noopener noreferrer" aria-label={t('admin_open_named', { name: n.title ?? n.type })}><Icon name="openExternal" /></a> : null}
                {!n.read ? <button type="button" className="icon-btn" aria-label={t('admin_mark_read_named', { name: n.title ?? n.type })} onClick={() => markRead.mutate({ params: { id: n.id }, body: { read: true } })}><Icon name="success" /></button> : null}
                <button type="button" className="icon-btn" aria-label={t('admin_dismiss_named', { name: n.title ?? n.type })} onClick={() => dismiss.mutate({ params: { id: n.id } })}><Icon name="discard" /></button>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
