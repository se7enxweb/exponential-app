// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64

/** PKCE S256 and the state value of spec 6, steps 1 and 2. */
object Pkce {
    private const val UNRESERVED = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    private val random = SecureRandom()

    /** 64 random characters of [A-Za-z0-9-._~]. */
    fun verifier(length: Int = 64): String = buildString(length) {
        repeat(length) { append(UNRESERVED[random.nextInt(UNRESERVED.length)]) }
    }

    /** BASE64URL(SHA256(verifier)) without padding. */
    fun challenge(verifier: String): String =
        base64Url(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII)))

    /** 32 random bytes, base64url. */
    fun state(): String = ByteArray(32).also { random.nextBytes(it) }.let(::base64Url)

    fun base64Url(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    /** The authorize address of step 2. */
    fun authorizeUrl(baseUrl: String, clientId: String, redirectUri: String, state: String, challenge: String): String =
        baseUrl.trimEnd('/') + "/oauth/authorize?" + listOf(
            "response_type" to "code",
            "client_id" to clientId,
            "redirect_uri" to redirectUri,
            "state" to state,
            "code_challenge" to challenge,
            "code_challenge_method" to "S256",
        ).joinToString("&") { (k, v) -> k + "=" + URLEncoder.encode(v, "UTF-8").replace("+", "%20") }
}
