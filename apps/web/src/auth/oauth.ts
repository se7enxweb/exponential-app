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

/** The authorization server of a site, from its discovery document (RFC 8414). */
export interface AuthServer {
  authorizationEndpoint: string;
}

/** The reason `beginSignIn` gives for a site that offers no sign-in for apps (no discovery document, no PKCE). */
export const NO_APP_SIGN_IN = 'no_app_sign_in';

/** An address on the site's own host, over https (or http when the site itself is http) */
function sameSite(address: string, site: SiteConfig): boolean {
  let url: URL;
  let own: URL;
  try {
    url = new URL(address);
    own = new URL(publicOrigin(site));
  } catch {
    return false;
  }
  if (url.host !== own.host) return false;
  return url.protocol === 'https:' || (url.protocol === 'http:' && own.protocol === 'http:');
}

const DISCOVERY_PATHS =['/.well-known/oauth-authorization-server', '/api/auth/v1/oauth/metadata'];

/**
 * Reads the site's authorization server metadata: /.well-known/oauth-authorization-server, else the same document
 * below the API (a site whose web server does not pass /.well-known/ on). Returns null when the site has neither or
 * does not offer PKCE with S256: sites before Exponential 6.0.15 have no sign-in for public apps, and sending the
 * user to /oauth/authorize there only ends on a bare "400 Bad Request". Throws a network error when the site could
 * not be reached at all.
 */
export async function discoverAuthServer(site: SiteConfig, fetchImpl: typeof fetch = fetch): Promise<AuthServer | null> {
  let reached = false;
  let lastCause: unknown = null;
  for (const path of DISCOVERY_PATHS) {
    let response: Response;
    try {
      response = await fetchImpl(`${apiOrigin(site)}${path}`, { headers: { Accept: 'application/json' } });
    } catch (cause) {
      lastCause = cause;
      continue;
    }
    reached = true;
    if (!response.ok) continue;
    let json: Record<string, unknown>;
    try {
      json = (await response.json()) as Record<string, unknown>;
    } catch {
      continue;
    }
    const endpoint = json.authorization_endpoint;
    const methods = json.code_challenge_methods_supported;
    // the sign-in page must be the site's own: a wrong or tampered document cannot send the PKCE request elsewhere
    if (typeof endpoint !== 'string' || !sameSite(endpoint, site)) continue;
    if (!Array.isArray(methods) || !methods.includes('S256')) continue;
    return { authorizationEndpoint: endpoint };
  }
  if (!reached) throw new AppError('network', { cause: lastCause });
  return null;
}

/**
 * Builds the authorization address and remembers the verifier for the callback (sessionStorage, this tab only).
 * The address comes from the site's discovery document; a site without one is refused with
 * AppError('disabled', { detail: NO_APP_SIGN_IN }) before the user leaves the app.
 */
export async function beginSignIn(
  site: SiteConfig,
  options: { returnTo: string; keepSignedIn: boolean },
  storage: Storage = sessionStorage,
  fetchImpl: typeof fetch = fetch,
): Promise<string> {
  const server = await discoverAuthServer(site, fetchImpl);
  if (!server) throw new AppError('disabled', { detail: NO_APP_SIGN_IN });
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
  const url = new URL(server.authorizationEndpoint);
  url.search = new URLSearchParams({
    response_type: 'code',
    client_id: pending.clientId,
    redirect_uri: pending.redirectUri,
    state,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    // always present, empty without scopes: the kernel's consent page loops when the authorize request has no scope
    // parameter at all (the consent key of the GET and of the Authorize POST differ); keep until the kernel fix lands
    scope: '',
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
