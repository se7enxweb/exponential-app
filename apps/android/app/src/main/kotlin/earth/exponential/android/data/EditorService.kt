// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.str
import kotlinx.serialization.json.JsonElement

/** One field written by a mutation (kernel FieldInput): a value in the datatype's string format, or an upload. */
data class FieldInput(val identifier: String, val value: String?, val format: String? = null, val upload: Upload? = null)

/** What createContent, updateContent, publishDraft ... answer. */
data class MutationResult(val status: String, val contentId: Int?, val nodeId: Int?, val version: Int?) {
    companion object {
        fun from(json: JsonElement?) = MutationResult(json["status"].str ?: "", json["contentId"].int, json["nodeId"].int, json["version"].int)
    }
}

/** Every write of Editor mode, through the shared GraphQL documents (spec 5.2, E2–E6). Never retried (spec 15). */
class EditorService(private val graphQL: GraphQLClient) {
    private fun encode(fields: List<FieldInput>): Pair<List<Map<String, Any?>>, List<Upload>> {
        val uploads = ArrayList<Upload>()
        val list = fields.mapIndexed { i, f ->
            buildMap<String, Any?> {
                put("identifier", f.identifier)
                if (f.value != null) put("value", f.value)
                if (f.format != null) put("format", f.format)
                if (f.upload != null) {
                    put("upload", null)
                    uploads += Upload(f.upload.bytes, f.upload.fileName, f.upload.mimeType, "variables.fields.$i.upload")
                }
            }
        }
        return list to uploads
    }

    suspend fun readVersion(contentId: Int, version: Int?, language: String?): JsonElement? =
        graphQL.run("ContentVersion", mapOf("id" to contentId, "version" to version, "language" to language))["content"]

    suspend fun create(parentId: Int, classIdentifier: String, fields: List<FieldInput>, language: String?, remoteId: String, publish: Boolean): MutationResult {
        val (list, uploads) = encode(fields)
        return MutationResult.from(graphQL.run("CreateContent", mapOf(
            "parentId" to parentId, "classIdentifier" to classIdentifier, "fields" to list, "language" to language,
            "remoteId" to remoteId, "publish" to publish,
        ), uploads)["createContent"])
    }

    suspend fun update(id: Int, fields: List<FieldInput>, language: String?, publish: Boolean): MutationResult {
        val (list, uploads) = encode(fields)
        return MutationResult.from(graphQL.run("UpdateContent", mapOf("id" to id, "fields" to list, "language" to language, "publish" to publish), uploads)["updateContent"])
    }

    suspend fun updateDraft(id: Int, version: Int, fields: List<FieldInput>, language: String?): MutationResult {
        val (list, uploads) = encode(fields)
        return MutationResult.from(graphQL.run("UpdateDraft", mapOf("id" to id, "version" to version, "fields" to list, "language" to language), uploads)["updateDraft"])
    }

    suspend fun translate(id: Int, language: String, fields: List<FieldInput>, publish: Boolean): MutationResult {
        val (list, uploads) = encode(fields)
        return MutationResult.from(graphQL.run("TranslateContent", mapOf("id" to id, "language" to language, "fields" to list, "publish" to publish), uploads)["translateContent"])
    }

    suspend fun publish(id: Int, version: Int, expectedVersion: Int?): MutationResult =
        MutationResult.from(graphQL.run("PublishDraft", mapOf("id" to id, "version" to version, "expectedVersion" to expectedVersion))["publishDraft"])

    suspend fun discard(id: Int, version: Int): MutationResult =
        MutationResult.from(graphQL.run("DiscardDraft", mapOf("id" to id, "version" to version))["discardDraft"])

    suspend fun previewToken(id: Int, version: Int?, language: String?): JsonElement? =
        graphQL.run("CreatePreviewToken", mapOf("id" to id, "version" to version, "language" to language, "ttl" to 3600))["createPreviewToken"]

    suspend fun addLocation(id: Int, parentId: Int) = MutationResult.from(graphQL.run("AddLocation", mapOf("id" to id, "parentId" to parentId))["addLocation"])
    suspend fun move(nodeId: Int, newParentId: Int) = MutationResult.from(graphQL.run("MoveContent", mapOf("nodeId" to nodeId, "newParentId" to newParentId))["moveContent"])
    suspend fun hide(nodeId: Int) = MutationResult.from(graphQL.run("HideContent", mapOf("nodeId" to nodeId))["hideContent"])
    suspend fun reveal(nodeId: Int) = MutationResult.from(graphQL.run("RevealContent", mapOf("nodeId" to nodeId))["revealContent"])
    suspend fun trash(nodeId: Int) = MutationResult.from(graphQL.run("DeleteLocation", mapOf("nodeId" to nodeId, "trash" to true))["deleteContent"])

    suspend fun uploadImage(upload: Upload, parentId: Int, name: String, alt: String?, language: String?): MutationResult =
        MutationResult.from(graphQL.run("UploadImage", mapOf(
            "file" to null, "parentId" to parentId, "name" to name, "alt" to alt, "language" to language, "publish" to true,
        ), listOf(upload))["uploadImage"])
}
