// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import earth.exponential.android.core.AppError
import earth.exponential.android.data.CacheCall
import earth.exponential.android.data.CacheDao
import earth.exponential.android.data.CacheEntry
import earth.exponential.android.data.HttpCache
import earth.exponential.android.data.Session
import earth.exponential.android.data.SessionManager
import earth.exponential.android.data.SessionStore
import earth.exponential.android.data.Site
import earth.exponential.android.data.withCache
import earth.exponential.client.ExponentialClient
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** An in-memory CacheDao: the interceptor's contract without Room. */
class MemoryCacheDao : CacheDao {
    val rows = linkedMapOf<String, CacheEntry>()
    private val bytes = MutableStateFlow(0L)
    private fun changed() { bytes.value = rows.values.sumOf { it.bytes } }
    override suspend fun get(key: String) = rows[key]
    override fun getBlocking(key: String) = rows[key]
    override fun putBlocking(entry: CacheEntry) { rows[entry.key] = entry; changed() }
    override fun touchBlocking(key: String, now: Long) { rows[key]?.let { rows[key] = it.copy(lastAccess = now) } }
    override fun revalidatedBlocking(key: String, now: Long) { rows[key]?.let { rows[key] = it.copy(fetchedAt = now, lastAccess = now) } }
    override fun totalBytesBlocking() = rows.values.sumOf { it.bytes }
    override fun totalBytes(): Flow<Long> = bytes
    override fun oldestUnpinnedBlocking(limit: Int) = rows.values.filter { !it.pinned }.sortedBy { it.lastAccess }.take(limit)
    override fun deleteBlocking(key: String) { rows.remove(key); changed() }
    override suspend fun privateEntries(siteId: String) = rows.values.filter { it.siteId == siteId && it.userId != "anonymous" }
    override suspend fun unpinned() = rows.values.filter { !it.pinned }
    override suspend fun all() = rows.values.toList()
    override suspend fun delete(keys: List<String>) { keys.forEach { rows.remove(it) }; changed() }
    override suspend fun setPinned(keys: List<String>, pinned: Boolean) { keys.forEach { k -> rows[k]?.let { rows[k] = it.copy(pinned = pinned) } } }
    override fun pinnedContent(siteId: String): Flow<List<CacheEntry>> = bytes.map { rows.values.filter { it.siteId == siteId && it.pinned && it.contentId != null } }
    override suspend fun pinnedEntries(siteId: String) = rows.values.filter { it.siteId == siteId && it.pinned }
    override suspend fun searchOffline(siteId: String, q: String) = rows.values.filter { it.siteId == siteId && (it.title?.contains(q, true) == true || it.searchText?.contains(q, true) == true) }
    override suspend fun pinnedBytes(siteId: String, contentId: Int, extraKeys: List<String>) = rows.values.filter { it.pinned && it.contentId == contentId }.sumOf { it.bytes }
}

class MemorySessions : SessionStore {
    val map = HashMap<String, Session>()
    override fun session(siteId: String) = map[siteId]
    override fun save(session: Session) { map[session.siteId] = session }
    override fun remove(siteId: String) { map.remove(siteId) }
}

/** spec 8: ETag, If-None-Match and 304 reuse, offline answers, eviction; spec 6: refresh and the 401 retry. */
class NetworkTest {
    @get:Rule val folder = TemporaryFolder()
    private val server = MockWebServer()
    private val dao = MemoryCacheDao()
    private lateinit var cache: HttpCache
    private val location = TestFiles.text("contract/fixtures/location-170.json")

    @Before fun setUp() {
        server.start()
        cache = HttpCache(folder.newFolder("cache"), dao, { 50L * 1024 * 1024 })
    }

    @After fun tearDown() = server.shutdown()

    private fun client(): ExponentialClient {
        val http = OkHttpClient.Builder().addInterceptor(cache.interceptor("demo", { "anonymous" })).build()
        return ExponentialClient(server.url("/api/content/v1").toString(), http)
    }

    @Test fun etagIsSentAndA304ReusesTheStoredBody() = runBlocking {
        server.enqueue(MockResponse().setBody(location).setHeader("ETag", "\"v1\"").setHeader("Content-Type", "application/json"))
        server.enqueue(MockResponse().setResponseCode(304))
        val c = client()
        assertEquals("Power-up Smoothie", c.location(170).name)
        assertNull(server.takeRequest().getHeader("If-None-Match"))
        assertEquals("Power-up Smoothie", c.location(170).name)
        assertEquals("\"v1\"", server.takeRequest().getHeader("If-None-Match"))
        val row = dao.rows.values.single()
        assertEquals(168, row.contentId)
        assertEquals("Power-up Smoothie", row.title)
        assertTrue(row.searchText!!.contains("spinach", ignoreCase = true))
    }

    @Test fun offlineTheStoredAnswerIsServed() = runBlocking {
        server.enqueue(MockResponse().setBody(location).setHeader("ETag", "\"v1\""))
        val c = client()
        c.location(170)
        server.shutdown()
        val call = CacheCall()
        val again = withCache(call) { c.location(170) }
        assertEquals("Power-up Smoothie", again.name)
        assertTrue(call.offline)
        assertTrue(call.fromCache)
    }

    @Test fun cacheOnlyNeverTouchesTheNetwork() = runBlocking {
        val c = client()
        try {
            withCache(CacheCall(CacheCall.Mode.CacheOnly)) { c.location(170) }
            fail("nothing is stored yet")
        } catch (e: Exception) {
            // 504 not_cached
        }
        assertEquals(0, server.requestCount)
    }

    @Test fun signOutDropsOnlyThePrivateAnswers() = runBlocking {
        val http = OkHttpClient.Builder().addInterceptor(cache.interceptor("demo", { "user:14" })).build()
        server.enqueue(MockResponse().setBody(location))
        ExponentialClient(server.url("/api/content/v1").toString(), http).location(170)
        server.enqueue(MockResponse().setBody(location))
        client().location(170)
        assertEquals(2, dao.rows.size)
        cache.clearPrivate("demo")
        assertEquals(listOf("anonymous"), dao.rows.values.map { it.userId })
    }

    @Test fun unpinnedEntriesAreEvictedBeyondTheLimit() = runBlocking {
        val small = HttpCache(folder.newFolder("small"), dao, { 10L })
        val http = OkHttpClient.Builder().addInterceptor(small.interceptor("demo", { "anonymous" })).build()
        server.enqueue(MockResponse().setBody(location))
        withCache(CacheCall(pin = true)) { ExponentialClient(server.url("/api/content/v1").toString(), http).location(170) }
        server.enqueue(MockResponse().setBody(location))
        ExponentialClient(server.url("/api/content/v1").toString(), http).location(171)
        assertEquals(1, dao.rows.size)
        assertTrue(dao.rows.values.single().pinned)
    }

    private fun site() = Site("demo", "Demo", server.url("").toString().trimEnd('/'))

    @Test fun refreshHappensBeforeExpiryAndOnceAfterA401() {
        val store = MemorySessions()
        val now = 1_000_000L
        store.save(Session("demo", "old", "refresh-1", expiresAt = now + 30_000))
        val sessions = SessionManager(store, OkHttpClient(), "earth.exponential.app:/oauth/callback") { now }
        server.enqueue(MockResponse().setBody("""{"access_token":"new","refresh_token":"refresh-2","expires_in":3600}"""))
        assertEquals("new", sessions.bearer(site()))
        val form = server.takeRequest().body.readUtf8()
        assertTrue(form.contains("grant_type=refresh_token") && form.contains("refresh_token=refresh-1") && form.contains("client_id=exponential-app"))
        assertEquals("refresh-2", store.session("demo")!!.refreshToken)

        // a read answered 401 is repeated once with a refreshed token
        val http = OkHttpClient.Builder().addInterceptor(sessions.interceptor(site())).build()
        server.enqueue(MockResponse().setResponseCode(401).setBody("""{"code":"expired_token"}"""))
        server.enqueue(MockResponse().setBody("""{"access_token":"newer","expires_in":3600}"""))
        server.enqueue(MockResponse().setBody(location))
        val r = http.newCall(okhttp3.Request.Builder().url(server.url("/api/content/v1/locations/170")).build()).execute()
        assertEquals(200, r.code)
        assertEquals("Bearer new", server.takeRequest().getHeader("Authorization"))
        server.takeRequest() // the refresh
        assertEquals("Bearer newer", server.takeRequest().getHeader("Authorization"))
    }

    @Test fun aFailedRefreshSignsOutOfThatSite() {
        val store = MemorySessions()
        store.save(Session("demo", "old", "bad", expiresAt = 0))
        val sessions = SessionManager(store, OkHttpClient(), "earth.exponential.app:/oauth/callback") { 1_000_000L }
        server.enqueue(MockResponse().setResponseCode(400).setBody("""{"error":"invalid_grant"}"""))
        assertNull(sessions.bearer(site()))
        assertNull(store.session("demo"))
    }

    @Test fun theStateMustMatch() = runBlocking {
        val sessions = SessionManager(MemorySessions(), OkHttpClient(), "earth.exponential.app:/oauth/callback")
        val url = sessions.begin(site())
        assertTrue(url.contains("code_challenge_method=S256"))
        try {
            sessions.complete(site(), "code", "forged", null)
            fail("a forged state is refused")
        } catch (e: AppError) {
            assertEquals(0, server.requestCount)
        }
    }
}
