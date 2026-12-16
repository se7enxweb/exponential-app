// SPDX-License-Identifier: GPL-2.0-or-later
// The breadcrumb from the location's pathString (spec R2): each ancestor below the site root, read once and cached.
import { useQueries } from '@tanstack/react-query';
import { Link } from 'react-router';
import type { Content } from '@exponentialcms/client-typescript';
import { contentApi } from '../api/content';
import { useI18n } from '../i18n/i18n';
import { useApp, useSite } from '../state/AppContext';

export function ancestorIds(pathString: string, rootId: number | null): number[] {
  const ids = pathString.split('/').filter(Boolean).map(Number);
  const start = rootId !== null ? ids.indexOf(rootId) : -1;
  const from = start >= 0 ? start + 1 : Math.min(2, ids.length);
  return ids.slice(from, -1);
}

export function Breadcrumb({ content, rootId, mode = 'content' }: { content: Content; rootId: number | null; mode?: 'content' | 'browse' }) {
  const site = useSite();
  const { session } = useApp();
  const { t } = useI18n();
  const ids = content.location ? ancestorIds(content.location.pathString, rootId) : [];
  const who = session ? 'user' : 'anon';
  const results = useQueries({
    queries: ids.map((id) => ({
      queryKey: ['crumb', site.id, who, id],
      queryFn: () => contentApi(site).getLocation({ locationId: id }),
      staleTime: 10 * 60 * 1000,
    })),
  });
  const prefix = mode === 'browse' ? '/browse/' : '/location/';
  return (
    <nav className="breadcrumb" aria-label={t('breadcrumb_label')}>
      <ol>
        <li>
          <Link to="/">{t('nav_home')}</Link>
        </li>
        {ids.map((id, i) => (
          <li key={id}>
            <span aria-hidden="true">/</span>
            <Link to={`${prefix}${id}`}>{results[i]?.data?.name ?? '…'}</Link>
          </li>
        ))}
        <li>
          <span aria-hidden="true">/</span>
          <span aria-current="page">{content.name}</span>
        </li>
      </ol>
    </nav>
  );
}
