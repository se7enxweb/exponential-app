// SPDX-License-Identifier: GPL-2.0-or-later
// A2 Approvals: the editorial inbox, items waiting for me first; approve, reject or comment.
import { useState } from 'react';
import { EmptyState, ErrorState, TextSkeleton } from '../../components/States';
import { useToast } from '../../components/Toast';
import { useDocumentTitle } from '../../hooks/useDocumentTitle';
import { useOperation, useOperationMutation } from '../../hooks/useOperation';
import { useI18n } from '../../i18n/i18n';
import { Icon } from '../../components/Icon';
import { SetMissing } from './SetMissing';

interface Item { id: number; type?: string; status?: string; waitingForMe?: boolean; title?: string | null; objectId?: number | null; version?: number | null; created?: string | number | null; author?: string | null; name?: string | null }

export function Approvals() {
  const { t, date } = useI18n();
  const toast = useToast();
  const inbox = useOperation<{ items?: Item[]; waitingForMe?: number }>('editorial.inbox', { role: 'approver', limit: 50 });
  const approve = useOperationMutation('editorial.approval.approve', ['editorial.inbox']);
  const reject = useOperationMutation('editorial.approval.reject', ['editorial.inbox']);
  const comment = useOperationMutation('editorial.approval.comment', ['editorial.inbox']);
  const [notes, setNotes] = useState<Record<number, string>>({});
  useDocumentTitle(t('nav_approvals'));
  if (!inbox.available && !inbox.discoveryPending) return <SetMissing set="editorial" />;
  const items = [...(inbox.data?.items ?? [])].sort((a, b) => Number(!!b.waitingForMe) - Number(!!a.waitingForMe));
  const act = (m: typeof approve, item: Item, done: string) =>
    m.mutate({ params: { itemId: item.id }, body: notes[item.id] ? { comment: notes[item.id], text: notes[item.id] } : {} }, { onSuccess: () => toast(done), onError: () => toast(t('error_server_message')) });
  return (
    <div className="page page-narrow">
      <div className="page-header"><h1 className="t-title1">{t('nav_approvals')}</h1></div>
      {inbox.isError ? <ErrorState error={inbox.error} onRetry={() => void inbox.refetch()} /> : !inbox.data ? <TextSkeleton /> : items.length === 0 ? (
        <EmptyState icon="approvals" title={t('admin_approvals_empty')} />
      ) : (
        <ul className="stack" style={{ listStyle: 'none', padding: 0, margin: 0 }}>
          {items.map((item) => (
            <li key={item.id} className="settings-group" style={{ padding: 'var(--exp-space-lg) var(--exp-space-xl)' }}>
              <div className="stack" style={{ gap: 'var(--exp-space-md)' }}>
                <div className="row" style={{ justifyContent: 'space-between' }}>
                  <strong>{item.title ?? item.name ?? `#${item.id}`}</strong>
                  {item.waitingForMe ? <span className="badge badge-warning">{t('admin_waiting_for_me')}</span> : item.status ? <span className="badge">{item.status}</span> : null}
                </div>
                <span className="muted t-footnote">{[item.author, item.version ? t('admin_version', { version: item.version }) : null, item.created ? date(typeof item.created === 'number' ? item.created * 1000 : item.created, 'long') : null].filter(Boolean).join(' · ')}</span>
                <div className="form-field">
                  <label htmlFor={`note-${item.id}`}>{t('admin_comment')}</label>
                  <textarea id={`note-${item.id}`} className="textarea" style={{ minHeight: '4rem' }} value={notes[item.id] ?? ''} onChange={(e) => setNotes((n) => ({ ...n, [item.id]: e.target.value }))} />
                </div>
                <div className="row">
                  {item.waitingForMe ? (
                    <>
                      <button type="button" className="btn btn-primary" onClick={() => act(approve, item, t('admin_approved'))}><Icon name="success" />{t('admin_approve')}</button>
                      <button type="button" className="btn btn-danger" onClick={() => act(reject, item, t('admin_rejected'))}><Icon name="error" />{t('admin_reject')}</button>
                    </>
                  ) : null}
                  <button type="button" className="btn" disabled={!notes[item.id]?.trim()} onClick={() => act(comment, item, t('admin_commented'))}>{t('admin_add_comment')}</button>
                </div>
              </div>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
