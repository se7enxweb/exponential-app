// SPDX-License-Identifier: GPL-2.0-or-later
// The editor's draft operations, chosen by what the site has (spec E3, gap G4). updateDraft and discardDraft exist
// only with graphql.ini DraftEditing=enabled (off by default), so they are asked for only when the site's schema has
// them. Publish and discard fall back to the editorial feature set (REST) where the site offers it, and discard
// otherwise says plainly that the draft stays on the site.
import type { SiteConfig } from '../config/config';
import { callOperation, hasOperation, type Discovery } from '../api/discovery';
import { toAppError } from '../api/errors';
import { graphqlQuery } from '../api/graphql';
import { discardDraft as gqlDiscard, publishDraft as gqlPublish, updateDraft as gqlUpdateDraft, type Payload } from './api';
import type { FieldInput } from './encode';

const MUTATION_FIELDS = 'query MutationFields { __type(name: "Mutation") { fields { name } } }';

/** The mutation names of the site's schema, read once per site and session; null when introspection is closed. */
const known = new Map<string, Promise<Set<string> | null>>();

export function mutationFields(site: SiteConfig): Promise<Set<string> | null> {
  const key = `${site.id}|${site.baseUrl}`;
  let pending = known.get(key);
  if (!pending) {
    pending = graphqlQuery<{ __type: { fields: { name: string }[] } | null }>(site, MUTATION_FIELDS)
      .then((d) => (d.__type ? new Set(d.__type.fields.map((f) => f.name)) : null))
      .catch(() => null);
    known.set(key, pending);
  }
  return pending;
}

/** Mutations a request showed missing (when introspection is closed): never asked for again this session. */
const missing = new Set<string>();

export function forgetCapabilities() {
  known.clear();
  missing.clear();
}

async function has(site: SiteConfig, field: string): Promise<boolean> {
  if (missing.has(`${site.id}|${field}`)) return false;
  const fields = await mutationFields(site);
  return fields ? fields.has(field) : true;
}

async function tryMutation<T>(site: SiteConfig, field: string, run: () => Promise<T>): Promise<{ ok: true; value: T } | { ok: false }> {
  if (!(await has(site, field))) return { ok: false };
  try {
    return { ok: true, value: await run() };
  } catch (e) {
    if (toAppError(e).kind === 'disabled') {
      missing.add(`${site.id}|${field}`);
      return { ok: false };
    }
    throw e;
  }
}

/** Writes the fields into the draft in place; false when the site has no draft editing (the caller keeps them). */
export async function writeDraftInPlace(site: SiteConfig, v: { id: number; version: number; language: string | null }, fields: FieldInput[], files: Map<string, Blob>): Promise<Payload | false> {
  const r = await tryMutation(site, 'updateDraft', () => gqlUpdateDraft(site, v, fields, files));
  return r.ok ? r.value : false;
}

/** Publishes a draft: publishDraft, else editorial.drafts.publish; null when the site has neither. */
export async function publishDraftAnyWay(site: SiteConfig, d: Discovery | undefined, v: { id: number; version: number; expectedVersion: number | null }): Promise<Payload | null> {
  const r = await tryMutation(site, 'publishDraft', () => gqlPublish(site, v));
  if (r.ok) return r.value;
  if (d && hasOperation(d, 'editorial.drafts.publish')) {
    const answer = await callOperation<{ status?: string; version?: number; nodeId?: number | null; contentId?: number }>(site, d, 'editorial.drafts.publish', { objectId: v.id, version: v.version }, v.expectedVersion ? { expectedVersion: v.expectedVersion } : {});
    const status = String(answer.status ?? 'published').toUpperCase() as Payload['status'];
    return { status, contentId: answer.contentId ?? v.id, nodeId: answer.nodeId ?? null, version: answer.version ?? v.version };
  }
  return null;
}

export type DiscardResult = 'discarded' | 'kept';

/** Removes a draft: discardDraft, else editorial.drafts.discard; 'kept' when the site can do neither. */
export async function discardDraftAnyWay(site: SiteConfig, d: Discovery | undefined, v: { id: number; version: number }): Promise<DiscardResult> {
  const r = await tryMutation(site, 'discardDraft', () => gqlDiscard(site, v));
  if (r.ok) return 'discarded';
  if (d && hasOperation(d, 'editorial.drafts.discard')) {
    await callOperation(site, d, 'editorial.drafts.discard', { objectId: v.id, version: v.version }, {});
    return 'discarded';
  }
  return 'kept';
}
