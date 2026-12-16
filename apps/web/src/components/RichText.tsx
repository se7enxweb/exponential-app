// SPDX-License-Identifier: GPL-2.0-or-later
import { useMemo, type MouseEvent } from 'react';
import { useNavigate } from 'react-router';
import { apiOrigin, publicOrigin } from '../api/site';
import { prepareRichText } from '../lib/richtext';
import { useSite } from '../state/AppContext';

export function RichText({ html, className = 'prose' }: { html: string; className?: string }) {
  const site = useSite();
  const navigate = useNavigate();
  const prepared = useMemo(() => {
    const origins = [...new Set([publicOrigin(site), apiOrigin(site)])];
    return prepareRichText(html, origins, publicOrigin(site));
  }, [html, site]);
  const onClick = (event: MouseEvent<HTMLDivElement>) => {
    const anchor = (event.target as HTMLElement).closest('a[data-route]');
    if (!anchor || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    navigate(anchor.getAttribute('data-route')!);
  };
  // sanitized by prepareRichText (DOMPurify with an allow list of tags and attributes)
  return <div className={className} onClick={onClick} dangerouslySetInnerHTML={{ __html: prepared.html }} />;
}
