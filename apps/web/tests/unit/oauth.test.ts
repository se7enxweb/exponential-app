import { beginSignIn, completeSignIn, discoverAuthServer, NO_APP_SIGN_IN } from '../../src/auth/oauth';
import type { SiteConfig } from '../../src/config/config';

const site: SiteConfig = { id: 'demo', name: 'Demo', baseUrl: 'https://demo.example.com', oauth: { clientId: 'exponential-app' } };

class MemoryStorage implements Storage {
  private m = new Map<string, string>();
  get length() { return this.m.size; }
  clear() { this.m.clear(); }
  getItem(k: string) { return this.m.get(k) ?? null; }
  key(i: number) { return [...this.m.keys()][i] ?? null; }
  removeItem(k: string) { this.m.delete(k); }
  setItem(k: string, v: string) { this.m.set(k, v); }
}

/** A site of 6.0.15 or later: its discovery document (RFC 8414) */
function metadata(document: Record<string, unknown> = { authorization_endpoint: 'https://demo.example.com/oauth/authorize', code_challenge_methods_supported: ['S256'] }) {
  return vi.fn(async () => new Response(JSON.stringify(document), { status: 200 })) as unknown as typeof fetch;
}

describe('OAuth discovery', () => {
  it('reads the authorization address from /.well-known first', async () => {
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, _init?: RequestInit) => new Response(JSON.stringify({ authorization_endpoint: 'https://demo.example.com/custom/authorize', code_challenge_methods_supported: ['S256'] }), { status: 200 }));
    const url = new URL(await beginSignIn(site, { returnTo: '/', keepSignedIn: false }, new MemoryStorage(), fetchMock as unknown as typeof fetch));
    expect(fetchMock.mock.calls[0]![0]).toBe('https://demo.example.com/.well-known/oauth-authorization-server');
    expect(url.origin + url.pathname).toBe('https://demo.example.com/custom/authorize');
  });

  it('falls back to the document below the API when /.well-known is not passed on', async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      String(input).includes('/.well-known/')
        ? new Response('<html>not found</html>', { status: 404 })
        : new Response(JSON.stringify({ authorization_endpoint: 'https://demo.example.com/oauth/authorize', code_challenge_methods_supported: ['S256'] }), { status: 200 }));
    await expect(discoverAuthServer(site, fetchMock as unknown as typeof fetch)).resolves.toEqual({ authorizationEndpoint: 'https://demo.example.com/oauth/authorize' });
    expect(fetchMock.mock.calls[1]![0]).toBe('https://demo.example.com/api/auth/v1/oauth/metadata');
  });

  it('refuses a site without sign-in for apps before the user leaves the app', async () => {
    const storage = new MemoryStorage();
    const notFound = vi.fn(async () => new Response('not found', { status: 404 })) as unknown as typeof fetch;
    await expect(beginSignIn(site, { returnTo: '/', keepSignedIn: false }, storage, notFound)).rejects.toMatchObject({ kind: 'disabled', detail: NO_APP_SIGN_IN });
    expect(storage.length).toBe(0);
  });

  it('refuses a sign-in address on another host', async () => {
    await expect(discoverAuthServer(site, metadata({ authorization_endpoint: 'https://elsewhere.example.net/oauth/authorize', code_challenge_methods_supported: ['S256'] }))).resolves.toBeNull();
  });

  it('refuses a site that does not offer PKCE with S256', async () => {
    await expect(discoverAuthServer(site, metadata({ authorization_endpoint: 'https://demo.example.com/oauth/authorize', code_challenge_methods_supported: ['plain'] }))).resolves.toBeNull();
  });

  it('reports an unreachable site as a network error', async () => {
    const offline = vi.fn(async () => { throw new TypeError('Failed to fetch'); }) as unknown as typeof fetch;
    await expect(discoverAuthServer(site, offline)).rejects.toMatchObject({ kind: 'network' });
  });
});

describe('OAuth with PKCE', () => {
  it('builds the authorization request of spec section 6', async () => {
    const storage = new MemoryStorage();
    const url = new URL(await beginSignIn(site, { returnTo: '/saved', keepSignedIn: false }, storage, metadata()));
    expect(url.origin + url.pathname).toBe('https://demo.example.com/oauth/authorize');
    expect(url.searchParams.get('response_type')).toBe('code');
    expect(url.searchParams.get('client_id')).toBe('exponential-app');
    expect(url.searchParams.get('code_challenge_method')).toBe('S256');
    expect(url.searchParams.get('code_challenge')).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(url.searchParams.get('redirect_uri')).toBe(`${window.location.origin}/oauth/callback`);
    expect(url.searchParams.get('state')).toBeTruthy();
    // the scope parameter is always sent (empty): without it the kernel's consent page loops
    expect(url.searchParams.has('scope')).toBe(true);
    expect(url.searchParams.get('scope')).toBe('');
    expect(url.search).toContain('scope=');
  });

  it('refuses a callback whose state does not match', async () => {
    const storage = new MemoryStorage();
    await beginSignIn(site, { returnTo: '/', keepSignedIn: false }, storage, metadata());
    await expect(completeSignIn('?code=abc&state=forged', [site], vi.fn(), storage)).rejects.toMatchObject({ kind: 'bad_input' });
  });

  it('redeems the code with the verifier', async () => {
    const storage = new MemoryStorage();
    const url = new URL(await beginSignIn(site, { returnTo: '/x', keepSignedIn: true }, storage, metadata()));
    const state = url.searchParams.get('state')!;
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      const body = new URLSearchParams(String(init?.body));
      expect(body.get('grant_type')).toBe('authorization_code');
      expect(body.get('code')).toBe('the-code');
      expect(body.get('code_verifier')).toHaveLength(64);
      expect(body.get('client_secret')).toBeNull();
      return new Response(JSON.stringify({ access_token: 'at', refresh_token: 'rt', expires_in: 3600 }), { status: 200 });
    });
    const result = await completeSignIn(`?code=the-code&state=${state}`, [site], fetchMock as unknown as typeof fetch, storage);
    expect(fetchMock).toHaveBeenCalledWith('https://demo.example.com/api/auth/v1/oauth/token', expect.anything());
    expect(result).toMatchObject({ siteId: 'demo', returnTo: '/x', keepSignedIn: true, tokens: { accessToken: 'at', refreshToken: 'rt' } });
  });

  it('maps an OAuth error of the redirect', async () => {
    const storage = new MemoryStorage();
    const url = new URL(await beginSignIn(site, { returnTo: '/', keepSignedIn: false }, storage, metadata()));
    await expect(completeSignIn(`?error=access_denied&state=${url.searchParams.get('state')}`, [site], vi.fn(), storage)).rejects.toMatchObject({ kind: 'forbidden' });
  });
});
