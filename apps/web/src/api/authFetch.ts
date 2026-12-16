// SPDX-License-Identifier: GPL-2.0-or-later
import type { SiteConfig } from '../config/config';
import { sessions as defaultSessions, type SessionStore } from '../auth/sessionStore';
import { AppError } from './errors';

/**
 * A fetch for one site: adds the session's bearer token and X-Siteaccess, refreshes once after a 401 and repeats
 * the request (spec section 6 step 5). Reads only: mutations go through it too but are never repeated on other
 * errors (spec section 15).
 */
export function createAuthFetch(site: SiteConfig, store: SessionStore = defaultSessions, base: typeof fetch = (...a) => fetch(...a)) {
  return async (input: string, init: RequestInit = {}): Promise<Response> => {
    const send = async (token: string | null) => {
      const headers = new Headers(init.headers);
      if (token) headers.set('Authorization', `Bearer ${token}`);
      else headers.delete('Authorization');
      if (site.siteaccess) headers.set('X-Siteaccess', site.siteaccess);
      try {
        return await base(input, { ...init, headers });
      } catch (cause) {
        if (cause instanceof DOMException && cause.name === 'AbortError') throw cause;
        throw new AppError('network', { cause });
      }
    };
    const token = await store.accessToken(site);
    const response = await send(token);
    if (response.status === 401 && token && store.get(site.id)?.kind === 'oauth') {
      const fresh = await store.accessToken(site, true);
      return send(fresh);
    }
    return response;
  };
}
