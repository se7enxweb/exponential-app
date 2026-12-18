// SPDX-License-Identifier: GPL-2.0-or-later
// The thin GraphQL helper of spec section 5.1. Documents come from contract/graphql/*.graphql of the repository, so
// every platform sends identical operations; an operation is picked by name from its document.
import type { SiteConfig } from '../config/config';
import { createAuthFetch } from './authFetch';
import { AppError, kindFromCode, kindFromStatus } from './errors';
import { apiOrigin } from './site';
import contentDoc from '../../../../contract/graphql/content.graphql?raw';
import locationsDoc from '../../../../contract/graphql/locations.graphql?raw';
import mediaDoc from '../../../../contract/graphql/media.graphql?raw';
import sessionDoc from '../../../../contract/graphql/session.graphql?raw';

const DOCUMENTS = [contentDoc, locationsDoc, mediaDoc, sessionDoc];

/** The top-level definitions of a document (operations and fragments), each as its own text, comments dropped. */
function definitions(doc: string): string[] {
  const text = doc.replace(/#[^\n]*/g, '');
  const out: string[] = [];
  let depth = 0;
  let start = -1;
  for (let i = 0; i < text.length; i++) {
    const c = text.charAt(i);
    if (c === '"') {
      // skip a string (block strings included) so a brace inside it does not count
      const block = text.startsWith('"""', i);
      const end = block ? text.indexOf('"""', i + 3) : text.indexOf('"', i + 1);
      i = end < 0 ? text.length : end + (block ? 2 : 0);
      continue;
    }
    if (depth === 0 && start < 0 && /\S/.test(c)) start = i;
    if (c === '{') depth++;
    if (c === '}' && --depth === 0 && start >= 0) {
      out.push(text.slice(start, i + 1).trim());
      start = -1;
    }
  }
  return out;
}

/**
 * The operation to send, alone, with the fragments it uses: a site validates the whole document it receives, so
 * sending a document with every operation failed on a site whose schema lacks one of the others (updateDraft and
 * discardDraft need graphql.ini DraftEditing=enabled): "Cannot query field discardDraft", even for a query.
 */
export function documentFor(operationName: string, documents: string[] = DOCUMENTS): string {
  const pattern = new RegExp(`^(query|mutation|subscription)\\s+${operationName}\\b`);
  const all = documents.flatMap(definitions);
  const operation = all.find((d) => pattern.test(d));
  if (!operation) throw new Error(`GraphQL operation ${operationName} is not in contract/graphql`);
  const fragments = new Map(all.flatMap((d) => {
    const m = /^fragment\s+(\w+)/.exec(d);
    return m ? [[m[1]!, d] as const] : [];
  }));
  const used = new Set<string>();
  const queue = [operation];
  while (queue.length) {
    for (const m of queue.pop()!.matchAll(/\.\.\.\s*(\w+)/g)) {
      const name = m[1]!;
      const fragment = fragments.get(name);
      if (fragment && !used.has(name)) {
        used.add(name);
        queue.push(fragment);
      }
    }
  }
  return [operation, ...[...used].map((n) => fragments.get(n)!)].join('\n\n');
}

interface GraphQLError {
  message: string;
  path?: (string | number)[];
  extensions?: { code?: string; field?: string; requestId?: string; [k: string]: unknown };
}

export function errorFromGraphQL(errors: GraphQLError[], status = 200): AppError {
  const first = errors[0];
  const code = first?.extensions?.code ?? null;
  // a mutation this site's schema does not have (updateDraft, discardDraft without DraftEditing): switched off there
  const missing = code === 'VALIDATION' && /^Cannot query field ".+" on type "Mutation"/.test(first?.message ?? '');
  const kind = missing ? 'disabled' : kindFromCode(code, status >= 400 ? status : undefined);
  return new AppError(kind === 'unknown' ? 'server' : kind, {
    status,
    detail: first?.message ?? null,
    field: (first?.extensions?.field as string | undefined) ?? null,
    requestId: (first?.extensions?.requestId as string | undefined) ?? null,
  });
}

async function readAnswer<T>(response: Response): Promise<T> {
  const text = await response.text();
  let json: { data?: T; errors?: GraphQLError[] } | null = null;
  try {
    json = JSON.parse(text) as { data?: T; errors?: GraphQLError[] };
  } catch {
    /* not JSON */
  }
  if (json?.errors?.length) throw errorFromGraphQL(json.errors, response.status);
  if (!response.ok || !json || json.data === undefined) {
    throw new AppError(kindFromStatus(response.status), { status: response.status, requestId: response.headers.get('X-Request-Id') });
  }
  return json.data;
}

export async function graphql<T>(site: SiteConfig, operationName: string, variables: Record<string, unknown> = {}, signal?: AbortSignal): Promise<T> {
  const doFetch = createAuthFetch(site);
  const response = await doFetch(`${apiOrigin(site)}/api/graphql`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ query: documentFor(operationName), operationName, variables }),
    ...(signal ? { signal } : {}),
  });
  return readAnswer<T>(response);
}

/** A GraphQL multipart request (graphql-multipart-request-spec): the file goes in part "0". */
export async function graphqlUpload<T>(site: SiteConfig, operationName: string, variables: Record<string, unknown>, file: Blob, fileVariable = 'file'): Promise<T> {
  const doFetch = createAuthFetch(site);
  const form = new FormData();
  form.append('operations', JSON.stringify({ query: documentFor(operationName), operationName, variables: { ...variables, [fileVariable]: null } }));
  form.append('map', JSON.stringify({ '0': [`variables.${fileVariable}`] }));
  form.append('0', file, file instanceof File ? file.name : 'upload');
  const response = await doFetch(`${apiOrigin(site)}/api/graphql`, { method: 'POST', body: form, headers: { Accept: 'application/json' } });
  return readAnswer<T>(response);
}

/** A multipart request with several files: each entry maps a variable path (variables.fields.2.upload) to a file. */
export async function graphqlUploadMany<T>(site: SiteConfig, operationName: string, variables: Record<string, unknown>, files: Map<string, Blob>): Promise<T> {
  const doFetch = createAuthFetch(site);
  const form = new FormData();
  const map: Record<string, string[]> = {};
  [...files.keys()].forEach((path, i) => (map[String(i)] = [path]));
  form.append('operations', JSON.stringify({ query: documentFor(operationName), operationName, variables }));
  form.append('map', JSON.stringify(map));
  [...files.values()].forEach((file, i) => form.append(String(i), file, file instanceof File ? file.name : `upload-${i}`));
  const response = await doFetch(`${apiOrigin(site)}/api/graphql`, { method: 'POST', body: form, headers: { Accept: 'application/json' } });
  return readAnswer<T>(response);
}
