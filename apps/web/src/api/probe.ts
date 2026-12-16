// SPDX-License-Identifier: GPL-2.0-or-later
// Adding a site (spec section 7): GET {url}/api/content/v1/version must answer JSON with "api"; failures say why.
import type { SiteConfig } from '../config/config';
import { apiOrigin } from './site';

export type ProbeResult =
  | { ok: true; name: string; kernel: string; siteaccess: string }
  | { ok: false; reason: 'unreachable' | 'not_exponential' | 'api_disabled' | 'too_old' };

export async function probeSite(baseUrl: string, fetchImpl: typeof fetch = fetch): Promise<ProbeResult> {
  const origin = apiOrigin({ baseUrl });
  let response: Response;
  try {
    response = await fetchImpl(`${origin}/api/content/v1/version`, { headers: { Accept: 'application/json' } });
  } catch {
    return { ok: false, reason: 'unreachable' };
  }
  let json: Record<string, unknown> | null = null;
  try {
    json = (await response.json()) as Record<string, unknown>;
  } catch {
    /* not JSON */
  }
  if (response.status === 404 && json && (json.code === 'disabled' || json.code === 'DISABLED')) return { ok: false, reason: 'api_disabled' };
  if (response.status === 404) return { ok: false, reason: json ? 'too_old' : 'not_exponential' };
  if (!response.ok || !json || typeof json.api !== 'number') return { ok: false, reason: 'not_exponential' };
  let name = new URL(baseUrl).host;
  try {
    const root = await fetchImpl(`${origin}/api/content/v1/resolve?path=%2F`, { headers: { Accept: 'application/json' } });
    if (root.ok) name = ((await root.json()) as { name?: string }).name || name;
  } catch {
    /* the host stays the name */
  }
  return { ok: true, name, kernel: String(json.kernel ?? ''), siteaccess: String(json.siteaccess ?? '') };
}

export type { SiteConfig };
