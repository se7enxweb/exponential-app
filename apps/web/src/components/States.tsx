// SPDX-License-Identifier: GPL-2.0-or-later
import type { ReactNode } from 'react';
import { useState } from 'react';
import { errorMessageKey, toAppError } from '../api/errors';
import { useI18n } from '../i18n/i18n';
import { Icon, type IconName } from './Icon';

export function EmptyState({ icon = 'info', title, children, action }: { icon?: IconName; title: string; children?: ReactNode; action?: ReactNode }) {
  return (
    <div className="state" role="status">
      <span className="empty-illustration"><Icon name={icon} /></span>
      <h2>{title}</h2>
      {children ? <div>{children}</div> : null}
      {action}
    </div>
  );
}

/** level 1 when the error is the whole page, so the page keeps its main heading. */
export function ErrorState({ error, onRetry, level = 2 }: { error: unknown; onRetry?: () => void; level?: 1 | 2 }) {
  const { t } = useI18n();
  const e = toAppError(error);
  const [copied, setCopied] = useState(false);
  const icon: IconName = e.kind === 'network' ? 'offline' : e.kind === 'forbidden' ? 'lock' : 'error';
  return (
    <div className="state state-error" role="alert">
      <Icon name={icon} />
      {level === 1 ? <h1 className="t-title3">{t(`error_${e.kind}_title`)}</h1> : <h2>{t(`error_${e.kind}_title`)}</h2>}
      <p>{t(errorMessageKey(e.kind), { seconds: e.retryAfter ?? 60 })}</p>
      {e.requestId ? (
        <p className="t-footnote">
          {t('error_request_id_label')} <code>{e.requestId}</code>{' '}
          <button
            type="button"
            className="btn btn-ghost"
            onClick={() => {
              void navigator.clipboard?.writeText(e.requestId ?? '').then(() => setCopied(true));
            }}
          >
            {copied ? t('common_copied') : t('common_copy')}
          </button>
        </p>
      ) : null}
      {onRetry && e.kind !== 'forbidden' && e.kind !== 'not_found' ? (
        <button type="button" className="btn" onClick={onRetry}>
          {t('common_retry')}
        </button>
      ) : null}
    </div>
  );
}

export function CardSkeletons({ count = 6 }: { count?: number }) {
  const { t } = useI18n();
  return (
    <div className="card-grid" role="status" aria-busy="true" aria-label={t('common_loading')}>
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className="skeleton skeleton-card" />
      ))}
    </div>
  );
}

export function TextSkeleton({ lines = 6 }: { lines?: number }) {
  const { t } = useI18n();
  return (
    <div role="status" aria-busy="true" aria-label={t('common_loading')}>
      <div className="skeleton skeleton-line" style={{ width: '30%', height: '0.9rem' }} />
      <div className="skeleton skeleton-line" style={{ width: '80%', height: '2.4rem', margin: '1rem 0' }} />
      {Array.from({ length: lines }, (_, i) => (
        <div key={i} className="skeleton skeleton-line" style={{ width: `${70 + ((i * 37) % 30)}%` }} />
      ))}
    </div>
  );
}
