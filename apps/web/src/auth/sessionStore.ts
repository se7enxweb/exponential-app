// SPDX-License-Identifier: GPL-2.0-or-later
// Sessions per site (spec sections 5.3 and 6). Access tokens live in memory only. The refresh token (or a personal
// API key) is kept in sessionStorage only when the user chose "keep me signed in"; never in localStorage, never logged.
import type { SiteConfig } from '../config/config';
import { AppError } from '../api/errors';
import { refreshTokens, type TokenSet } from './oauth';

export interface SessionUser {
  id: number;
  login: string | null;
  name: string;
  anonymous: boolean;
}

export interface Session {
  siteId: string;
  kind: 'oauth' | 'apikey';
  accessToken: string;
  refreshToken: string | null;
  expiresAt: number | null;
  keepSignedIn: boolean;
  user: SessionUser | null;
}

const KEEP_PREFIX = 'exp.session.';
const REFRESH_MARGIN_MS = 60_000;

type Listener = () => void;

export class SessionStore {
  private sessions = new Map<string, Session>();
  private listeners = new Set<Listener>();
  private refreshing = new Map<string, Promise<Session | null>>();
  private version = 0;

  constructor(
    private readonly storage: Storage | null = typeof sessionStorage === 'undefined' ? null : sessionStorage,
    private readonly refresh: (site: SiteConfig, token: string) => Promise<TokenSet> = (site, token) => refreshTokens(site, token),
  ) {}

  subscribe = (listener: Listener): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  /** Changes whenever any session changes (for useSyncExternalStore). */
  getVersion = (): number => this.version;

  private emit() {
    this.version++;
    for (const l of this.listeners) l();
  }

  get(siteId: string): Session | null {
    return this.sessions.get(siteId) ?? null;
  }

  private persist(session: Session) {
    if (!this.storage) return;
    const key = KEEP_PREFIX + session.siteId;
    if (!session.keepSignedIn) {
      this.storage.removeItem(key);
      return;
    }
    const kept = session.kind === 'apikey' ? { kind: 'apikey', secret: session.accessToken } : { kind: 'oauth', secret: session.refreshToken };
    if (kept.secret) this.storage.setItem(key, JSON.stringify(kept));
  }

  setTokens(siteId: string, tokens: TokenSet, keepSignedIn: boolean) {
    const session: Session = {
      siteId,
      kind: 'oauth',
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken,
      expiresAt: tokens.expiresAt,
      keepSignedIn,
      user: this.sessions.get(siteId)?.user ?? null,
    };
    this.sessions.set(siteId, session);
    this.persist(session);
    this.emit();
  }

  setApiKey(siteId: string, key: string, keepSignedIn: boolean) {
    const session: Session = { siteId, kind: 'apikey', accessToken: key, refreshToken: null, expiresAt: null, keepSignedIn, user: null };
    this.sessions.set(siteId, session);
    this.persist(session);
    this.emit();
  }

  setUser(siteId: string, user: SessionUser) {
    const session = this.sessions.get(siteId);
    if (!session) return;
    this.sessions.set(siteId, { ...session, user });
    this.emit();
  }

  signOut(siteId: string) {
    this.sessions.delete(siteId);
    this.storage?.removeItem(KEEP_PREFIX + siteId);
    this.emit();
  }

  /** Restores a kept session of this tab: a refresh token is redeemed, an API key used as it is. */
  async restore(site: SiteConfig): Promise<Session | null> {
    if (this.sessions.has(site.id) || !this.storage) return this.get(site.id);
    const raw = this.storage.getItem(KEEP_PREFIX + site.id);
    if (!raw) return null;
    try {
      const kept = JSON.parse(raw) as { kind: 'oauth' | 'apikey'; secret: string };
      if (kept.kind === 'apikey') {
        this.setApiKey(site.id, kept.secret, true);
        return this.get(site.id);
      }
      const tokens = await this.refresh(site, kept.secret);
      this.setTokens(site.id, tokens, true);
      return this.get(site.id);
    } catch {
      this.storage.removeItem(KEEP_PREFIX + site.id);
      return null;
    }
  }

  /**
   * A valid access token for the site, refreshed 60 s before it expires (or when `force`, after a 401). A failed
   * refresh signs the site out: the reader keeps working anonymously.
   */
  async accessToken(site: SiteConfig, force = false, now = Date.now()): Promise<string | null> {
    const session = this.sessions.get(site.id);
    if (!session) return null;
    if (session.kind === 'apikey') return session.accessToken;
    const due = session.expiresAt !== null && session.expiresAt - REFRESH_MARGIN_MS <= now;
    if (!force && !due) return session.accessToken;
    if (!session.refreshToken) {
      if (force || (session.expiresAt !== null && session.expiresAt <= now)) {
        this.signOut(site.id);
        return null;
      }
      return session.accessToken;
    }
    let pending = this.refreshing.get(site.id);
    if (!pending) {
      const refreshToken = session.refreshToken;
      pending = this.refresh(site, refreshToken)
        .then((tokens) => {
          this.setTokens(site.id, { ...tokens, refreshToken: tokens.refreshToken ?? refreshToken }, session.keepSignedIn);
          return this.get(site.id);
        })
        .catch((error: unknown) => {
          if (error instanceof AppError && error.kind === 'network') throw error;
          this.signOut(site.id);
          return null;
        })
        .finally(() => this.refreshing.delete(site.id));
      this.refreshing.set(site.id, pending);
    }
    const next = await pending;
    return next?.accessToken ?? null;
  }
}

export const sessions = new SessionStore();
