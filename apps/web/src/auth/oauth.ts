// SPDX-License-Identifier: GPL-2.0-or-later
// OAuth 2 authorization code flow with PKCE for a public client (spec section 6).
import type { SiteConfig } from '../config/config';
import { AppError } from '../api/errors';
import { apiOrigin, publicOrigin } from '../api/site';
import { challengeS256, createState, createVerifier } from './pkce';

export const DEFAULT_CLIENT_ID = 'exponential-app';
const PENDING_KEY = 'exp.oauth.pending';

export interface TokenSet {
  accessToken: string;
  refreshToken: string | null;
  /** epoch milliseconds */
  expiresAt: number;
}

interface PendingAuthorization {
  siteId: string;
  state: string;
  verifier: string;
  redirectUri: string;
  clientId: string;
  returnTo: string;
  keepSignedIn: boolean;
  createdAt: number;
}

export function redirectUri(): string {
  return new URL(`${import.meta.env.BASE_URL}oauth/callback`, window.location.origin).toString();
}

export function clientIdOf(site: SiteConfig): string {
  return site.oauth?.clientId || DEFAULT_CLIENT_ID;
}

/** Builds the authorization address and remembers the verifier for the callback (sessionStorage, this tab only). */
export async function beginSignIn(site: SiteConfig, options: { returnTo: string; keepSignedIn: boolean }, storage: Storage = sessionStorage): Promise<string> {
  const verifier = createVerifier(64);
  const state = createState();
  const challenge = await challengeS256(verifier);
  const pending: PendingAuthorization = {
    siteId: site.id,
    state,
    verifier,
    redirectUri: redirectUri(),
    clientId: clientIdOf(site),
    returnTo: options.returnTo,
    keepSignedIn: options.keepSignedIn,
    createdAt: Date.now(),
  };
  storage.setItem(PENDING_KEY, JSON.stringify(pending));
  const url = new URL(`${publicOrigin(site)}/oauth/authorize`);
  url.search = new URLSearchParams({
    response_type: 'code',
    client_id: pending.clientId,
    redirect_uri: pending.redirectUri,
    state,
    code_challenge: challenge,
    code_challenge_method: 'S256',
  }).toString();
  return url.toString();
}

export interface CallbackResult {
  siteId: string;
  tokens: TokenSet;
  returnTo: string;
  keepSignedIn: boolean;
}

function parseTokenAnswer(json: Record<string, unknown>, now: number): TokenSet {
  const accessToken = json.access_token;
  if (typeof accessToken !== 'string' || !accessToken) throw new AppError('server', { detail: 'token answer without access_token' });
  const expiresIn = Number(json.expires_in ?? 3600);
  return {
    accessToken,
    refreshToken: typeof json.refresh_token === 'string' ? json.refresh_token : null,
    expiresAt: now + (Number.isFinite(expiresIn) ? expiresIn : 3600) * 1000,
  };
}

async function postToken(site: SiteConfig, body: Record<string, string>, fetchImpl: typeof fetch): Promise<TokenSet> {
  let response: Response;
  try {
    response = await fetchImpl(`${apiOrigin(site)}/api/auth/v1/oauth/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
      body: new URLSearchParams(body).toString(),
    });
  } catch (cause) {
    throw new AppError('network', { cause });
  }
  const text = await response.text();
  let json: Record<string, unknown> = {};
  try {
    json = JSON.parse(text) as Record<string, unknown>;
  } catch {
    /* not JSON */
  }
  if (!response.ok) {
    const code = typeof json.error === 'string' ? json.error : null;
    const kind = code === 'invalid_grant' || response.status === 401 ? 'unauthorized' : response.status >= 500 ? 'server' : 'bad_input';
    throw new AppError(kind, { status: response.status, detail: (json.error_description as string | undefined) ?? code ?? null });
  }
  return parseTokenAnswer(json, Date.now());
}

/** Handles /oauth/callback: checks state, then redeems the code with the verifier. */
export async function completeSignIn(search: string, sites: SiteConfig[], fetchImpl: typeof fetch = fetch, storage: Storage = sessionStorage): Promise<CallbackResult> {
  const params = new URLSearchParams(search);
  const raw = storage.getItem(PENDING_KEY);
  storage.removeItem(PENDING_KEY);
  if (!raw) throw new AppError('bad_input', { detail: 'no sign-in in progress in this tab' });
  const pending = JSON.parse(raw) as PendingAuthorization;
  if (!params.get('state') || params.get('state') !== pending.state) throw new AppError('bad_input', { detail: 'state mismatch' });
  if (Date.now() - pending.createdAt > 15 * 60 * 1000) throw new AppError('bad_input', { detail: 'sign-in took too long' });
  const error = params.get('error');
  if (error) throw new AppError(error === 'access_denied' ? 'forbidden' : 'bad_input', { detail: params.get('error_description') ?? error });
  const code = params.get('code');
  if (!code) throw new AppError('bad_input', { detail: 'no code' });
  const site = sites.find((s) => s.id === pending.siteId);
  if (!site) throw new AppError('not_found', { detail: 'site removed during sign-in' });
  const tokens = await postToken(
    site,
    { grant_type: 'authorization_code', client_id: pending.clientId, code, redirect_uri: pending.redirectUri, code_verifier: pending.verifier },
    fetchImpl,
  );
  return { siteId: site.id, tokens, returnTo: pending.returnTo, keepSignedIn: pending.keepSignedIn };
}

export function refreshTokens(site: SiteConfig, refreshToken: string, fetchImpl: typeof fetch = fetch): Promise<TokenSet> {
  return postToken(site, { grant_type: 'refresh_token', refresh_token: refreshToken, client_id: clientIdOf(site) }, fetchImpl);
}
