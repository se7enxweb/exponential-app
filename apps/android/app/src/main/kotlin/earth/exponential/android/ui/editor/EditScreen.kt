// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import android.content.Context
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.core.AppJson
import earth.exponential.android.core.EditorKind
import earth.exponential.android.core.FieldCodec
import earth.exponential.android.core.RichText
import earth.exponential.android.core.RichTextMarkup
import earth.exponential.android.core.Route
import earth.exponential.android.core.arr
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.items
import earth.exponential.android.core.str
import earth.exponential.android.core.toJson
import earth.exponential.android.data.DraftEntity
import earth.exponential.android.data.FieldInput
import earth.exponential.android.data.MutationResult
import earth.exponential.android.data.Site
import earth.exponential.android.data.Upload
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.errorText
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.reader.FieldShape
import earth.exponential.android.ui.reader.FieldShapes
import earth.exponential.android.ui.reader.FieldView
import earth.exponential.android.ui.reader.RichTextView
import earth.exponential.android.ui.theme.Tokens
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.util.UUID

/** Everything E3 knows about the object being edited. */
private data class EditTarget(
    val localId: String,
    val contentId: Int?,
    val classIdentifier: String,
    val className: String,
    val name: String,
    val parentLocationId: Int?,
    val language: String?,
    val fields: List<FormField>,
    val initial: Map<String, FieldValue>,
    val serverVersion: Int?,
    val publishedVersion: Int?,
    val mainLocationId: Int?,
    val remoteId: String,
    /** E6: the language is new for this object, so the first write is translateContent. */
    val translating: Boolean = false,
)

/**
 * E3 Edit: the form of the class contract, one editor per datatype; Save draft, Preview, Publish, Discard; autosave
 * every 5 s; edit lock with the set `editorial`; offline saves queued (spec 8).
 */
@Composable
fun EditScreen(model: AppModel, site: Site, nav: Nav, contentId: Int?, version: Int?, language: String?, localId: String?) {
    val container = model.container
    val api = container.api(site)
    val editor = container.editor(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val online by container.online.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var target by remember { mutableStateOf<EditTarget?>(null) }
    var loadError by remember { mutableStateOf<AppError?>(null) }
    val values = remember { mutableStateMapOf<String, FieldValue>() }
    val errors = remember { mutableStateMapOf<String, String>() }
    var serverVersion by remember { mutableStateOf<Int?>(null) }
    var currentContentId by remember { mutableStateOf(contentId) }
    var dirtySinceServer by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var lockHolder by remember { mutableStateOf<String?>(null) }
    var conflict by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf(false) }
    var draftEditingOff by remember { mutableStateOf(false) }
    var reloadTick by remember { mutableStateOf(0) }
    val wide = LocalConfiguration.current.screenWidthDp >= 1024

    LaunchedEffect(contentId, version, localId, reloadTick) {
        loadError = null
        try {
            val t = loadTarget(container, site, contentId, version, language, localId, caps?.has("editorial") == true)
            target = t
            values.clear(); values.putAll(t.initial)
            serverVersion = t.serverVersion
            currentContentId = t.contentId
        } catch (e: Throwable) {
            loadError = AppError.from(e)
        }
    }

    // Edit lock (set editorial): acquire on open, release on close; held by another user = read-only banner.
    val lockId = currentContentId
    DisposableEffect(lockId, caps?.has("editorial")) {
        var acquired = false
        val job = if (lockId != null && caps?.has("editorial") == true) scope.launchCatching {
            try {
                editorLock(api, lockId, language)
                acquired = true
            } catch (e: LockedException) {
                lockHolder = e.holder
            }
        } else null
        onDispose {
            job?.cancel()
            if (acquired && lockId != null) container.scope.launchCatching { api.editorial.lockRelease(lockId) }
        }
    }

    fun snapshot(): String = toJson(values.mapValues { (id, v) ->
        mapOf("value" to encodedValue(target?.fields?.firstOrNull { it.identifier == id }, v), "raw" to v.value,
            "format" to if (target?.fields?.firstOrNull { it.identifier == id }?.kind == EditorKind.RichText) "HTML" else null,
            "upload" to v.uploadUri, "uploadName" to v.uploadName, "uploadMime" to v.uploadMime, "decorative" to v.decorative)
    }).toString()

    suspend fun autosave(pending: Boolean = false) {
        val t = target ?: return
        container.saveDraftLocally(DraftEntity(
            siteId = site.id, localId = currentContentId?.toString() ?: t.localId, contentId = currentContentId, version = serverVersion,
            language = t.language, classIdentifier = t.classIdentifier, name = values["title"]?.value?.ifBlank { null } ?: values["name"]?.value?.ifBlank { null } ?: t.name,
            modified = System.currentTimeMillis(), parentLocationId = t.parentLocationId, remoteId = t.remoteId, formJson = snapshot(),
            pendingSave = pending, publishedVersion = t.publishedVersion,
        ))
        if (currentContentId != null && t.localId.startsWith("new-")) container.db.drafts().remove(site.id, t.localId)
    }

    // Autosave every 5 s and when the screen goes (spec E3: never lose typing).
    LaunchedEffect(target) {
        while (target != null) {
            delay(5_000)
            if (dirtySinceServer) autosave()
        }
    }
    DisposableEffect(Unit) { onDispose { if (dirtySinceServer) container.scope.launchCatching { autosave() } } }

    fun validate(): Boolean {
        errors.clear()
        val t = target ?: return false
        for (f in t.fields) {
            val v = values[f.identifier] ?: FieldValue()
            val empty = if (FieldCodec.isUpload(f.kind)) v.uploadUri == null && v.previewUrl == null else v.value.isBlank()
            if (f.required && empty) errors[f.identifier] = context.getString(R.string.editorFieldRequired, f.name)
            if (f.kind == EditorKind.Image && v.uploadUri != null && model.config.features.requireAltText && !v.decorative && v.value.isBlank()) {
                errors[f.identifier] = context.getString(R.string.editorAltRequired)
            }
            if (f.kind == EditorKind.Email && !FieldCodec.isValidEmail(v.value)) errors[f.identifier] = context.getString(R.string.errorBadInput)
            if (f.kind == EditorKind.Isbn && !FieldCodec.isValidIsbn(v.value)) errors[f.identifier] = context.getString(R.string.errorBadInput)
        }
        return errors.isEmpty()
    }

    fun inputs(onlyChanged: Boolean): List<FieldInput> {
        val t = target ?: return emptyList()
        return t.fields.mapNotNull { f ->
            val v = values[f.identifier] ?: return@mapNotNull null
            if (onlyChanged && v == t.initial[f.identifier]) return@mapNotNull null
            when {
                f.kind == EditorKind.Generic || f.kind == EditorKind.Tags -> null
                FieldCodec.isUpload(f.kind) -> v.uploadUri?.let { uri ->
                    val bytes = context.contentResolver.openInputStream(Uri.parse(uri))?.use { it.readBytes() } ?: return@mapNotNull null
                    FieldInput(f.identifier, if (f.kind == EditorKind.Image) (if (v.decorative) "" else v.value) else v.uploadName,
                        upload = Upload(bytes, v.uploadName ?: "upload", v.uploadMime ?: "application/octet-stream"))
                }
                f.kind == EditorKind.RichText -> FieldInput(f.identifier, RichTextMarkup.toHtml(v.value), "HTML")
                else -> FieldInput(f.identifier, encodedValue(f, v) ?: return@mapNotNull null)
            }
        }
    }

    fun handle(e: Throwable) {
        val err = AppError.from(e)
        when {
            err is AppError.Conflict -> conflict = true
            err is AppError.BadInput && err.field != null -> errors[err.field] = err.detail ?: context.getString(R.string.errorBadInput)
            else -> model.fail(err)
        }
    }

    fun after(result: MutationResult, published: Boolean) {
        currentContentId = result.contentId ?: currentContentId
        when (result.status.uppercase()) {
            "PUBLISHED" -> {
                model.say(R.string.editorPublished)
                container.scope.launchCatching { container.db.drafts().remove(site.id, currentContentId.toString()); target?.let { container.db.drafts().remove(site.id, it.localId) } }
                dirtySinceServer = false
                val node = result.nodeId ?: target?.mainLocationId
                nav.back()
                nav.go(node?.let { Route.LocationById(it) } ?: Route.ContentById(currentContentId ?: return))
            }
            "PENDING" -> { model.say(R.string.editorPending); dirtySinceServer = false; nav.back() }
            "CANCELLED" -> model.say(R.string.editorCancelled)
            else -> {
                serverVersion = result.version ?: serverVersion
                dirtySinceServer = false
                if (!published) model.say(R.string.editorSaved)
                container.scope.launchCatching { autosave() }
            }
        }
    }

    fun save() {
        val t = target ?: return
        if (!validate()) return
        scope.launchCatching {
            busy = true
            try {
                if (!online) {
                    autosave(pending = true)
                    model.say(R.string.editorSavedOffline)
                    dirtySinceServer = false
                    return@launchCatching
                }
                val id = currentContentId
                val result = when {
                    id == null -> editor.create(t.parentLocationId ?: throw AppError.BadInput(null, null), t.classIdentifier, inputs(false), t.language, t.remoteId, publish = false)
                    t.translating && serverVersion == null -> editor.translate(id, t.language!!, inputs(false), publish = false)
                    serverVersion != null && !draftEditingOff -> try {
                        editor.updateDraft(id, serverVersion!!, inputs(false), t.language)
                    } catch (e: AppError.Disabled) {
                        // gap G4: without DraftEditing the draft stays on this device until Publish
                        draftEditingOff = true
                        autosave()
                        model.say(R.string.editorSavedOffline)
                        null
                    }
                    serverVersion != null -> { autosave(); model.say(R.string.editorSaved); null }
                    else -> editor.update(id, inputs(true), t.language, publish = false)
                }
                if (result != null) after(result, published = false)
            } catch (e: Throwable) {
                handle(e)
            } finally {
                busy = false
            }
        }
    }

    fun publish(force: Boolean = false) {
        val t = target ?: return
        if (!validate()) return
        if (!online) { model.fail(AppError.Offline); return }
        scope.launchCatching {
            busy = true
            try {
                val id = currentContentId
                val result = when {
                    id == null -> editor.create(t.parentLocationId ?: throw AppError.BadInput(null, null), t.classIdentifier, inputs(false), t.language, t.remoteId, publish = true)
                    t.translating && serverVersion == null -> editor.translate(id, t.language!!, inputs(false), publish = true)
                    serverVersion != null && !dirtySinceServer -> editor.publish(id, serverVersion!!, if (force) null else t.publishedVersion)
                    serverVersion != null && !draftEditingOff -> {
                        val saved = editor.updateDraft(id, serverVersion!!, inputs(false), t.language)
                        editor.publish(id, saved.version ?: serverVersion!!, if (force) null else t.publishedVersion)
                    }
                    else -> editor.update(id, inputs(serverVersion == null), t.language, publish = true)
                }
                after(result, published = true)
            } catch (e: Throwable) {
                handle(e)
            } finally {
                busy = false
            }
        }
    }

    fun discard() {
        val t = target ?: return
        scope.launchCatching {
            val id = currentContentId
            val v = serverVersion
            if (id != null && v != null) {
                runCatching { editor.discard(id, v) }.recoverCatching { api.editorial.discard(id, v) }.onFailure { handle(it); return@launchCatching }
            }
            container.db.drafts().remove(site.id, t.localId)
            id?.let { container.db.drafts().remove(site.id, it.toString()) }
            dirtySinceServer = false
            nav.back()
        }
    }

    val t = target
    when {
        loadError != null && t == null -> ErrorState(loadError!!, onRetry = { reloadTick++ })
        t == null -> Loading()
        else -> {
            val readOnly = lockHolder != null
            val form: @Composable (Modifier) -> Unit = { modifier ->
                LazyColumn(modifier.testTag("screen_edit"), contentPadding = androidx.compose.foundation.layout.PaddingValues(Tokens.spaceLg)) {
                    item {
                        Text(if (t.contentId == null) stringResource(R.string.editorNewTitle, t.className) else t.name,
                            style = MaterialTheme.typography.headlineSmall, modifier = Modifier.semantics { heading() })
                        Text(listOfNotNull(t.className, t.language).joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                        lockHolder?.let { holder ->
                            Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer),
                                modifier = Modifier.fillMaxWidth().padding(vertical = Tokens.spaceSm).semantics { liveRegion = LiveRegionMode.Polite }) {
                                Row(Modifier.padding(Tokens.spaceMd), verticalAlignment = Alignment.CenterVertically) {
                                    ExpIcon(ExpIcons.lock, null)
                                    Text(stringResource(R.string.editorLocked, holder), modifier = Modifier.padding(start = Tokens.spaceSm))
                                }
                            }
                        }
                        Toolbar(busy, readOnly, online, onSave = ::save, onPreview = { preview = true }, onPublish = { publish() }, onDiscard = { confirmDiscard = true })
                        HorizontalDivider()
                    }
                    val grouped = t.fields.groupBy { it.category ?: "" }
                    grouped.forEach { (category, fields) ->
                        if (category.isNotBlank() && grouped.size > 1) item(key = "cat-$category") {
                            Text(category, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = Tokens.spaceLg).semantics { heading() })
                        }
                        items(fields, key = { it.identifier }) { f ->
                            FieldEditor(
                                f, values[f.identifier] ?: FieldValue(), errors[f.identifier], readOnly, api,
                                editUrl = currentContentId?.let { site.baseUrl.trimEnd('/') + "/content/edit/$it" },
                                requireAlt = model.config.features.requireAltText,
                            ) { v -> values[f.identifier] = v; errors.remove(f.identifier); dirtySinceServer = true }
                        }
                    }
                }
            }
            Box(Modifier.fillMaxSize().onPreviewKeyEvent { e ->
                // spec 12 keyboard: Ctrl+S save draft, Ctrl+Enter publish
                if (e.type == KeyEventType.KeyDown && e.isCtrlPressed && e.key == Key.S) { save(); true }
                else if (e.type == KeyEventType.KeyDown && e.isCtrlPressed && e.key == Key.Enter) { publish(); true }
                else false
            }) {
                if (wide) Row(Modifier.fillMaxSize()) {
                    form(Modifier.weight(1f))
                    VerticalDivider()
                    Box(Modifier.weight(1f)) { PreviewPane(t, values) }
                } else form(Modifier.fillMaxSize())
            }
            if (preview) AlertDialog(
                onDismissRequest = { preview = false },
                confirmButton = { TextButton(onClick = { preview = false }) { Text(stringResource(R.string.actionClose)) } },
                title = { Text(stringResource(R.string.editorPreview)) },
                text = { Box(Modifier.fillMaxWidth()) { PreviewPane(t, values) } },
            )
            if (conflict) AlertDialog(
                onDismissRequest = { conflict = false },
                title = { Text(stringResource(R.string.editorConflictTitle)) },
                text = { Text(stringResource(R.string.editorConflictBody)) },
                confirmButton = { TextButton(onClick = { conflict = false; publish(force = true) }) { Text(stringResource(R.string.editorConflictPublishAnyway)) } },
                dismissButton = { TextButton(onClick = { conflict = false; reloadTick++ }) { Text(stringResource(R.string.editorConflictReload)) } },
            )
            if (confirmDiscard) AlertDialog(
                onDismissRequest = { confirmDiscard = false },
                text = { Text(stringResource(R.string.editorDiscardConfirm)) },
                confirmButton = { TextButton(onClick = { confirmDiscard = false; discard() }) { Text(stringResource(R.string.editorDiscard)) } },
                dismissButton = { TextButton(onClick = { confirmDiscard = false }) { Text(stringResource(R.string.actionCancel)) } },
            )
        }
    }
}

@Composable
private fun Toolbar(busy: Boolean, readOnly: Boolean, online: Boolean, onSave: () -> Unit, onPreview: () -> Unit, onPublish: () -> Unit, onDiscard: () -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(vertical = Tokens.spaceSm), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        OutlinedButton(onClick = onSave, enabled = !busy && !readOnly, modifier = Modifier.testTag("edit_save")) {
            ExpIcon(ExpIcons.save, null); Text(stringResource(R.string.editorSaveDraft), Modifier.padding(start = Tokens.spaceXs))
        }
        OutlinedButton(onClick = onPreview, enabled = !busy, modifier = Modifier.testTag("edit_preview")) {
            ExpIcon(ExpIcons.preview, null); Text(stringResource(R.string.editorPreview), Modifier.padding(start = Tokens.spaceXs))
        }
        Button(onClick = onPublish, enabled = !busy && !readOnly && online, modifier = Modifier.testTag("edit_publish")) {
            ExpIcon(ExpIcons.publish, null, mirror = true); Text(stringResource(R.string.editorPublish), Modifier.padding(start = Tokens.spaceXs))
        }
        TextButton(onClick = onDiscard, enabled = !busy && !readOnly, modifier = Modifier.testTag("edit_discard")) {
            ExpIcon(ExpIcons.discard, null); Text(stringResource(R.string.editorDiscard), Modifier.padding(start = Tokens.spaceXs))
        }
    }
}

/** Preview through R3's renderers (spec E3), from the form values. */
@Composable
private fun PreviewPane(t: EditTarget, values: Map<String, FieldValue>) {
    LazyColumn(Modifier.fillMaxSize().padding(Tokens.spaceLg), verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
        item { Text(values["title"]?.value?.ifBlank { null } ?: values["name"]?.value?.ifBlank { null } ?: t.name, style = MaterialTheme.typography.headlineMedium) }
        items(t.fields, key = { "p-" + it.identifier }) { f ->
            val v = values[f.identifier] ?: return@items
            val shape: FieldShape? = when (f.kind) {
                EditorKind.RichText -> RichText.parse(RichTextMarkup.toHtml(v.value)).takeIf { it.isNotEmpty() }?.let { FieldShape.Rich(it) }
                EditorKind.Image -> (v.uploadUri ?: v.previewUrl)?.let { FieldShape.Image(earth.exponential.android.ui.reader.ImageItem(it, v.value, null, null, emptyMap())) }
                EditorKind.Boolean -> FieldShape.Bool(v.value == "1")
                EditorKind.Generic, EditorKind.Tags, EditorKind.File, EditorKind.Media -> null
                else -> v.value.takeIf { it.isNotBlank() }?.let { FieldShape.Text(it) }
            }
            if (shape != null) FieldView(f.name, shape, onLink = {}, onOpenRef = {}, onImage = {}, onTag = {}, imageAlias = "large")
        }
    }
}

/** The value written for a field, in the datatype's string format; null when the input cannot be written. */
fun encodedValue(field: FormField?, v: FieldValue): String? = when (field?.kind) {
    EditorKind.Decimal -> FieldCodec.decimal(v.value, java.util.Locale.getDefault())
    EditorKind.Integer -> FieldCodec.integer(v.value)
    EditorKind.Text, EditorKind.Email, EditorKind.Isbn -> v.value.trim()
    else -> v.value
}

class LockedException(val holder: String) : Exception(holder)

private suspend fun editorLock(api: earth.exponential.android.data.SiteApi, contentId: Int, language: String?) {
    try {
        api.editorial.lockAcquire(contentId, language)
    } catch (e: AppError.Conflict) {
        val lock = runCatching { api.operations.get("editorial/objects/$contentId/lock", mapOf("language" to language)) }.getOrNull()
        throw LockedException(lock["userName"].str ?: lock["lock"]["userName"].str ?: "?")
    } catch (e: AppError.NotFound) {
        // edit locks are off on this site
    } catch (e: AppError.Forbidden) {
    }
}

internal fun CoroutineScope.launchCatching(block: suspend CoroutineScope.() -> Unit) = launch { runCatching { block() } }

/** Reads what the form starts from: the local autosave, else the server's draft or published version. */
private suspend fun loadTarget(
    container: earth.exponential.android.AppContainer,
    site: Site,
    contentId: Int?,
    version: Int?,
    language: String?,
    localId: String?,
    editorialSet: Boolean,
): EditTarget {
    val api = container.api(site)
    val local = when {
        localId != null -> container.db.drafts().get(site.id, localId)
        contentId != null -> container.db.drafts().get(site.id, contentId.toString())
        else -> null
    }
    val id = contentId ?: local?.contentId
    var published: earth.exponential.client.models.Content? = null
    var versionJson: JsonElement? = null
    val classIdentifier: String
    if (id != null) {
        published = runCatching { api.content(id, language) }.getOrNull()
        versionJson = runCatching { container.editor(site).readVersion(id, version ?: local?.version, language) }.getOrNull()
        classIdentifier = published?.classIdentifier ?: versionJson["classIdentifier"].str ?: local?.classIdentifier ?: throw AppError.NotFound
    } else {
        classIdentifier = local?.classIdentifier ?: throw AppError.NotFound
    }
    val cls = api.contentClass(classIdentifier)
    // editorial.drafts.form carries categories and stored values of a draft (spec 9, gap G6)
    val form = if (editorialSet && id != null && (version ?: local?.version) != null)
        runCatching { api.editorial.form(id, (version ?: local?.version)!!) }.getOrNull() else null
    val formFields = form["fields"].items().associateBy { it["identifier"].str ?: "" }
    val fields = cls.fields.filter { it.datatype !in FieldCodec.hiddenDatatypes }.map { f ->
        val ff = formFields[f.identifier]
        FormField(f.identifier, f.name, f.datatype, f.required, f.description, f.options?.mapNotNull { it.name }.orEmpty(), ff["category"].str)
    }
    val gqlValues = versionJson["formFields"].arr.associate { (it["identifier"].str ?: "") to it }
    val initial = HashMap<String, FieldValue>()
    for (f in fields) {
        val stored = formFields[f.identifier]?.let { it["value"] }
        val fromServer = when {
            stored != null && stored.str != null -> stored.str!!
            gqlValues[f.identifier]?.get("value").str != null -> gqlValues[f.identifier]["value"].str!!
            f.kind == EditorKind.Boolean && gqlValues[f.identifier]["checked"].bool != null -> FieldCodec.boolean(gqlValues[f.identifier]["checked"].bool!!)
            else -> FieldCodec.initialValue(f.datatype, published?.fields?.get(f.identifier))
        }
        val preview = if (f.kind == EditorKind.Image) FieldShapes.image(published?.fields?.get(f.identifier))?.url else null
        initial[f.identifier] = FieldValue(if (f.kind == EditorKind.RichText) RichTextMarkup.fromHtml(fromServer) else fromServer, previewUrl = preview)
    }
    // the local autosave wins: it is the newest typing (spec E3)
    local?.formJson?.let { json ->
        val saved = runCatching { AppJson.parseToJsonElement(json) as JsonObject }.getOrNull()
        saved?.forEach { (k, v) ->
            initial[k] = FieldValue(v["raw"].str ?: v["value"].str ?: "", v["upload"].str, v["uploadName"].str, v["uploadMime"].str, v["decorative"].bool ?: false, initial[k]?.previewUrl)
        }
    }
    return EditTarget(
        localId = local?.localId ?: id?.toString() ?: localId ?: ("new-" + UUID.randomUUID()),
        contentId = id,
        classIdentifier = classIdentifier,
        className = cls.name,
        name = published?.name ?: versionJson["name"].str ?: local?.name ?: cls.name,
        parentLocationId = local?.parentLocationId,
        language = language ?: local?.language ?: published?.language,
        fields = fields,
        initial = initial,
        serverVersion = version ?: local?.version,
        publishedVersion = versionJson["currentVersion"].int ?: local?.publishedVersion,
        mainLocationId = published?.mainLocationId ?: versionJson["mainLocation"]["id"].int,
        remoteId = local?.remoteId ?: "app-" + UUID.randomUUID(),
        translating = id != null && language != null && published != null && language !in published.languages,
    )
}

