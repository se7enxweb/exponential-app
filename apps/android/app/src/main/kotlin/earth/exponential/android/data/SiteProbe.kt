// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.AppJson
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.str
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

/** Adding a site (spec 7): GET {url}/api/content/v1/version must answer JSON with `api`. */
class SiteProbe(private val http: OkHttpClient, private val allowHttp: Boolean) {
    sealed class Result {
        data class Found(val baseUrl: String, val name: String, val kernel: String?) : Result()
        object HttpsOnly : Result()
        object Unreachable : Result()
        object NotExponential : Result()
        object Disabled : Result()
        object TooOld : Result()
    }

    fun normalize(input: String): String? {
        var u = input.trim().trimEnd('/')
        if (u.isEmpty()) return null
        if (!u.contains("://")) u = "https://$u"
        return u
    }

    suspend fun check(input: String): Result = withContext(Dispatchers.IO) {
        val base = normalize(input) ?: return@withContext Result.NotExponential
        if (base.startsWith("http://") && !allowHttp) return@withContext Result.HttpsOnly
        if (!base.startsWith("https://") && !base.startsWith("http://")) return@withContext Result.HttpsOnly
        val request = runCatching { Request.Builder().url("$base/api/content/v1/version").header("Accept", "application/json").build() }.getOrNull()
            ?: return@withContext Result.NotExponential
        try {
            http.newCall(request).execute().use { r ->
                val body = r.body?.string().orEmpty()
                val json = runCatching { AppJson.parseToJsonElement(body) }.getOrNull()
                when {
                    r.isSuccessful && json["api"].int != null -> {
                        val name = runCatching {
                            http.newCall(Request.Builder().url("$base/api/content/v1/resolve?path=/").header("Accept", "application/json").build()).execute().use { rr ->
                                AppJson.parseToJsonElement(rr.body?.string().orEmpty())["name"].str
                            }
                        }.getOrNull() ?: base.substringAfter("://").substringBefore('/')
                        Result.Found(base, name, json["kernel"].str)
                    }
                    r.code == 404 && json["code"].str.equals("disabled", true) -> Result.Disabled
                    r.code == 404 && json != null && json["error_message"].str != null -> Result.TooOld
                    r.code == 404 -> Result.TooOld
                    else -> Result.NotExponential
                }
            }
        } catch (e: IOException) {
            Result.Unreachable
        }
    }
}
