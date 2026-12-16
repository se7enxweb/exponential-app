// SPDX-License-Identifier: GPL-2.0-or-later
// A4 Users (read-only, gap G8): search accounts and show a profile card with what the server returns for the
// requester's rights. Nothing here is cached offline (spec section 16).
import { useState } from 'react';
import { EmptyState, ErrorState, TextSkeleton } from '../../components/States';
import { useDebounced } from '../../hooks/useDebounced';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOperation } from '../../hooks/useOperation';
import { useI18n } from '../../i18n/i18n';
import { Icon } from '../../components/Icon';
import { SetMissing } from './SetMissing';

interface User { id: number; login: string; email?: string | null; name: string; enabled?: boolean; locked?: boolean; lastLogin?: string | number | null; groups?: ({ name: string } | string)[] }

export function Users() {
  const { t, date } = useI18n();
  const [q, setQ] = useState('');
  const query = useDebounced(q, 300);
  const [selected, setSelected] = useState<number | null>(null);
  const list = useOperation<{ items?: User[]; users?: User[]; total?: number }>('users.list', { q: query || null, limit: 50 });
  const user = useOperation<User>('users.get', { id: selected }, { enabled: selected !== null });
  useDocumentTitle(t('nav_users'));
  if (!list.available && !list.discoveryPending) return <SetMissing set="users" />;
  const items = list.data?.items ?? list.data?.users ?? [];
  return (
    <div className="page">
      <div className="page-header"><h1 className="t-title1">{t('nav_users')}</h1></div>
      <div className="editor-layout with-preview">
        <div className="stack">
          <div className="search-input">
            <Icon name="search" />
            <input className="input" type="search" aria-label={t('admin_users_search')} placeholder={t('admin_users_search')} value={q} onChange={(e) => setQ(e.target.value)} />
          </div>
          {list.isError ? <ErrorState error={list.error} /> : !list.data ? <TextSkeleton /> : items.length === 0 ? <EmptyState icon="users" title={t('admin_users_empty')} /> : (
            <ul className="list">
              {items.map((u) => (
                <li key={u.id}>
                  <button type="button" className="list-row" style={{ width: '100%', border: 0, background: selected === u.id ? 'var(--exp-primary-soft)' : 'none', textAlign: 'start', cursor: 'pointer' }} aria-pressed={selected === u.id} onClick={() => setSelected(u.id)}>
                    <span className="list-thumb"><Icon name="users" /></span>
                    <span className="list-text"><strong>{u.name}</strong><span>{u.login}</span></span>
                    {u.enabled === false ? <span className="badge badge-warning">{t('admin_user_disabled')}</span> : null}
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
        <section aria-live="polite">
          {selected === null ? null : user.isError ? <ErrorState error={user.error} /> : !user.data ? <TextSkeleton lines={4} /> : (
            <div className="settings-group">
              <dl className="facts settings-item" style={{ display: 'grid' }}>
                <dt>{t('admin_user_name')}</dt><dd>{user.data.name}</dd>
                <dt>{t('admin_user_login')}</dt><dd>{user.data.login}</dd>
                {user.data.email ? <><dt>{t('admin_user_email')}</dt><dd>{user.data.email}</dd></> : null}
                <dt>{t('admin_user_state')}</dt><dd>{user.data.enabled === false ? t('admin_user_disabled') : t('admin_user_enabled')}{user.data.locked ? ` · ${t('admin_user_locked')}` : ''}</dd>
                {user.data.lastLogin ? <><dt>{t('admin_user_last_login')}</dt><dd>{date(typeof user.data.lastLogin === 'number' ? user.data.lastLogin * 1000 : user.data.lastLogin, 'long')}</dd></> : null}
                {user.data.groups?.length ? <><dt>{t('admin_user_groups')}</dt><dd>{user.data.groups.map((g) => (typeof g === 'string' ? g : g.name)).join(', ')}</dd></> : null}
              </dl>
            </div>
          )}
        </section>
      </div>
    </div>
  );
}
