// SPDX-License-Identifier: GPL-2.0-or-later
// The editor's writes (spec section 5.2 E3): the shared GraphQL documents of contract/graphql.
import type { SiteConfig } from '../config/config';
import { graphql, graphqlUploadMany } from '../api/graphql';
import type { FieldInput } from './encode';

export interface ContentVersionData {
  content: {
    id: number;
    remoteId: string;
    name: string;
    classIdentifier: string;
    currentVersion: number;
    language: string;
    languages: string[];
    mainLanguage: string;
    url: string | null;
    urlAlias: string | null;
    mainLocation: { id: number; parentId: number | null; pathString: string; hidden: boolean; invisible: boolean } | null;
    formFields: { identifier: string; name: string; datatype: string; required: boolean; value: string | null; checked: boolean | null }[];
  } | null;
}

export interface Payload {
  status: 'PUBLISHED' | 'DRAFT' | 'PENDING' | 'CANCELLED' | 'DONE' | 'TRASHED' | 'DELETED';
  contentId: number | null;
  nodeId: number | null;
  version: number | null;
}

export function loadVersion(site: SiteConfig, id: number, version: number | null, language: string | null) {
  return graphql<ContentVersionData>(site, 'ContentVersion', { id, version, language });
}

/** Sends the fields; with files, as one multipart request (each file in its own part). */
async function send<K extends string>(site: SiteConfig, op: string, key: K, variables: Record<string, unknown>, fields: FieldInput[], files: Map<string, Blob>): Promise<Payload> {
  if (!files.size) return (await graphql<Record<K, Payload>>(site, op, { ...variables, fields }))[key];
  const paths = new Map<string, Blob>();
  fields.forEach((f, i) => {
    const file = files.get(f.identifier);
    if (file) paths.set(`variables.fields.${i}.upload`, file);
  });
  return (await graphqlUploadMany<Record<K, Payload>>(site, op, { ...variables, fields }, paths))[key];
}

export const createContent = (site: SiteConfig, v: { parentId: number; classIdentifier: string; language: string | null; remoteId: string; publish: boolean }, fields: FieldInput[], files: Map<string, Blob>) =>
  send(site, 'CreateContent', 'createContent', v, fields, files);
export const updateContent = (site: SiteConfig, v: { id: number; language: string | null; publish: boolean }, fields: FieldInput[], files: Map<string, Blob>) =>
  send(site, 'UpdateContent', 'updateContent', v, fields, files);
export const updateDraft = (site: SiteConfig, v: { id: number; version: number; language: string | null }, fields: FieldInput[], files: Map<string, Blob>) =>
  send(site, 'UpdateDraft', 'updateDraft', v, fields, files);
export const publishDraft = async (site: SiteConfig, v: { id: number; version: number; expectedVersion: number | null }) =>
  (await graphql<{ publishDraft: Payload }>(site, 'PublishDraft', v)).publishDraft;
export const discardDraft = async (site: SiteConfig, v: { id: number; version: number }) =>
  (await graphql<{ discardDraft: { status: string } }>(site, 'DiscardDraft', v)).discardDraft;
export const createPreviewToken = async (site: SiteConfig, v: { id: number; version: number; language: string | null; ttl?: number }) =>
  (await graphql<{ createPreviewToken: { token: string; expires: string } }>(site, 'CreatePreviewToken', v)).createPreviewToken;
