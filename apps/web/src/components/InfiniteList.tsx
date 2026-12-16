// SPDX-License-Identifier: GPL-2.0-or-later
import { useEffect, useRef } from 'react';
import { useI18n } from '../i18n/i18n';

/** Loads the next page when the sentinel comes into view; the button stays for keyboard and screen reader users. */
export function LoadMore({ hasMore, loading, onMore }: { hasMore: boolean; loading: boolean; onMore: () => void }) {
  const { t } = useI18n();
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el || !hasMore || typeof IntersectionObserver === 'undefined') return;
    const io = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting) && !loading) onMore();
    }, { rootMargin: '600px' });
    io.observe(el);
    return () => io.disconnect();
  }, [hasMore, loading, onMore]);
  if (!hasMore) return null;
  return (
    <div className="load-more" ref={ref}>
      <button type="button" className="btn" onClick={onMore} disabled={loading} aria-busy={loading}>
        {loading ? t('common_loading') : t('common_load_more')}
      </button>
    </div>
  );
}
