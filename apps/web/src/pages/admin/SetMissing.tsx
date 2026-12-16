// SPDX-License-Identifier: GPL-2.0-or-later
import { Explain } from '../Gate';
import { useI18n } from '../../i18n/i18n';

/** The explanation card of spec section 15 for a screen whose feature set is off (or not granted). */
export function SetMissing({ set }: { set: string }) {
  const { t } = useI18n();
  return <Explain title={t('admin_set_missing_title')} body={t('admin_set_missing_body', { set })} code={`rest.ini [ApiOperationSettings] EnabledSetList[]=${set}`} />;
}
