// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import earth.exponential.android.R
import earth.exponential.android.data.Site
import earth.exponential.android.data.UploadEntity
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.reader.locationIdOrMain
import earth.exponential.android.ui.theme.Tokens
import java.io.File
import java.util.UUID

private data class PickedImage(val uri: Uri, val fileName: String, val mime: String, val name: String = "", val alt: String = "", val decorative: Boolean = false)

/** E4 Media: images from camera, library or files into a folder, alt text required unless decorative; a retry queue. */
@Composable
fun MediaScreen(model: AppModel, site: Site, nav: Nav) {
    val container = model.container
    val api = container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val picked = remember { mutableStateListOf<PickedImage>() }
    var folder by remember { mutableStateOf(container.sites.lastMediaFolder(site.id) ?: model.config.media.defaultParentLocationId) }
    var folderName by remember { mutableStateOf<String?>(null) }
    var choosing by remember { mutableStateOf(false) }
    var cameraUri by remember { mutableStateOf<Uri?>(null) }
    val uploads by remember(site.id) { container.db.uploads().observe(site.id) }.collectAsState(emptyList())
    val requireAlt = model.config.features.requireAltText

    fun add(uris: List<Uri>) {
        for (uri in uris) {
            val resolver = context.contentResolver
            val name = resolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
                ?: "image-${UUID.randomUUID().toString().take(8)}.jpg"
            runCatching { resolver.takePersistableUriPermission(uri, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION) }
            picked += PickedImage(uri, name, resolver.getType(uri) ?: "image/jpeg", name.substringBeforeLast('.'))
        }
    }
    val library = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) { add(it) }
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { add(it) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok -> if (ok) cameraUri?.let { add(listOf(it)) } }
    androidx.compose.runtime.LaunchedEffect(folder) { folderName = folder?.let { runCatching { api.location(it).name }.getOrNull() } }

    LazyColumn(Modifier.fillMaxSize().testTag("screen_media"), contentPadding = androidx.compose.foundation.layout.PaddingValues(Tokens.spaceLg)) {
        item {
            Text(stringResource(R.string.mediaTitle), style = androidx.compose.material3.MaterialTheme.typography.headlineSmall)
            Row(Modifier.padding(vertical = Tokens.spaceSm), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                OutlinedButton(onClick = { library.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                    ExpIcon(ExpIcons.image, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorPickImage))
                }
                OutlinedButton(onClick = {
                    val file = File(File(context.cacheDir, "camera").apply { mkdirs() }, "photo-${UUID.randomUUID()}.jpg")
                    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
                    cameraUri = uri
                    camera.launch(uri)
                }) { ExpIcon(ExpIcons.camera, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorTakePhoto)) }
                OutlinedButton(onClick = { files.launch(arrayOf("image/*")) }) {
                    ExpIcon(ExpIcons.file, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorPickFile))
                }
            }
            ListRow(
                stringResource(R.string.mediaFolder) + ": " + (folderName ?: folder?.let { "#$it" } ?: "–"),
                leading = { ExpIcon(ExpIcons.folder, null) },
                trailing = { TextButton(onClick = { choosing = true }) { Text(stringResource(R.string.mediaChooseFolder)) } },
            )
        }
        items(picked.indices.toList(), key = { picked[it].uri.toString() }) { i ->
            val p = picked[i]
            Card(Modifier.fillMaxWidth().padding(vertical = Tokens.spaceSm)) {
                Column(Modifier.padding(Tokens.spaceMd), verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        AsyncImage(model = p.uri, contentDescription = null, modifier = Modifier.size(72.dp))
                        Spacer(Modifier.width(Tokens.spaceMd))
                        OutlinedTextField(p.name, { picked[i] = p.copy(name = it) }, label = { Text(stringResource(R.string.mediaName)) }, singleLine = true, modifier = Modifier.weight(1f))
                        TextButton(onClick = { picked.removeAt(i) }) { Text(stringResource(R.string.actionRemove)) }
                    }
                    OutlinedTextField(
                        p.alt, { picked[i] = p.copy(alt = it) }, label = { Text(stringResource(R.string.editorAltText)) }, enabled = !p.decorative,
                        isError = requireAlt && !p.decorative && p.alt.isBlank(), supportingText = { Text(stringResource(R.string.editorAltRequired)) },
                        modifier = Modifier.fillMaxWidth().testTag("media_alt_$i"),
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(p.decorative, { picked[i] = p.copy(decorative = it) })
                        Text(stringResource(R.string.editorDecorative))
                    }
                }
            }
        }
        if (picked.isNotEmpty()) item {
            val ready = folder != null && picked.all { !requireAlt || it.decorative || it.alt.isNotBlank() }
            Button(enabled = ready, onClick = {
                val target = folder ?: return@Button
                container.sites.setLastMediaFolder(site.id, target)
                for (p in picked) container.queueUpload(UploadEntity(
                    id = UUID.randomUUID().toString(), siteId = site.id, uri = p.uri.toString(), fileName = p.fileName, mimeType = p.mime,
                    name = p.name.ifBlank { p.fileName }, alt = if (p.decorative) "" else p.alt, parentLocationId = target,
                    language = caps?.languages?.firstOrNull(), state = "queued", attempts = 0, nextAttemptAt = 0, error = null,
                ))
                picked.clear()
            }, modifier = Modifier.testTag("media_upload")) { ExpIcon(ExpIcons.upload, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.mediaUpload)) }
        }
        if (uploads.isNotEmpty()) item { SectionHeader(stringResource(R.string.mediaQueue)) }
        items(uploads, key = { it.id }) { u ->
            ListRow(
                u.name,
                subtitle = stringResource(when (u.state) { "done" -> R.string.mediaUploaded; "failed" -> R.string.mediaFailed; "sending" -> R.string.mediaSending; else -> R.string.mediaQueued }),
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                leading = { if (u.state == "sending") CircularProgressIndicator(Modifier.size(24.dp)) else ExpIcon(if (u.state == "done") ExpIcons.success else if (u.state == "failed") ExpIcons.error else ExpIcons.clock, null) },
                trailing = {
                    when (u.state) {
                        "failed" -> TextButton(onClick = { container.retryUpload(u) }) { Text(stringResource(R.string.actionRetry)) }
                        "done" -> TextButton(onClick = { container.scope.launchCatching { container.db.uploads().remove(u.id) } }) { Text(stringResource(R.string.actionRemove)) }
                        else -> {}
                    }
                },
            )
        }
    }
    if (choosing) ContentPickerDialog(api, caps?.rootNodeId, stringResource(R.string.mediaChooseFolder), allowPickHere = true,
        onPick = { c -> choosing = false; folder = c.locationIdOrMain; folderName = c.name }, onDismiss = { choosing = false })
}
