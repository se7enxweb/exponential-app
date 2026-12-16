// SPDX-License-Identifier: GPL-2.0-or-later
// Capability discovery (spec section 15): the contract version, the feature-set operations this request may call
// and the GraphQL session. The answer decides which modes and screens exist; nothing is assumed.
import type { Version } from '@exponentialcms/client-typescript';
import type { SiteConfig } from '../config/config';
import { contentApi } from './content';
import { createAuthFetch } from './authFetch';
import { AppError, kindFromStatus, toAppError } from './errors';
import { graphql } from './graphql';
import { apiOrigin } from './site';

export interface FeatureOperation {
  id: string;
  set: string;
  kind: 'query' | 'mutation';
  method: string;
  path: string;
  graphqlField?: string | null;
  summary?: string | null;
}

export interface SessionInfo {
  currentUser: { id: number; login: string | null; name: string; anonymous: boolean; signedInBy?: string | null } | null;
  siteaccess: { name: string; languages: string[]; rootNodeId: number; schemaHash?: string | null } | null;
  translations: { code: string; name: string }[] | null;
}

export interface Discovery {
  version: Version;
  /** feature sets this request may call; empty when none is on (404) */
  sets: string[];
  operations: FeatureOperation[];
  /** null when GraphQL is off or not reachable: Editor needs it */
  session: SessionInfo | null;
  graphqlError: string | null;
}

export const ADMIN_SETS = ['editorial', 'notifications', 'users', 'cache', 'health', 'analytics'] as const;

export async function discover(site: SiteConfig, signal?: AbortSignal): Promise<Discovery> {
  const api = contentApi(site);
  const version = await api.getVersion(undefined, signal ? { signal } : undefined).catch((e: unknown) => {
    throw toAppError(e);
  });
  let sets: string[] = [];
  let operations: FeatureOperation[] = [];
  try {
    const response = await createAuthFetch(site)(`${apiOrigin(site)}/api/content/v1/operations`, { headers: { Accept: 'application/json' }, ...(signal ? { signal } : {}) });
    if (response.ok) {
      const json = (await response.json()) as { sets?: { set: string }[]; operations?: FeatureOperation[] };
      sets = (json.sets ?? []).map((s) => s.set);
      operations = json.operations ?? [];
    }
  } catch {
    /* no sets */
  }
  let session: SessionInfo | null = null;
  let graphqlError: string | null = null;
  if (version.graphql.enabled) {
    try {
      session = await graphql<SessionInfo>(site, 'Session', {}, signal);
    } catch (e) {
      graphqlError = toAppError(e).kind;
    }
  } else {
    graphqlError = 'disabled';
  }
  return { version, sets, operations, session, graphqlError };
}

export interface ModeAvailability {
  reader: boolean;
  editor: boolean;
  admin: boolean;
}

/** Spec section 2: which modes the signed-in user can use. */
export function availableModes(d: Discovery | undefined, signedIn: boolean, configModes: ModeAvailability): ModeAvailability {
  const editor = !!d && signedIn && d.session?.currentUser?.anonymous === false;
  const admin = !!d && signedIn && d.sets.some((s) => (ADMIN_SETS as readonly string[]).includes(s));
  return { reader: configModes.reader, editor: configModes.editor && editor, admin: configModes.admin && admin };
}

export function hasOperation(d: Discovery | undefined, id: string): boolean {
  return !!d?.operations.some((o) => o.id === id);
}

/** Calls a feature-set operation by its id, with the path and method the site itself announced. */
export async function callOperation<T>(site: SiteConfig, d: Discovery, id: string, params: Record<string, string | number | boolean | null | undefined> = {}, body?: unknown): Promise<T> {
  const op = d.operations.find((o) => o.id === id);
  if (!op) throw new AppError('disabled', { detail: id });
  const rest = { ...params };
  const path = op.path.replace(/\{(\w+)\}/g, (_m, name: string) => {
    const v = rest[name];
    delete rest[name];
    return encodeURIComponent(String(v ?? ''));
  });
  const query = new URLSearchParams();
  for (const [k, v] of Object.entries(rest)) if (v !== undefined && v !== null && v !== '') query.set(k, String(v));
  const qs = op.method === 'GET' && query.toString() ? `?${query}` : '';
  const response = await createAuthFetch(site)(`${apiOrigin(site)}/api/content/v1${path}${qs}`, {
    method: op.method,
    headers: { Accept: 'application/json', ...(op.method !== 'GET' ? { 'Content-Type': 'application/json' } : {}) },
    ...(op.method !== 'GET' ? { body: JSON.stringify(body ?? Object.fromEntries(query)) } : {}),
  });
  const text = await response.text();
  let json: unknown = null;
  try {
    json = JSON.parse(text);
  } catch {
    /* not JSON */
  }
  if (!response.ok) {
    const problem = json as { code?: string; detail?: string; requestId?: string } | null;
    throw new AppError(problem?.code === 'disabled' ? 'disabled' : kindFromStatus(response.status), {
      status: response.status,
      detail: problem?.detail ?? null,
      requestId: problem?.requestId ?? response.headers.get('X-Request-Id'),
    });
  }
  return json as T;
}
