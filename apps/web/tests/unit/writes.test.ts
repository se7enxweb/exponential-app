import { documentFor } from '../../src/api/graphql';
import type { Discovery } from '../../src/api/discovery';
import type { SiteConfig } from '../../src/config/config';
import { discardDraftAnyWay, forgetCapabilities, publishDraftAnyWay, writeDraftInPlace } from '../../src/editor/writes';

const site: SiteConfig = { id: 's', name: 'S', baseUrl: 'https://s.example.com' };

const editorial: Discovery = {
  version: {} as Discovery['version'],
  sets: ['editorial'],
  session: null,
  graphqlError: null,
  operations: [
    { id: 'editorial.drafts.discard', set: 'editorial', kind: 'mutation', method: 'POST', path: '/editorial/objects/{objectId}/versions/{version}/discard' },
    { id: 'editorial.drafts.publish', set: 'editorial', kind: 'mutation', method: 'POST', path: '/editorial/objects/{objectId}/versions/{version}/publish' },
  ],
};
const none: Discovery = { ...editorial, sets: [], operations: [] };

/** A site whose schema has (or has not) the DraftEditing mutations; records every request. */
function fakeSite({ draftEditing, introspection = true }: { draftEditing: boolean; introspection?: boolean }) {
  const calls: { url: string; body: string }[] = [];
  const mutations = ['createContent', 'updateContent', 'publishDraft', ...(draftEditing ? ['updateDraft', 'discardDraft'] : [])];
  const json = (data: unknown, status = 200) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json' } });
  vi.stubGlobal('fetch', vi.fn(async (url: string, init: RequestInit) => {
    const body = typeof init.body === 'string' ? init.body : '';
    calls.push({ url, body });
    if (url.endsWith('/api/graphql')) {
      const q = JSON.parse(body).query as string;
      if (q.includes('__type')) return introspection ? json({ data: { __type: { fields: mutations.map((name) => ({ name })) } } }) : json({ errors: [{ message: 'introspection is disabled', extensions: { code: 'INTROSPECTION_DISABLED' } }] });
      for (const m of ['updateDraft', 'discardDraft']) {
        if (q.includes(`${m}(`) && !draftEditing) return json({ errors: [{ message: `Cannot query field "${m}" on type "Mutation".`, extensions: { code: 'GRAPHQL_VALIDATION_FAILED' } }] }, 400);
      }
      if (q.includes('discardDraft(')) return json({ data: { discardDraft: { status: 'DONE' } } });
      if (q.includes('updateDraft(')) return json({ data: { updateDraft: { status: 'DRAFT', contentId: 1, nodeId: 2, version: 3 } } });
      if (q.includes('publishDraft(')) return json({ data: { publishDraft: { status: 'PUBLISHED', contentId: 1, nodeId: 2, version: 3 } } });
    }
    if (url.includes('/editorial/')) return json({ status: url.endsWith('/publish') ? 'published' : 'discarded', version: 3 });
    return json({}, 404);
  }));
  return calls;
}

beforeEach(() => forgetCapabilities());
afterEach(() => vi.unstubAllGlobals());

describe('GraphQL documents', () => {
  it('sends only the operation asked for, never the mutations a site may not have', () => {
    const doc = documentFor('ContentVersion');
    expect(doc).toContain('query ContentVersion');
    expect(doc).not.toContain('updateDraft');
    expect(doc).not.toContain('discardDraft');
    expect(documentFor('PublishDraft')).not.toContain('updateDraft');
  });
});

describe('draft writes by capability', () => {
  it('DraftEditing on: updates and discards the draft in place', async () => {
    const calls = fakeSite({ draftEditing: true });
    expect(await writeDraftInPlace(site, { id: 1, version: 3, language: null }, [], new Map())).toMatchObject({ version: 3 });
    expect(await discardDraftAnyWay(site, none, { id: 1, version: 3 })).toBe('discarded');
    expect(calls.some((c) => c.body.includes('discardDraft('))).toBe(true);
  });

  it('DraftEditing off: never asks for updateDraft or discardDraft', async () => {
    const calls = fakeSite({ draftEditing: false });
    expect(await writeDraftInPlace(site, { id: 1, version: 3, language: null }, [], new Map())).toBe(false);
    expect(await discardDraftAnyWay(site, none, { id: 1, version: 3 })).toBe('kept');
    expect(calls.filter((c) => /updateDraft\(|discardDraft\(/.test(c.body))).toEqual([]);
  });

  it('DraftEditing off, editorial on: discards through the editorial set', async () => {
    const calls = fakeSite({ draftEditing: false });
    expect(await discardDraftAnyWay(site, editorial, { id: 1, version: 3 })).toBe('discarded');
    expect(calls.some((c) => c.url.endsWith('/api/content/v1/editorial/objects/1/versions/3/discard'))).toBe(true);
  });

  it('introspection closed: tries once, then remembers the missing mutation', async () => {
    const calls = fakeSite({ draftEditing: false, introspection: false });
    expect(await discardDraftAnyWay(site, editorial, { id: 1, version: 3 })).toBe('discarded');
    expect(await discardDraftAnyWay(site, editorial, { id: 1, version: 4 })).toBe('discarded');
    expect(calls.filter((c) => c.body.includes('discardDraft(')).length).toBe(1);
  });

  it('publishes with publishDraft, else through the editorial set', async () => {
    fakeSite({ draftEditing: false });
    expect(await publishDraftAnyWay(site, none, { id: 1, version: 3, expectedVersion: 2 })).toMatchObject({ status: 'PUBLISHED' });
  });
});
