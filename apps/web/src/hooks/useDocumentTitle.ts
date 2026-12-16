// SPDX-License-Identifier: GPL-2.0-or-later
import { useEffect } from 'react';
import { useApp } from '../state/AppContext';

export function useDocumentTitle(title: string | null, description?: string | null) {
  const { config } = useApp();
  useEffect(() => {
    document.title = title ? `${title} · ${config.app.name}` : config.app.name;
    const meta = document.querySelector('meta[name="description"]');
    if (meta && description) meta.setAttribute('content', description);
  }, [title, description, config.app.name]);
}
