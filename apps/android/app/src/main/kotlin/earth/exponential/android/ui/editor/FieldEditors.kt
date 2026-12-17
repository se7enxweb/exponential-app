// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.IconButton
import androidx.compose.material3.InputChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import coil3.compose.AsyncImage
import earth.exponential.android.R
import earth.exponential.android.core.EditorKind
import earth.exponential.android.core.FieldCodec
import earth.exponential.android.core.RichText
import earth.exponential.android.core.RichTextMarkup
import earth.exponential.android.data.SiteApi
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.openUrl
import earth.exponential.android.ui.reader.RichTextView
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale
import java.util.UUID

/** A field of the form (spec E3): the class field and its value in the datatype's string format. */
data class FormField(
    val identifier: String,
    val name: String,
    val datatype: String,
    val required: Boolean,
    val description: String?,
    val options: List<String>,
    val category: String? = null,
) {
    val kind: EditorKind get() = FieldCodec.kind(datatype)
}

/** The value of a field: [value] in the string format; uploads keep the picked file until they are sent. */
data class FieldValue(
    val value: String = "",
    val uploadUri: String? = null,
    val uploadName: String? = null,
    val uploadMime: String? = null,
    val decorative: Boolean = false,
    val previewUrl: String? = null,
)

/** One field editor per datatype (spec 9); the Generic editor for anything else. */
@Composable
fun FieldEditor(
    field: FormField,
    value: FieldValue,
    errorMessage: String?,
    readOnly: Boolean,
    api: SiteApi,
    editUrl: String?,
    requireAlt: Boolean,
    onChange: (FieldValue) -> Unit,
) {
    val label = field.name + if (field.required) " *" else ""
    val requiredText = stringResource(R.string.editorRequired)
    Column(
        Modifier.fillMaxWidth().padding(vertical = Tokens.spaceSm).testTag("field_${field.identifier}")
            .semantics { if (errorMessage != null) error(errorMessage) },
        verticalArrangement = Arrangement.spacedBy(Tokens.spaceXs),
    ) {
        val supporting: @Composable (() -> Unit)? = when {
            errorMessage != null -> ({ Text(errorMessage, color = MaterialTheme.colorScheme.error) })
            !field.description.isNullOrBlank() -> ({ Text(field.description) })
            field.required -> ({ Text(requiredText) })
            else -> null
        }
        when (field.kind) {
            EditorKind.Text, EditorKind.Email, EditorKind.Isbn -> OutlinedTextField(
                value.value, { onChange(value.copy(value = it)) }, label = { Text(label) }, supportingText = supporting,
                singleLine = true, readOnly = readOnly, isError = errorMessage != null ||
                    (field.kind == EditorKind.Email && !FieldCodec.isValidEmail(value.value)) ||
                    (field.kind == EditorKind.Isbn && !FieldCodec.isValidIsbn(value.value)),
                keyboardOptions = KeyboardOptions(keyboardType = if (field.kind == EditorKind.Email) KeyboardType.Email else KeyboardType.Text),
                modifier = Modifier.fillMaxWidth(),
            )
            EditorKind.TextArea -> OutlinedTextField(
                value.value, { onChange(value.copy(value = it)) }, label = { Text(label) }, supportingText = supporting,
                readOnly = readOnly, isError = errorMessage != null, minLines = 4, modifier = Modifier.fillMaxWidth(),
            )
            EditorKind.RichText -> RichTextEditor(label, value.value, readOnly, supporting, errorMessage != null) { onChange(value.copy(value = it)) }
            EditorKind.Integer -> OutlinedTextField(
                value.value, { onChange(value.copy(value = it.filter { c -> c.isDigit() || c == '-' })) }, label = { Text(label) }, supportingText = supporting,
                singleLine = true, readOnly = readOnly, isError = errorMessage != null || FieldCodec.integer(value.value) == null,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth(),
            )
            EditorKind.Decimal -> OutlinedTextField(
                value.value, { onChange(value.copy(value = it)) }, label = { Text(label) }, supportingText = supporting,
                singleLine = true, readOnly = readOnly, isError = errorMessage != null || FieldCodec.decimal(value.value, Locale.getDefault()) == null,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.fillMaxWidth(),
            )
            EditorKind.Boolean -> Row(Modifier.fillMaxWidth().heightIn(min = Tokens.touchTargetMin), verticalAlignment = Alignment.CenterVertically) {
                Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                Switch(value.value == "1", { onChange(value.copy(value = FieldCodec.boolean(it))) }, enabled = !readOnly,
                    modifier = Modifier.semantics { contentDescription = label })
            }
            EditorKind.Date -> DateField(label, FieldCodec.parseTimestampDate(value.value), readOnly) { d ->
                onChange(value.copy(value = d?.let { FieldCodec.date(it) } ?: ""))
            }
            EditorKind.DateTime -> DateTimeField(label, FieldCodec.parseTimestampDateTime(value.value, ZoneId.systemDefault()), readOnly) { dt ->
                onChange(value.copy(value = dt?.let { FieldCodec.dateTime(it, ZoneId.systemDefault()) } ?: ""))
            }
            EditorKind.Time -> TimeField(label, FieldCodec.parseTime(value.value), readOnly) { t -> onChange(value.copy(value = t?.let { FieldCodec.time(it) } ?: "")) }
            EditorKind.Url -> {
                val (url, text) = FieldCodec.parseUrl(value.value)
                OutlinedTextField(url, { onChange(value.copy(value = FieldCodec.url(it, text))) }, label = { Text(label) }, singleLine = true, readOnly = readOnly,
                    isError = errorMessage != null || !FieldCodec.isValidUrl(url), supportingText = supporting,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri), modifier = Modifier.fillMaxWidth())
                OutlinedTextField(text, { onChange(value.copy(value = FieldCodec.url(url, it))) }, label = { Text(stringResource(R.string.editorLinkLabel)) },
                    singleLine = true, readOnly = readOnly, modifier = Modifier.fillMaxWidth())
            }
            EditorKind.Image, EditorKind.File, EditorKind.Media -> UploadField(label, field.kind, value, readOnly, requireAlt, supporting, onChange)
            EditorKind.Selection -> SelectionField(label, field.options, FieldCodec.parseSelection(value.value), readOnly) { onChange(value.copy(value = FieldCodec.selection(it))) }
            EditorKind.Relation, EditorKind.RelationList -> RelationField(label, field.kind == EditorKind.RelationList, FieldCodec.parseRelationList(value.value), readOnly, api) {
                onChange(value.copy(value = if (field.kind == EditorKind.Relation) it.firstOrNull()?.toString() ?: "" else FieldCodec.relationList(it)))
            }
            EditorKind.Keywords -> ChipInput(label, FieldCodec.parseKeywords(value.value), readOnly) { onChange(value.copy(value = FieldCodec.keywords(it))) }
            EditorKind.Country -> CountryField(label, FieldCodec.parseCountries(value.value), readOnly) { onChange(value.copy(value = FieldCodec.countries(it))) }
            EditorKind.Authors -> AuthorsField(label, FieldCodec.parseAuthors(value.value), readOnly) { onChange(value.copy(value = FieldCodec.authors(it))) }
            EditorKind.MapLocation -> MapField(label, FieldCodec.parseMapLocation(value.value), readOnly) { onChange(value.copy(value = it)) }
            EditorKind.Price -> PriceField(label, value.value, readOnly) { onChange(value.copy(value = it)) }
            EditorKind.Matrix -> MatrixField(label, FieldCodec.parseMatrix(value.value), readOnly) { onChange(value.copy(value = FieldCodec.matrix(it))) }
            EditorKind.Tags, EditorKind.Generic -> GenericField(label, value.value, editUrl)
        }
    }
}

/** spec 9 rich text: paragraphs, H2–H4, bold, italic, link, lists, quote; written as HTML. */
@Composable
private fun RichTextEditor(label: String, markup: String, readOnly: Boolean, supporting: (@Composable () -> Unit)?, isError: Boolean, onChange: (String) -> Unit) {
    var tfv by remember { mutableStateOf(TextFieldValue(markup, TextRange(markup.length))) }
    if (tfv.text != markup) tfv = TextFieldValue(markup, TextRange(markup.length.coerceAtMost(tfv.selection.end)))
    var preview by remember { mutableStateOf(false) }
    fun wrap(before: String, after: String = before) {
        val s = tfv.selection
        val t = tfv.text
        val next = t.substring(0, s.min) + before + t.substring(s.min, s.max) + after + t.substring(s.max)
        tfv = TextFieldValue(next, TextRange(s.max + before.length + after.length))
        onChange(next)
    }
    fun linePrefix(prefix: String) {
        val t = tfv.text
        val start = t.lastIndexOf('\n', (tfv.selection.min - 1).coerceAtLeast(0)).let { if (it < 0 || tfv.selection.min == 0) 0 else it + 1 }
        val next = t.substring(0, start) + prefix + t.substring(start)
        tfv = TextFieldValue(next, TextRange(tfv.selection.max + prefix.length))
        onChange(next)
    }
    Text(label, style = MaterialTheme.typography.labelLarge, modifier = Modifier.semantics { heading() })
    if (!readOnly) Row(Modifier.horizontalScroll(rememberScrollState())) {
        IconButton(onClick = { wrap("**") }) { ExpIcon(ExpIcons.bold, stringResource(R.string.editorRichBold)) }
        IconButton(onClick = { wrap("*") }) { ExpIcon(ExpIcons.italic, stringResource(R.string.editorRichItalic)) }
        IconButton(onClick = { linePrefix("## ") }) { ExpIcon(ExpIcons.heading, stringResource(R.string.editorRichHeading)) }
        IconButton(onClick = { linePrefix("- ") }) { ExpIcon(ExpIcons.listBulleted, stringResource(R.string.editorRichList)) }
        IconButton(onClick = { linePrefix("1. ") }) { ExpIcon(ExpIcons.listNumbered, stringResource(R.string.editorRichNumbered)) }
        IconButton(onClick = { linePrefix("> ") }) { ExpIcon(ExpIcons.quote, stringResource(R.string.editorRichQuote)) }
        IconButton(onClick = { wrap("[", "](https://)") }) { ExpIcon(ExpIcons.link, stringResource(R.string.editorRichLink)) }
        IconButton(onClick = { preview = !preview }) { ExpIcon(ExpIcons.preview, stringResource(R.string.editorPreview)) }
    }
    val help: @Composable () -> Unit = { Text(stringResource(R.string.editorRichHelp)) }
    if (preview) {
        RichTextView(RichText.parse(RichTextMarkup.toHtml(tfv.text)), onLink = {})
    } else {
        OutlinedTextField(
            tfv, { tfv = it; onChange(it.text) }, readOnly = readOnly, minLines = 6, isError = isError,
            supportingText = supporting ?: help,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DateField(label: String, date: LocalDate?, readOnly: Boolean, onChange: (LocalDate?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    PickerRow(label, date?.let { java.text.DateFormat.getDateInstance(java.text.DateFormat.MEDIUM).format(java.util.Date.from(it.atStartOfDay(ZoneOffset.UTC).toInstant())) },
        ExpIcons.calendar, readOnly, onOpen = { open = true }, onClear = { onChange(null) })
    if (open) {
        val state = rememberDatePickerState(initialSelectedDateMillis = date?.atStartOfDay(ZoneOffset.UTC)?.toInstant()?.toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { open = false },
            confirmButton = { TextButton(onClick = {
                open = false
                state.selectedDateMillis?.let { onChange(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()) }
            }) { Text(stringResource(R.string.actionOk)) } },
            dismissButton = { TextButton(onClick = { open = false }) { Text(stringResource(R.string.actionCancel)) } },
        ) { DatePicker(state) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimeField(label: String, time: LocalTime?, readOnly: Boolean, onChange: (LocalTime?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    PickerRow(label, time?.let { FieldCodec.time(it) }, ExpIcons.clock, readOnly, onOpen = { open = true }, onClear = { onChange(null) })
    if (open) {
        val state = rememberTimePickerState(time?.hour ?: 12, time?.minute ?: 0)
        AlertDialog(
            onDismissRequest = { open = false },
            confirmButton = { TextButton(onClick = { open = false; onChange(LocalTime.of(state.hour, state.minute)) }) { Text(stringResource(R.string.actionOk)) } },
            dismissButton = { TextButton(onClick = { open = false }) { Text(stringResource(R.string.actionCancel)) } },
            text = { TimePicker(state) },
        )
    }
}

/** ezdatetime: date and time in the device time zone, which is shown (spec 9). */
@Composable
private fun DateTimeField(label: String, value: LocalDateTime?, readOnly: Boolean, onChange: (LocalDateTime?) -> Unit) {
    Column {
        DateField(label, value?.toLocalDate(), readOnly) { d -> onChange(d?.let { LocalDateTime.of(it, value?.toLocalTime() ?: LocalTime.NOON) }) }
        TimeField(ZoneId.systemDefault().id, value?.toLocalTime(), readOnly) { t ->
            onChange(t?.let { LocalDateTime.of(value?.toLocalDate() ?: LocalDate.now(), it) } ?: value?.toLocalDate()?.atStartOfDay())
        }
    }
}

@Composable
private fun PickerRow(label: String, text: String?, icon: androidx.compose.ui.graphics.vector.ImageVector, readOnly: Boolean, onOpen: () -> Unit, onClear: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = Tokens.touchTargetMin), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(label, style = MaterialTheme.typography.labelLarge)
            Text(text ?: "–", style = MaterialTheme.typography.bodyLarge)
        }
        if (!readOnly) {
            IconButton(onClick = onOpen) { ExpIcon(icon, label) }
            if (text != null) IconButton(onClick = onClear) { ExpIcon(ExpIcons.close, stringResource(R.string.actionClear)) }
        }
    }
}

/** ezimage, ezbinaryfile, ezmedia: camera, library or files; alt text required for images unless decorative (spec 12). */
@Composable
private fun UploadField(label: String, kind: EditorKind, value: FieldValue, readOnly: Boolean, requireAlt: Boolean, supporting: (@Composable () -> Unit)?, onChange: (FieldValue) -> Unit) {
    val context = LocalContext.current
    var cameraUri by remember { mutableStateOf<Uri?>(null) }
    fun picked(uri: Uri?) {
        if (uri == null) return
        val resolver = context.contentResolver
        val mime = resolver.getType(uri) ?: if (kind == EditorKind.Image) "image/jpeg" else "application/octet-stream"
        val name = resolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        } ?: ("upload-" + UUID.randomUUID().toString().take(8))
        runCatching { resolver.takePersistableUriPermission(uri, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        onChange(value.copy(uploadUri = uri.toString(), uploadName = name, uploadMime = mime))
    }
    val openDoc = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { picked(it) }
    val photo = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { picked(it) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok -> if (ok) picked(cameraUri) }
    Text(label, style = MaterialTheme.typography.labelLarge)
    val shown = value.uploadUri ?: value.previewUrl
    if (kind == EditorKind.Image && shown != null) {
        AsyncImage(model = shown, contentDescription = value.value.ifBlank { null }, modifier = Modifier.widthIn(max = 320.dp).heightIn(max = 240.dp))
    } else if (value.uploadName != null) {
        Text(value.uploadName, style = MaterialTheme.typography.bodyMedium)
    }
    if (!readOnly) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        if (kind == EditorKind.Image) {
            OutlinedButton(onClick = { photo.launch(androidx.activity.result.PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                ExpIcon(ExpIcons.image, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorPickImage))
            }
            OutlinedButton(onClick = {
                val dir = File(context.cacheDir, "camera").apply { mkdirs() }
                val file = File(dir, "photo-${UUID.randomUUID()}.jpg")
                val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
                cameraUri = uri
                camera.launch(uri)
            }) { ExpIcon(ExpIcons.camera, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorTakePhoto)) }
        } else {
            OutlinedButton(onClick = { openDoc.launch(arrayOf(if (kind == EditorKind.Media) "*/*" else "*/*")) }) {
                ExpIcon(ExpIcons.file, null); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorPickFile))
            }
        }
        if (value.uploadUri != null) TextButton(onClick = { onChange(value.copy(uploadUri = null, uploadName = null, uploadMime = null)) }) {
            Text(stringResource(R.string.editorRemoveFile))
        }
    }
    if (kind == EditorKind.Image && value.uploadUri != null) {
        OutlinedTextField(
            value.value, { onChange(value.copy(value = it)) }, label = { Text(stringResource(R.string.editorAltText)) },
            enabled = !value.decorative, readOnly = readOnly,
            isError = requireAlt && !value.decorative && value.value.isBlank(),
            supportingText = { Text(stringResource(R.string.editorAltRequired)) },
            modifier = Modifier.fillMaxWidth().testTag("alt_text"),
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(value.decorative, { onChange(value.copy(decorative = it)) }, enabled = !readOnly)
            Text(stringResource(R.string.editorDecorative))
        }
    }
    supporting?.invoke()
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SelectionField(label: String, options: List<String>, selected: List<String>, readOnly: Boolean, onChange: (List<String>) -> Unit) {
    Text(label, style = MaterialTheme.typography.labelLarge)
    if (options.isEmpty()) {
        ChipInput(label, selected, readOnly, onChange)
        return
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        options.forEach { o ->
            FilterChip(selected = o in selected, enabled = !readOnly, onClick = {
                onChange(if (o in selected) selected - o else selected + o)
            }, label = { Text(o) })
        }
    }
}

/** ezkeyword: chips; Enter or comma adds one. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ChipInput(label: String, words: List<String>, readOnly: Boolean, onChange: (List<String>) -> Unit) {
    var input by remember { mutableStateOf("") }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        words.forEach { w ->
            InputChip(selected = false, onClick = { if (!readOnly) onChange(words - w) }, label = { Text(w) },
                trailingIcon = { if (!readOnly) ExpIcon(ExpIcons.close, stringResource(R.string.actionRemove) + " " + w) })
        }
    }
    if (!readOnly) OutlinedTextField(
        input, { t ->
            if (t.endsWith(",") || t.endsWith("\n")) {
                val w = t.trimEnd(',', '\n').trim()
                if (w.isNotEmpty() && w !in words) onChange(words + w)
                input = ""
            } else input = t
        },
        label = { Text(label) }, singleLine = true,
        trailingIcon = { IconButton(onClick = { val w = input.trim(); if (w.isNotEmpty() && w !in words) onChange(words + w); input = "" }) {
            ExpIcon(ExpIcons.create, stringResource(R.string.editorAddRow))
        } },
        modifier = Modifier.fillMaxWidth(),
    )
}

/** ezobjectrelation(list): content picker (tree and search); the list is reorderable. */
@Composable
private fun RelationField(label: String, multiple: Boolean, ids: List<Int>, readOnly: Boolean, api: SiteApi, onChange: (List<Int>) -> Unit) {
    var picking by remember { mutableStateOf(false) }
    val names = remember { mutableStateOf(mapOf<Int, String>()) }
    androidx.compose.runtime.LaunchedEffect(ids) {
        val missing = ids.filter { it !in names.value }
        for (id in missing) names.value = names.value + (id to (runCatching { api.content(id).name }.getOrNull() ?: "#$id"))
    }
    Text(label, style = MaterialTheme.typography.labelLarge)
    ids.forEachIndexed { i, id ->
        Row(Modifier.fillMaxWidth().heightIn(min = Tokens.touchTargetMin), verticalAlignment = Alignment.CenterVertically) {
            Text(names.value[id] ?: "#$id", Modifier.weight(1f))
            if (!readOnly) {
                if (multiple && i > 0) IconButton(onClick = { onChange(ids.toMutableList().apply { add(i - 1, removeAt(i)) }) }) { ExpIcon(ExpIcons.up, stringResource(R.string.a11yMoveUp)) }
                if (multiple && i < ids.size - 1) IconButton(onClick = { onChange(ids.toMutableList().apply { add(i + 1, removeAt(i)) }) }) { ExpIcon(ExpIcons.down, stringResource(R.string.a11yMoveDown)) }
                IconButton(onClick = { onChange(ids - id) }) { ExpIcon(ExpIcons.close, stringResource(R.string.actionRemove)) }
            }
        }
    }
    if (!readOnly && (multiple || ids.isEmpty())) OutlinedButton(onClick = { picking = true }) { Text(stringResource(R.string.editorPickContent)) }
    if (picking) ContentPickerDialog(api, null, stringResource(R.string.editorPickContent), allowPickHere = false,
        onPick = { c -> picking = false; names.value = names.value + (c.id to c.name); onChange(if (multiple) (ids + c.id).distinct() else listOf(c.id)) },
        onDismiss = { picking = false })
}

/** ezcountry: a searchable list of ISO countries. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun CountryField(label: String, codes: List<String>, readOnly: Boolean, onChange: (List<String>) -> Unit) {
    var query by remember { mutableStateOf("") }
    val all = remember { Locale.getISOCountries().map { it to Locale("", it).displayCountry }.sortedBy { it.second } }
    Text(label, style = MaterialTheme.typography.labelLarge)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        codes.forEach { c -> InputChip(selected = true, onClick = { if (!readOnly) onChange(codes - c) }, label = { Text(Locale("", c).displayCountry.ifBlank { c }) }) }
    }
    if (!readOnly) {
        OutlinedTextField(query, { query = it }, singleLine = true, label = { Text(stringResource(R.string.searchHint)) }, modifier = Modifier.fillMaxWidth())
        if (query.length >= 2) all.filter { it.second.contains(query, true) || it.first.equals(query, true) }.take(6).forEach { (code, name) ->
            TextButton(onClick = { if (code !in codes) onChange(codes + code); query = "" }) { Text("$name ($code)") }
        }
    }
}

/** ezauthor: rows of name and email. */
@Composable
private fun AuthorsField(label: String, authors: List<FieldCodec.Author>, readOnly: Boolean, onChange: (List<FieldCodec.Author>) -> Unit) {
    Text(label, style = MaterialTheme.typography.labelLarge)
    authors.forEachIndexed { i, a ->
        Row(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(a.name, { v -> onChange(authors.toMutableList().also { it[i] = a.copy(name = v) }) }, readOnly = readOnly,
                label = { Text(stringResource(R.string.mediaName)) }, singleLine = true, modifier = Modifier.weight(1f))
            OutlinedTextField(a.email, { v -> onChange(authors.toMutableList().also { it[i] = a.copy(email = v) }) }, readOnly = readOnly,
                label = { Text(stringResource(R.string.fieldEmail)) }, singleLine = true, isError = !FieldCodec.isValidEmail(a.email), modifier = Modifier.weight(1f))
            if (!readOnly) IconButton(onClick = { onChange(authors - a) }) { ExpIcon(ExpIcons.close, stringResource(R.string.actionRemove)) }
        }
    }
    if (!readOnly) TextButton(onClick = { onChange(authors + FieldCodec.Author("", "", (authors.maxOfOrNull { it.id } ?: -1) + 1)) }) { Text(stringResource(R.string.editorAddRow)) }
}

/** ezgmaplocation: latitude, longitude and address (a map pin needs a map SDK; "Open in maps" shows the point). */
@Composable
private fun MapField(label: String, point: FieldCodec.MapPoint, readOnly: Boolean, onChange: (String) -> Unit) {
    val context = LocalContext.current
    var lat by remember { mutableStateOf(point.latitude?.toString() ?: "") }
    var lon by remember { mutableStateOf(point.longitude?.toString() ?: "") }
    var address by remember { mutableStateOf(point.address) }
    fun emit() {
        val la = lat.toDoubleOrNull(); val lo = lon.toDoubleOrNull()
        onChange(if (la == null || lo == null) "" else FieldCodec.mapLocation(la, lo, address))
    }
    Text(label, style = MaterialTheme.typography.labelLarge)
    OutlinedTextField(address, { address = it; emit() }, readOnly = readOnly, label = { Text(stringResource(R.string.fieldAddress)) }, modifier = Modifier.fillMaxWidth())
    Row(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        OutlinedTextField(lat, { lat = it; emit() }, readOnly = readOnly, singleLine = true, label = { Text(stringResource(R.string.fieldLatitude)) },
            isError = lat.isNotEmpty() && lat.toDoubleOrNull()?.let { it in -90.0..90.0 } != true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
        OutlinedTextField(lon, { lon = it; emit() }, readOnly = readOnly, singleLine = true, label = { Text(stringResource(R.string.fieldLongitude)) },
            isError = lon.isNotEmpty() && lon.toDoubleOrNull()?.let { it in -180.0..180.0 } != true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
    }
    if (lat.toDoubleOrNull() != null && lon.toDoubleOrNull() != null) TextButton(onClick = {
        openUrl(context, "https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=16/$lat/$lon")
    }) { Text(stringResource(R.string.contentOpenInMaps)) }
}

/** ezprice: amount, VAT type id, VAT included. */
@Composable
private fun PriceField(label: String, value: String, readOnly: Boolean, onChange: (String) -> Unit) {
    val parts = value.split('|')
    var amount by remember { mutableStateOf(parts.getOrElse(0) { "" }) }
    var vat by remember { mutableStateOf(parts.getOrElse(1) { "1" }) }
    var included by remember { mutableStateOf(parts.getOrElse(2) { "1" } == "1") }
    fun emit() {
        val a = FieldCodec.decimal(amount, Locale.getDefault()) ?: return
        onChange(if (a.isEmpty()) "" else FieldCodec.price(a, vat.toIntOrNull() ?: 1, included))
    }
    Text(label, style = MaterialTheme.typography.labelLarge)
    Row(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm), verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(amount, { amount = it; emit() }, readOnly = readOnly, singleLine = true, label = { Text(stringResource(R.string.fieldAmount)) },
            isError = FieldCodec.decimal(amount, Locale.getDefault()) == null,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
        OutlinedTextField(vat, { vat = it.filter(Char::isDigit); emit() }, readOnly = readOnly, singleLine = true, label = { Text(stringResource(R.string.fieldVatType)) },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(0.6f))
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Switch(included, { included = it; emit() }, enabled = !readOnly)
        Spacer(Modifier.width(Tokens.spaceSm))
        Text(stringResource(R.string.fieldVatIncluded))
    }
}

/** ezmatrix: a grid of cells; rows can be added and removed. */
@Composable
private fun MatrixField(label: String, rows: List<List<String>>, readOnly: Boolean, onChange: (List<List<String>>) -> Unit) {
    val columns = rows.maxOfOrNull { it.size }?.coerceAtLeast(1) ?: 2
    Text(label, style = MaterialTheme.typography.labelLarge)
    Column(Modifier.horizontalScroll(rememberScrollState())) {
        rows.forEachIndexed { r, row ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                (0 until columns).forEach { c ->
                    OutlinedTextField(row.getOrElse(c) { "" }, { v ->
                        onChange(rows.mapIndexed { ri, rr -> if (ri == r) List(columns) { ci -> if (ci == c) v else rr.getOrElse(ci) { "" } } else rr })
                    }, readOnly = readOnly, singleLine = true, modifier = Modifier.width(140.dp))
                }
                if (!readOnly) IconButton(onClick = { onChange(rows.filterIndexed { i, _ -> i != r }) }) { ExpIcon(ExpIcons.close, stringResource(R.string.actionRemove)) }
            }
        }
    }
    if (!readOnly) TextButton(onClick = { onChange(rows + listOf(List(columns) { "" })) }) { Text(stringResource(R.string.editorAddRow)) }
}

/** Anything else: the stored text, read-only, and "Edit on the website" (spec 9, Generic). */
@Composable
private fun GenericField(label: String, value: String, editUrl: String?) {
    val context = LocalContext.current
    Text(label, style = MaterialTheme.typography.labelLarge)
    Text(value.ifBlank { "–" }, style = MaterialTheme.typography.bodyMedium, color = LocalExpColors.current.textSecondary)
    Text(stringResource(R.string.editorGenericField), style = MaterialTheme.typography.bodySmall)
    if (editUrl != null) TextButton(onClick = { openUrl(context, editUrl) }) {
        ExpIcon(ExpIcons.openExternal, null, mirror = true); Spacer(Modifier.width(Tokens.spaceXs)); Text(stringResource(R.string.editorEditOnWebsite))
    }
}
