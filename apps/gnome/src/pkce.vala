// SPDX-License-Identifier: GPL-2.0-or-later
// PKCE (RFC 7636) and state for the OAuth authorization code flow of a public client (docs/spec.md, section 6).

namespace Exp.Pkce {

    const string UNRESERVED = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";

    /** base64url without padding (RFC 4648, section 5). */
    public string base64url (uint8[] data) {
        var s = GLib.Base64.encode (data);
        return s.replace ("+", "-").replace ("/", "_").replace ("=", "");
    }

    uint8[] random_bytes (int n) {
        var bytes = new uint8[n];
        // GLib.Random is seeded from /dev/urandom; the verifier only needs to be unguessable for one sign-in.
        var f = GLib.FileStream.open ("/dev/urandom", "rb");
        if (f != null && f.read (bytes, 1) == n) return bytes;
        for (int i = 0; i < n; i++) bytes[i] = (uint8) GLib.Random.int_range (0, 256);
        return bytes;
    }

    /** 64 characters of [A-Za-z0-9-._~]. */
    public string new_verifier () {
        // Rejection sampling: only bytes below 198 (3 x 66) are used, so every character is equally likely.
        var sb = new StringBuilder.sized (64);
        while (sb.len < 64) {
            foreach (var b in random_bytes (96)) {
                if (b < 198 && sb.len < 64) sb.append_c (UNRESERVED[b % 66]);
            }
        }
        return sb.str;
    }

    /** BASE64URL(SHA256(verifier)). */
    public string challenge (string verifier) {
        var sum = new GLib.Checksum (GLib.ChecksumType.SHA256);
        sum.update (verifier.data, verifier.length);
        var digest = new uint8[32];
        size_t len = 32;
        sum.get_digest (digest, ref len);
        return base64url (digest);
    }

    /** 32 random bytes, base64url. */
    public string new_state () {
        return base64url (random_bytes (32));
    }
}
