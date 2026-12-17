// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.AppError
import earth.exponential.android.core.AppJson
import earth.exponential.android.core.get
import earth.exponential.android.core.str
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException

/** The shared GraphQL documents of contract/graphql (spec 5.2), split into operations by name. */
class GraphQLDocuments(source: String) {
    private val operations: Map<String, String> = split(source)

    fun operation(name: String): String? = operations[name]

    val names: Set<String> get() = operations.keys

    companion object {
        fun split(source: String): Map<String, String> {
            val result = LinkedHashMap<String, String>()
            var current = StringBuilder()
            var depth = 0
            fun flush() {
                val text = current.toString().trim()
                if (text.isNotEmpty()) {
                    val m = Regex("^(query|mutation|subscription)\\s+(\\w+)").find(text)
                    if (m != null) result[m.groupValues[2]] = text
                }
                current = StringBuilder()
            }
            for (line in source.lines()) {
                val t = line.trim()
                if (depth == 0 && t.startsWith("#")) continue
                if (depth == 0 && (t.startsWith("query ") || t.startsWith("mutation ") || t.startsWith("subscription "))) flush()
                current.append(line).append('\n')
                for (c in line) {
                    if (c == '{') depth++
                    if (c == '}') depth--
                }
            }
            flush()
            return result
        }
    }
}

/** A file part of a GraphQL multipart request (spec E4). */
class Upload(val bytes: ByteArray, val fileName: String, val mimeType: String, val variablePath: String = "variables.file")

private fun problem(response: Response, body: String): AppError {
    val json = runCatching { AppJson.parseToJsonElement(body) }.getOrNull()
    return AppError.fromStatus(
        response.code, json["code"].str, json["requestId"].str ?: response.header("X-Request-Id"),
        response.header("Retry-After")?.trim()?.toLongOrNull(), json["detail"].str ?: json["title"].str,
    )
}

/**
 * GraphQL for every write (spec 5.1): the operations of contract/graphql, sent by name. Mutations are never
 * retried (spec 15); reads may be repeated once after a token refresh (the auth interceptor does that).
 */
class GraphQLClient(private val site: Site, private val http: OkHttpClient, private val documents: GraphQLDocuments) {
    suspend fun run(operation: String, variables: Map<String, Any?> = emptyMap(), uploads: List<Upload> = emptyList()): JsonElement {
        val query = documents.operation(operation) ?: throw AppError.NotSupported("GraphQL $operation")
        return execute(query, operation, variables, uploads)
    }

    suspend fun execute(query: String, operationName: String?, variables: Map<String, Any?>, uploads: List<Upload> = emptyList()): JsonElement =
        withContext(Dispatchers.IO) {
            val vars = variables.toMutableMap()
            for (u in uploads) {
                val parts = u.variablePath.split('.')
                if (parts.size == 2) vars[parts[1]] = null
            }
            val payload = JsonObject(buildMap<String, JsonElement> {
                put("query", JsonPrimitive(query))
                put("variables", earth.exponential.android.core.toJson(vars))
                if (operationName != null) put("operationName", JsonPrimitive(operationName))
            })
            val body: RequestBody = if (uploads.isEmpty()) {
                payload.toString().toRequestBody("application/json".toMediaType())
            } else {
                MultipartBody.Builder().setType(MultipartBody.FORM)
                    .addFormDataPart("operations", payload.toString())
                    .addFormDataPart("map", JsonObject(uploads.indices.associate { i -> i.toString() to JsonArray(listOf(JsonPrimitive(uploads[i].variablePath))) }).toString())
                    .apply {
                        uploads.forEachIndexed { i, u -> addFormDataPart(i.toString(), u.fileName, u.bytes.toRequestBody(u.mimeType.toMediaType())) }
                    }.build()
            }
            val isRead = query.trimStart().startsWith("query") && uploads.isEmpty()
            val request = Request.Builder().url(site.graphqlUrl).post(body).header("Accept", "application/json")
                .apply { if (isRead) header("X-Exp-Read", "1") }.build()
            val response = try {
                http.newCall(request).execute()
            } catch (e: IOException) {
                throw AppError.Offline
            }
            response.use {
                val text = it.body?.string().orEmpty()
                val json = runCatching { AppJson.parseToJsonElement(text) }.getOrNull()
                if (json == null || (json["data"] == null && json["errors"] == null)) {
                    if (!it.isSuccessful) throw problem(it, text)
                    throw AppError.Unknown("invalid GraphQL answer")
                }
                val errors = (json["errors"] as? JsonArray).orEmpty()
                if (errors.isNotEmpty()) {
                    val first = errors.first()
                    val ext = first["extensions"]
                    throw AppError.fromGraphQL(ext["code"].str, first["message"].str, ext["field"].str ?: ext["identifier"].str, it.header("X-Request-Id"))
                }
                json["data"] ?: JsonNull
            }
        }
}

/** The feature-set operations below /api/content/v1/<set>/ (spec 5.1), plain HTTP + JSON until gap G1 closes. */
class OperationsClient(private val site: Site, private val http: OkHttpClient) {
    suspend fun get(path: String, query: Map<String, String?> = emptyMap()): JsonElement {
        val url = site.operationUrl(path).toHttpUrl().newBuilder().apply {
            query.forEach { (k, v) -> if (v != null) addQueryParameter(k, v) }
        }.build()
        return send(Request.Builder().url(url).get().build())
    }

    suspend fun post(path: String, body: Map<String, Any?> = emptyMap(), method: String = "POST"): JsonElement {
        val json = earth.exponential.android.core.toJson(body).toString().toRequestBody("application/json".toMediaType())
        return send(Request.Builder().url(site.operationUrl(path)).method(method, json).build())
    }

    private suspend fun send(request: Request): JsonElement = withContext(Dispatchers.IO) {
        val response = try {
            http.newCall(request.newBuilder().header("Accept", "application/json").build()).execute()
        } catch (e: IOException) {
            throw AppError.Offline
        }
        response.use {
            val text = it.body?.string().orEmpty()
            if (!it.isSuccessful) throw problem(it, text)
            if (text.isBlank()) JsonNull else runCatching { AppJson.parseToJsonElement(text) }.getOrElse { throw AppError.Unknown("invalid answer") }
        }
    }
}
