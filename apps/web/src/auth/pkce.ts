// SPDX-License-Identifier: GPL-2.0-or-later
// PKCE (RFC 7636) with S256, as spec section 6 step 1 describes.

const UNRESERVED = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

export function base64UrlEncode(bytes: Uint8Array): string {
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/** A code verifier: `length` (43–128) random characters of the unreserved set, without modulo bias. */
export function createVerifier(length = 64, random: (n: number) => Uint8Array = (n) => crypto.getRandomValues(new Uint8Array(n))): string {
  if (length < 43 || length > 128) throw new RangeError('a code verifier has 43 to 128 characters');
  let out = '';
  while (out.length < length) {
    for (const b of random(length)) {
      // 66 characters: take bytes below 198 (3 * 66) so every character is equally likely
      if (b < 198 && out.length < length) out += UNRESERVED[b % 66];
    }
  }
  return out;
}

export async function challengeS256(verifier: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
  return base64UrlEncode(new Uint8Array(digest));
}

/** 32 random bytes, base64url: the `state` of an authorization request. */
export function createState(random: (n: number) => Uint8Array = (n) => crypto.getRandomValues(new Uint8Array(n))): string {
  return base64UrlEncode(random(32));
}
