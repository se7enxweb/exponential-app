import { SessionStore } from '../../src/auth/sessionStore';
import { AppError } from '../../src/api/errors';
import type { SiteConfig } from '../../src/config/config';

const site: SiteConfig = { id: 's', name: 'S', baseUrl: 'https://s.example.com' };

describe('session store', () => {
  it('refreshes 60 s before expiry, once for concurrent callers', async () => {
    const refresh = vi.fn(async () => ({ accessToken: 'new', refreshToken: 'rt2', expiresAt: Date.now() + 3600_000 }));
    const store = new SessionStore(null, refresh);
    store.setTokens('s', { accessToken: 'old', refreshToken: 'rt', expiresAt: Date.now() + 30_000 }, false);
    const [a, b] = await Promise.all([store.accessToken(site), store.accessToken(site)]);
    expect(a).toBe('new');
    expect(b).toBe('new');
    expect(refresh).toHaveBeenCalledTimes(1);
  });
  it('keeps a fresh token without refreshing', async () => {
    const refresh = vi.fn();
    const store = new SessionStore(null, refresh);
    store.setTokens('s', { accessToken: 'tok', refreshToken: 'rt', expiresAt: Date.now() + 3600_000 }, false);
    expect(await store.accessToken(site)).toBe('tok');
    expect(refresh).not.toHaveBeenCalled();
  });
  it('signs out when the refresh is refused', async () => {
    const store = new SessionStore(null, async () => {
      throw new AppError('unauthorized');
    });
    store.setTokens('s', { accessToken: 'tok', refreshToken: 'rt', expiresAt: Date.now() + 3600_000 }, false);
    expect(await store.accessToken(site, true)).toBeNull();
    expect(store.get('s')).toBeNull();
  });
  it('keeps the refresh token only when asked, in session storage, never the access token', () => {
    const store = new SessionStore(sessionStorage, vi.fn());
    store.setTokens('s', { accessToken: 'secret-access', refreshToken: 'rt', expiresAt: Date.now() + 3600_000 }, true);
    const raw = sessionStorage.getItem('exp.session.s')!;
    expect(raw).toContain('rt');
    expect(raw).not.toContain('secret-access');
    expect(localStorage.length).toBe(0);
    store.signOut('s');
    expect(sessionStorage.getItem('exp.session.s')).toBeNull();
  });
});
