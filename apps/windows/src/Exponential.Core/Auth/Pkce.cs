// SPDX-License-Identifier: GPL-2.0-or-later
using System.Security.Cryptography;
using System.Text;

namespace Exponential.Core.Auth;

/// <summary>
/// PKCE S256 (RFC 7636) for the public client (spec section 6, step 1): a 64 character verifier of the unreserved
/// characters, its SHA-256 challenge in base64url without padding, and a 32 byte random state.
/// </summary>
public sealed record Pkce(string Verifier)
{
    public const string Method = "S256";
    const string Unreserved = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";

    public string Challenge => ChallengeOf(Verifier);

    public static Pkce Create() => new(RandomVerifier(64));

    public static string RandomVerifier(int length)
    {
        if (length is < 43 or > 128) throw new ArgumentOutOfRangeException(nameof(length), "RFC 7636: 43 to 128 characters");
        var chars = new char[length];
        for (var i = 0; i < length; i++) chars[i] = Unreserved[RandomNumberGenerator.GetInt32(Unreserved.Length)];
        return new string(chars);
    }

    public static string ChallengeOf(string verifier) => Base64Url(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));

    public static string RandomState() => Base64Url(RandomNumberGenerator.GetBytes(32));

    public static string Base64Url(byte[] bytes) => Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
}
