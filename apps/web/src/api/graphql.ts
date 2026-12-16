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

/** The document that defines an operation, or an error naming the missing operation. */
export function documentFor(operationName: string, documents: string[] = DOCUMENTS): string {
  const pattern = new RegExp(`\\b(query|mutation|subscription)\\s+${operationName}\\b`);
  const doc = documents.find((d) => pattern.test(d));
  if (!doc) throw new Error(`GraphQL operation ${operationName} is not in contract/graphql`);
  return doc;
}

interface GraphQLError {
  message: string;
  path?: (string | number)[];
  extensions?: { code?: string; field?: string; requestId?: string; [k: string]: unknown };
}

export function errorFromGraphQL(errors: GraphQLError[], status = 200): AppError {
  const first = errors[0];
  const code = first?.extensions?.code ?? null;
  const kind = kindFromCode(code, status >= 400 ? status : undefined);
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
