// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.AppError
import earth.exponential.android.core.AppJson
import earth.exponential.android.core.Pkce
import earth.exponential.android.core.get
import earth.exponential.android.core.long
import earth.exponential.android.core.str
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import okhttp3.FormBody
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

/** A sign-in that waits for its redirect (spec 6 step 2): kept in memory only. */
data class PendingAuth(val siteId: String, val state: String, val verifier: String, val redirectUri: String)

/**
 * OAuth 2 with PKCE for a public client (spec 6): builds the authorize address, exchanges the code, refreshes
 * 60 s before expiry or once after a 401, and keeps tokens in the [SecretStore] only.
 */
class SessionManager(
    private val secrets: SessionStore,
    private val http: OkHttpClient,
    val redirectUri: String,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    private val changes = MutableStateFlow(0)
    /** Bumps on every sign-in, refresh failure and sign-out, so screens re-discover capabilities. */
    val revision: StateFlow<Int> = changes.asStateFlow()
    private var pending: PendingAuth? = null
    private val lock = Any()

    fun session(siteId: String): Session? = secrets.session(siteId)

    fun isSignedIn(siteId: String) = secrets.session(siteId) != null

    /** The cache key part of the user (spec 8). */
    fun userKey(siteId: String): String = secrets.session(siteId)?.let { "user:" + (it.userId ?: HttpCache.sha1(it.accessToken).take(12)) } ?: "anonymous"

    fun begin(site: Site): String {
        val verifier = Pkce.verifier()
        val state = Pkce.state()
        pending = PendingAuth(site.id, state, verifier, redirectUri)
        return Pkce.authorizeUrl(site.baseUrl, site.clientId, redirectUri, state, Pkce.challenge(verifier))
    }

    /** Step 2 end and step 3. A state that does not match aborts (spec 6). */
    suspend fun complete(site: Site, code: String?, state: String?, error: String?): Session {
        val p = pending ?: throw AppError.Unknown("no sign-in in progress")
        pending = null
        if (error != null) throw AppError.Unknown(error)
        if (state == null || state != p.state || p.siteId != site.id) throw AppError.Unknown("state mismatch")
        if (code.isNullOrEmpty()) throw AppError.Unknown("no code")
        val form = FormBody.Builder()
            .add("grant_type", "authorization_code")
            .add("client_id", site.clientId)
            .add("code", code)
            .add("redirect_uri", p.redirectUri)
            .add("code_verifier", p.verifier)
            .build()
        val session = token(site, form, null)
        secrets.save(session)
        changes.value++
        return session
    }

    /** A personal API key (`expk_...`) for servers without OAuth (spec 6), stored like a token. */
    fun useApiKey(site: Site, key: String) {
        secrets.save(Session(site.id, key.trim(), null, Long.MAX_VALUE, apiKey = true))
        changes.value++
    }

    fun rememberUser(siteId: String, userId: Int?, name: String?) {
        val s = secrets.session(siteId) ?: return
        if (s.userId != userId || s.userName != name) secrets.save(s.copy(userId = userId, userName = name))
    }

    fun signOut(siteId: String) {
        secrets.remove(siteId)
        changes.value++
    }

    /** The bearer for a request, refreshed when it expires within 60 s. Blocking: runs on the HTTP thread. */
    fun bearer(site: Site, forceRefresh: Boolean = false): String? {
        val s = secrets.session(site.id) ?: return null
        if (s.apiKey) return s.accessToken
        if (!forceRefresh && s.expiresAt - clock() > 60_000) return s.accessToken
        synchronized(lock) {
            val again = secrets.session(site.id) ?: return null
            if (!forceRefresh && again.expiresAt - clock() > 60_000) return again.accessToken
            val refresh = again.refreshToken ?: return signedOut(site.id)
            val form = FormBody.Builder()
                .add("grant_type", "refresh_token")
                .add("refresh_token", refresh)
                .add("client_id", site.clientId)
                .build()
            return try {
                val next = tokenBlocking(site, form, again)
                secrets.save(next)
                next.accessToken
            } catch (e: IOException) {
                again.accessToken // offline: keep the token, the request fails on its own
            } catch (e: AppError) {
                signedOut(site.id) // a failed refresh signs out of that site; Reader keeps working (spec 6)
            }
        }
    }

    private fun signedOut(siteId: String): String? {
        secrets.remove(siteId)
        changes.value++
        return null
    }

    private suspend fun token(site: Site, form: FormBody, previous: Session?): Session =
        withContext(Dispatchers.IO) {
            try {
                tokenBlocking(site, form, previous)
            } catch (e: IOException) {
                throw AppError.Offline
            }
        }

    private fun tokenBlocking(site: Site, form: FormBody, previous: Session?): Session {
        val request = Request.Builder().url(site.tokenUrl).post(form).header("Accept", "application/json").build()
        http.newCall(request).execute().use { response ->
            val body = response.body?.string().orEmpty()
            val json = runCatching { AppJson.parseToJsonElement(body) }.getOrNull()
            if (!response.isSuccessful) {
                throw AppError.fromStatus(response.code, json["error"].str ?: json["code"].str, response.header("X-Request-Id"), null, json["error_description"].str)
            }
            val access = json["access_token"].str ?: throw AppError.Unknown("no access_token")
            val expiresIn = json["expires_in"].long ?: 3600
            return Session(
                siteId = site.id,
                accessToken = access,
                refreshToken = json["refresh_token"].str ?: previous?.refreshToken,
                expiresAt = clock() + expiresIn * 1000,
                userId = previous?.userId,
                userName = previous?.userName,
            )
        }
    }

    /** Adds the bearer and X-Siteaccess; repeats a read once after a 401 with a refreshed token (spec 6 step 5). */
    fun interceptor(site: Site): Interceptor = Interceptor { chain ->
        val original = chain.request()
        if (original.url.encodedPath.endsWith("/oauth/token")) return@Interceptor chain.proceed(original)
        fun build(token: String?): Request = original.newBuilder().apply {
            if (token != null) header("Authorization", "Bearer $token")
            removeHeader("X-Exp-Read")
            site.siteaccess?.let { header("X-Siteaccess", it) }
        }.build()
        val token = bearer(site)
        val response = chain.proceed(build(token))
        val isRead = original.method == "GET" || original.header("X-Exp-Read") == "1"
        if (response.code == 401 && token != null && isRead && !(secrets.session(site.id)?.apiKey ?: false)) {
            response.close()
            val fresh = bearer(site, forceRefresh = true)
            return@Interceptor chain.proceed(build(fresh))
        }
        response
    }
}
