import { base64UrlEncode, challengeS256, createState, createVerifier } from '../../src/auth/pkce';

describe('PKCE (RFC 7636)', () => {
  it('matches the test vector of RFC 7636 appendix B', async () => {
    expect(await challengeS256('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk')).toBe('E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
  });
  it('makes verifiers of the unreserved set and the asked length', () => {
    for (const n of [43, 64, 128]) {
      const v = createVerifier(n);
      expect(v).toHaveLength(n);
      expect(v).toMatch(/^[A-Za-z0-9\-._~]+$/);
    }
    expect(() => createVerifier(42)).toThrow(RangeError);
    expect(() => createVerifier(129)).toThrow(RangeError);
  });
  it('drops biased bytes (198 and above)', () => {
    let call = 0;
    const random = (n: number) => new Uint8Array(n).fill(call++ === 0 ? 250 : 0);
    expect(createVerifier(43, random)).toBe('A'.repeat(43));
  });
  it('encodes base64url without padding', () => {
    expect(base64UrlEncode(new Uint8Array([0xfb, 0xff]))).toBe('-_8');
    expect(createState()).toMatch(/^[A-Za-z0-9_-]{43}$/);
  });
});
