// SPDX-License-Identifier: GPL-2.0-or-later
import { Link } from 'react-router';
import { EmptyState } from '../components/States';
import { useI18n } from '../i18n/i18n';

export function NotFound() {
  const { t } = useI18n();
  return (
    <div className="page page-narrow">
      <h1 className="sr-only">{t('not_found_title')}</h1>
      <EmptyState icon="warning" title={t('not_found_title')} action={<Link className="btn" to="/">{t('nav_home')}</Link>}>
        <p>{t('not_found_body')}</p>
      </EmptyState>
    </div>
  );
}
