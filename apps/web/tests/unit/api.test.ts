import { ExponentialApiError } from '@exponentialcms/client-typescript';
import { availableModes, type Discovery } from '../../src/api/discovery';
import { AppError, kindFromStatus, toAppError } from '../../src/api/errors';
import { documentFor, errorFromGraphQL } from '../../src/api/graphql';
import { normalizeSiteUrl, uniqueSiteId } from '../../src/state/sites';
import { pickLocale } from '../../src/state/prefs';
import { addRecent } from '../../src/lib/bookmarks';
import { ancestorIds } from '../../src/components/Breadcrumb';

const discovery = (over: Partial<Discovery>): Discovery => ({
  version: {} as Discovery['version'],
  sets: [],
  operations: [],
  session: { currentUser: { id: 14, login: 'editor', name: 'Editor', anonymous: false }, siteaccess: null, translations: null },
  graphqlError: null,
  ...over,
});
const all = { reader: true, editor: true, admin: true };

describe('modes (spec section 2)', () => {
  it('reader only for anonymous users', () => {
    expect(availableModes(discovery({}), false, all)).toEqual({ reader: true, editor: false, admin: false });
  });
  it('editor for a signed-in user GraphQL knows', () => {
    expect(availableModes(discovery({}), true, all).editor).toBe(true);
    expect(availableModes(discovery({ session: null, graphqlError: 'disabled' }), true, all).editor).toBe(false);
  });
  it('admin when an admin feature set answers', () => {
    expect(availableModes(discovery({ sets: ['operations'] }), true, all).admin).toBe(false);
    expect(availableModes(discovery({ sets: ['operations', 'health'] }), true, all).admin).toBe(true);
  });
  it('a white-label config removes a mode completely', () => {
    expect(availableModes(discovery({ sets: ['health'] }), true, { reader: true, editor: false, admin: false })).toEqual({ reader: true, editor: false, admin: false });
  });
});

describe('error mapping (spec section 15)', () => {
  it('maps problem codes and statuses', () => {
    expect(toAppError(new ExponentialApiError(404, { type: 't', title: 'x', status: 404, code: 'not_found', requestId: 'r1' }, 'u'))).toMatchObject({ kind: 'not_found', requestId: 'r1' });
    expect(toAppError(new ExponentialApiError(404, { type: 't', title: 'x', status: 404, code: 'disabled' }, 'u')).kind).toBe('disabled');
    expect(toAppError(new TypeError('Failed to fetch')).kind).toBe('network');
    expect(kindFromStatus(429)).toBe('rate_limited');
    expect(kindFromStatus(503)).toBe('server');
  });
  it('maps GraphQL errors with the field of BAD_USER_INPUT', () => {
    const e = errorFromGraphQL([{ message: 'The field title is required.', extensions: { code: 'BAD_USER_INPUT', field: 'title' } }]);
    expect(e).toBeInstanceOf(AppError);
    expect(e).toMatchObject({ kind: 'bad_input', field: 'title' });
    expect(errorFromGraphQL([{ message: 'x', extensions: { code: 'CONFLICT' } }]).kind).toBe('conflict');
  });
  it('finds operations in the shared documents of contract/graphql', () => {
    expect(documentFor('CreateContent')).toContain('mutation CreateContent');
    expect(documentFor('Session')).toContain('currentUser');
    expect(() => documentFor('Nope')).toThrow();
  });
  it('sends the operation alone: a site without DraftEditing still answers the others', () => {
    const doc = documentFor('ContentVersion');
    expect(doc).toMatch(/^query ContentVersion/);
    expect(doc).not.toContain('discardDraft');
    expect(doc).not.toContain('updateDraft');
    expect(documentFor('DiscardDraft')).toMatch(/^mutation DiscardDraft[^]*discardDraft[^]*\}$/);
  });
  it('adds the fragments an operation uses, and only those', () => {
    const docs = ['query A { a { ...F } }\nquery B { b { ...G } }\nfragment F on T { x ...H }\nfragment G on T { y }\nfragment H on T { z }'];
    const doc = documentFor('A', docs);
    expect(doc).toContain('fragment F');
    expect(doc).toContain('fragment H');
    expect(doc).not.toContain('fragment G');
    expect(doc).not.toContain('query B');
  });
  it('a mutation missing from the site\'s schema is switched off there, not bad input', () => {
    const e = errorFromGraphQL([{ message: 'Cannot query field "discardDraft" on type "Mutation".', extensions: { code: 'VALIDATION' } }]);
    expect(e.kind).toBe('disabled');
    expect(errorFromGraphQL([{ message: 'Cannot query field "x" on type "Content".', extensions: { code: 'VALIDATION' } }]).kind).toBe('bad_input');
  });
});

describe('sites, locale, recent searches, breadcrumb', () => {
  it('normalizes site addresses (https only)', () => {
    expect(normalizeSiteUrl('demo.exponential.earth/', false)).toBe('https://demo.exponential.earth');
    expect(normalizeSiteUrl('https://www.example.com/api/content/v1', false)).toBe('https://www.example.com');
    expect(normalizeSiteUrl('http://insecure.example.com', false)).toBeNull();
    expect(normalizeSiteUrl('   ', false)).toBeNull();
    expect(uniqueSiteId('demo', ['demo', 'demo-2'])).toBe('demo-3');
  });
  it('picks the UI language', () => {
    expect(pickLocale(null, ['de-AT', 'en'], ['en', 'de'], 'en')).toBe('de');
    expect(pickLocale('en', ['de'], ['en', 'de'], 'en')).toBe('en');
    expect(pickLocale(null, ['fr'], ['en', 'de'], 'de')).toBe('de');
  });
  it('keeps 20 recent searches, newest first, without duplicates', () => {
    let list: string[] = [];
    for (let i = 0; i < 25; i++) list = addRecent(list, `q${i}`);
    list = addRecent(list, 'Q24');
    expect(list).toHaveLength(20);
    expect(list[0]).toBe('Q24');
    expect(list.filter((x) => x.toLowerCase() === 'q24')).toHaveLength(1);
    expect(addRecent(list, 'a')).toBe(list);
  });
  it('builds the breadcrumb below the site root', () => {
    expect(ancestorIds('/1/2/97/138/139/', 97)).toEqual([138]);
    expect(ancestorIds('/1/2/97/', 97)).toEqual([]);
    expect(ancestorIds('/1/2/81/90/', null)).toEqual([81]);
  });
});
