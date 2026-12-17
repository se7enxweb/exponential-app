// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import android.content.Intent
import android.net.Uri
import android.widget.MediaController
import android.widget.VideoView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Card
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import coil3.compose.AsyncImage
import earth.exponential.android.R
import earth.exponential.android.core.FieldCodec
import earth.exponential.android.core.RichText
import earth.exponential.android.core.arr
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.str
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.formatBytes
import earth.exponential.android.ui.formatDate
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.openUrl
import earth.exponential.android.ui.theme.ReadingStyle
import earth.exponential.android.ui.theme.Tokens
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** An image of a content, with the URL of an alias. */
data class ImageItem(val url: String, val alt: String?, val width: Int?, val height: Int?, val variations: Map<String, String>) {
    fun url(alias: String?): String = alias?.let { variations[it] } ?: url
}

/** A related content (relation fields, embedded objects). */
data class RefItem(val id: Int, val name: String, val classIdentifier: String, val mainLocationId: Int?, val url: String?)

/** What a field value is, read by its shape (gap G14: works without the class contract). */
sealed class FieldShape {
    data class Text(val text: String) : FieldShape()
    data class Rich(val blocks: List<RichText.Block>) : FieldShape()
    data class Image(val image: ImageItem) : FieldShape()
    data class File(val name: String, val url: String, val mimeType: String?, val size: Long?) : FieldShape()
    data class Relations(val refs: List<RefItem>) : FieldShape()
    data class Link(val url: String, val label: String?) : FieldShape()
    data class Bool(val value: Boolean) : FieldShape()
    data class Date(val text: String) : FieldShape()
    data class Tags(val words: List<String>) : FieldShape()
    data class Map(val latitude: Double, val longitude: Double, val address: String?) : FieldShape()
    data class Authors(val names: List<String>) : FieldShape()
}

object FieldShapes {
    fun image(v: JsonElement?): ImageItem? {
        if (v !is JsonObject || !(v.containsKey("variations") || (v.containsKey("mimeType") && v.containsKey("width")))) return null
        val url = v["url"].str ?: return null
        val variations = v["variations"].arr.mapNotNull { x -> x["alias"].str?.let { a -> x["url"].str?.let { a to it } } }.toMap()
        return ImageItem(url, v["alt"].str, v["width"].int, v["height"].int, variations)
    }

    fun ref(v: JsonElement?): RefItem? {
        val id = v["id"].int ?: return null
        val name = v["name"].str ?: return null
        val cls = v["classIdentifier"].str ?: return null
        return RefItem(id, name, cls, v["mainLocationId"].int, v["url"].str)
    }

    fun shape(v: JsonElement?, datatype: String? = null): FieldShape? {
        if (v == null || v is JsonNull) return null
        if (datatype != null && datatype in FieldCodec.hiddenDatatypes) return null
        when (v) {
            is JsonPrimitive -> {
                if (v.isString) {
                    val s = v.content.trim()
                    if (s.isEmpty()) return null
                    if (datatype == "eztags" || (datatype == null && s.contains("|#"))) {
                        val words = FieldCodec.tagKeywords(s)
                        // gap G11: a raw eztags value that is not a tag list is hidden
                        return if (words.isNotEmpty()) FieldShape.Tags(words) else null
                    }
                    if (datatype == "ezkeyword") return FieldShape.Tags(FieldCodec.parseKeywords(s))
                    if (datatype == "ezxmltext" || datatype == "ezrichtext" || (datatype == null && earth.exponential.android.core.RichTextMarkup.looksLikeHtml(s))) {
                        val blocks = RichText.parse(s)
                        return if (blocks.isEmpty()) null else FieldShape.Rich(blocks)
                    }
                    if (datatype == "ezdate" || datatype == "ezdatetime" || (datatype == null && Regex("^\\d{4}-\\d{2}-\\d{2}T").containsMatchIn(s))) {
                        return FieldShape.Date(formatDate(s) ?: s)
                    }
                    if (datatype == null && (s.startsWith("https://") || s.startsWith("http://")) && !s.contains(' ')) return FieldShape.Link(s, null)
                    return FieldShape.Text(s)
                }
                v.bool?.let { if (v.content == "true" || v.content == "false") return FieldShape.Bool(it) }
                return FieldShape.Text(v.content)
            }
            is JsonArray -> {
                if (v.isEmpty()) return null
                val refs = v.mapNotNull { ref(it) }
                if (refs.size == v.size) return FieldShape.Relations(refs)
                if (v.all { it is JsonObject && it.containsKey("name") && it.containsKey("email") }) return FieldShape.Authors(v.mapNotNull { it["name"].str })
                val words = v.mapNotNull { it.str ?: it["name"].str ?: it["keyword"].str ?: it["text"].str ?: it["value"].str }
                return if (words.isNotEmpty()) FieldShape.Tags(words) else null
            }
            is JsonObject -> {
                if (v.containsKey("html") || v.containsKey("xml")) {
                    val blocks = RichText.parse(v["html"].str)
                    if (blocks.isNotEmpty()) return FieldShape.Rich(blocks)
                    val text = v["text"].str?.trim().orEmpty()
                    return if (text.isEmpty()) null else FieldShape.Text(text)
                }
                image(v)?.let { return FieldShape.Image(it) }
                ref(v)?.let { return FieldShape.Relations(listOf(it)) }
                if (v.containsKey("fileName") && v["url"].str != null) {
                    return FieldShape.File(v["fileName"].str ?: "", v["url"].str!!, v["mimeType"].str, v["size"].str?.toLongOrNull())
                }
                val lat = v["latitude"].str?.toDoubleOrNull()
                val lon = v["longitude"].str?.toDoubleOrNull()
                if (lat != null && lon != null) return FieldShape.Map(lat, lon, v["address"].str)
                v["url"].str?.let { if (it.isNotBlank()) return FieldShape.Link(it, v["text"].str) }
                v["keywords"].arr.mapNotNull { it.str }.takeIf { it.isNotEmpty() }?.let { return FieldShape.Tags(it) }
                return null
            }
        }
        return null
    }

    fun humanize(identifier: String): String =
        identifier.replace('_', ' ').replace('-', ' ').replaceFirstChar { it.uppercase() }
}

/** The runs of rich text as an AnnotatedString with link annotations (spec 10). */
@Composable
fun runsToAnnotated(runs: List<RichText.Run>, onLink: (String) -> Unit): AnnotatedString {
    val linkColor = MaterialTheme.colorScheme.primary
    return buildAnnotatedString {
        for (r in runs) {
            val style = SpanStyle(
                fontWeight = if (r.bold) FontWeight.Bold else null,
                fontStyle = if (r.italic) FontStyle.Italic else null,
                textDecoration = when {
                    r.underline && r.strike -> TextDecoration.combine(listOf(TextDecoration.Underline, TextDecoration.LineThrough))
                    r.underline -> TextDecoration.Underline
                    r.strike -> TextDecoration.LineThrough
                    else -> null
                },
                fontFamily = if (r.code) FontFamily.Monospace else null,
            )
            if (r.href != null) {
                val href = r.href
                withLink(LinkAnnotation.Clickable(href, TextLinkStyles(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline))) { onLink(href) }) {
                    withStyle(style) { append(r.text) }
                }
            } else withStyle(style) { append(r.text) }
        }
    }
}

/** The native rich text renderer (spec 10). */
@Composable
fun RichTextView(blocks: List<RichText.Block>, onLink: (String) -> Unit, onImage: (String) -> Unit = {}) {
    Column(verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
        for (block in blocks) {
            when (block) {
                is RichText.Block.Paragraph -> Text(runsToAnnotated(block.runs, onLink), style = ReadingStyle.copy(color = MaterialTheme.colorScheme.onSurface))
                is RichText.Block.Heading -> Text(
                    runsToAnnotated(block.runs, onLink),
                    style = when (block.level) { 1 -> MaterialTheme.typography.headlineMedium; 2 -> MaterialTheme.typography.titleLarge; 3 -> MaterialTheme.typography.headlineSmall; else -> MaterialTheme.typography.titleMedium },
                    modifier = Modifier.semantics { heading() },
                )
                is RichText.Block.Quote -> Row(Modifier.fillMaxWidth()) {
                    Box(Modifier.width(4.dp).heightIn(min = 24.dp).background(MaterialTheme.colorScheme.primary))
                    Spacer(Modifier.width(Tokens.spaceMd))
                    Text(runsToAnnotated(block.runs, onLink), style = ReadingStyle.copy(fontStyle = FontStyle.Italic, color = MaterialTheme.colorScheme.onSurface))
                }
                is RichText.Block.ListBlock -> Column(verticalArrangement = Arrangement.spacedBy(Tokens.spaceXs)) {
                    block.items.forEachIndexed { i, item ->
                        Row {
                            Text(if (block.ordered) "${i + 1}." else "•", style = ReadingStyle.copy(color = MaterialTheme.colorScheme.onSurface), modifier = Modifier.widthIn(min = 28.dp))
                            Text(runsToAnnotated(item, onLink), style = ReadingStyle.copy(color = MaterialTheme.colorScheme.onSurface))
                        }
                    }
                }
                is RichText.Block.Code -> Surface(color = MaterialTheme.colorScheme.surfaceContainerHigh, shape = RoundedCornerShape(Tokens.radiusSm)) {
                    Text(block.text, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.horizontalScroll(rememberScrollState()).padding(Tokens.spaceMd))
                }
                is RichText.Block.Table -> Box(Modifier.horizontalScroll(rememberScrollState())) {
                    Column(Modifier.border(1.dp, MaterialTheme.colorScheme.outline)) {
                        block.rows.forEachIndexed { ri, row ->
                            Row {
                                row.forEach { cell ->
                                    Text(
                                        runsToAnnotated(cell, onLink),
                                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = if (ri == 0 && block.headerRow) FontWeight.Bold else null),
                                        modifier = Modifier.widthIn(min = 96.dp, max = 280.dp).border(0.5.dp, MaterialTheme.colorScheme.outlineVariant).padding(Tokens.spaceSm),
                                    )
                                }
                            }
                        }
                    }
                }
                is RichText.Block.Image -> Column {
                    AsyncImage(
                        model = block.src, contentDescription = block.alt?.takeIf { it.isNotBlank() },
                        contentScale = ContentScale.FillWidth,
                        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(Tokens.radiusMd)).clickable { onImage(block.src) },
                    )
                    block.caption?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = LocalExpColors.current.textSecondary) }
                }
                RichText.Block.Rule -> HorizontalDivider()
            }
        }
    }
}


/** One field through its renderer (spec R3). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun FieldView(
    label: String,
    shape: FieldShape,
    onLink: (String) -> Unit,
    onOpenRef: (RefItem) -> Unit,
    onImage: (ImageItem) -> Unit,
    onTag: (String) -> Unit,
    imageAlias: String,
) {
    val context = LocalContext.current
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Tokens.spaceXs)) {
        if (shape !is FieldShape.Rich && shape !is FieldShape.Image) {
            Text(label, style = MaterialTheme.typography.labelLarge, color = LocalExpColors.current.textSecondary)
        }
        when (shape) {
            is FieldShape.Text -> Text(shape.text, style = ReadingStyle.copy(color = MaterialTheme.colorScheme.onSurface))
            is FieldShape.Rich -> RichTextView(shape.blocks, onLink)
            is FieldShape.Image -> Column {
                AsyncImage(
                    model = shape.image.url(imageAlias), contentDescription = shape.image.alt?.takeIf { it.isNotBlank() },
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxWidth()
                        .let { m -> if ((shape.image.width ?: 0) > 0 && (shape.image.height ?: 0) > 0) m.aspectRatio(shape.image.width!!.toFloat() / shape.image.height!!) else m.heightIn(min = 160.dp) }
                        .clip(RoundedCornerShape(Tokens.radiusMd))
                        .clickable(onClickLabel = stringResource(R.string.a11yZoomImage)) { onImage(shape.image) },
                )
            }
            is FieldShape.File -> {
                if (shape.mimeType?.startsWith("video/") == true || shape.mimeType?.startsWith("audio/") == true) MediaPlayer(shape.url)
                TextButton(onClick = { openUrl(context, shape.url, external = true) }) {
                    ExpIcon(ExpIcons.download, null)
                    Spacer(Modifier.width(Tokens.spaceSm))
                    Text(stringResource(R.string.contentOpenFile) + " · " + shape.name + (shape.size?.let { " · " + formatBytes(it) } ?: ""))
                }
            }
            is FieldShape.Relations -> Column(verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                shape.refs.forEach { r ->
                    Card(onClick = { onOpenRef(r) }, modifier = Modifier.fillMaxWidth()) {
                        Row(Modifier.padding(Tokens.spaceMd).heightIn(min = Tokens.touchTargetMin), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(r.name, style = MaterialTheme.typography.bodyLarge)
                                Text(r.classIdentifier, style = MaterialTheme.typography.bodySmall, color = LocalExpColors.current.textSecondary)
                            }
                            ExpIcon(ExpIcons.chevron, null, mirror = true)
                        }
                    }
                }
            }
            is FieldShape.Link -> TextButton(onClick = { onLink(shape.url) }) { Text(shape.label?.takeIf { it.isNotBlank() } ?: shape.url) }
            is FieldShape.Bool -> Row(verticalAlignment = Alignment.CenterVertically) {
                ExpIcon(if (shape.value) ExpIcons.success else ExpIcons.close, null)
                Spacer(Modifier.width(Tokens.spaceSm))
                Text(stringResource(if (shape.value) R.string.valueYes else R.string.valueNo))
            }
            is FieldShape.Date -> Text(shape.text, style = MaterialTheme.typography.bodyLarge)
            is FieldShape.Tags -> FlowRow(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                shape.words.forEach { w -> AssistChip(onClick = { onTag(w) }, label = { Text(w) }, leadingIcon = { ExpIcon(ExpIcons.tag, null) }) }
            }
            is FieldShape.Map -> Column {
                shape.address?.takeIf { it.isNotBlank() }?.let { Text(it, style = MaterialTheme.typography.bodyLarge) }
                Text("%.5f, %.5f".format(shape.latitude, shape.longitude), style = MaterialTheme.typography.bodySmall)
                TextButton(onClick = {
                    val uri = Uri.parse("geo:${shape.latitude},${shape.longitude}?q=${shape.latitude},${shape.longitude}(${Uri.encode(shape.address ?: label)})")
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, uri)) }
                        .onFailure { openUrl(context, "https://www.openstreetmap.org/?mlat=${shape.latitude}&mlon=${shape.longitude}#map=16/${shape.latitude}/${shape.longitude}") }
                }) {
                    ExpIcon(ExpIcons.map, null); Spacer(Modifier.width(Tokens.spaceSm)); Text(stringResource(R.string.contentOpenInMaps))
                }
            }
            is FieldShape.Authors -> Text(shape.names.joinToString(", "), style = MaterialTheme.typography.bodyLarge)
        }
    }
}

/** Inline media player (spec R3: media), the platform's VideoView with its controls. */
@Composable
fun MediaPlayer(url: String) {
    val label = stringResource(R.string.a11yMediaPlayer)
    AndroidView(
        factory = { ctx ->
            VideoView(ctx).apply {
                val controller = MediaController(ctx)
                controller.setAnchorView(this)
                setMediaController(controller)
                setVideoURI(Uri.parse(url))
                contentDescription = label
                setOnPreparedListener { it.isLooping = false; seekTo(1) }
            }
        },
        modifier = Modifier.fillMaxWidth().aspectRatio(16f / 9f).semantics { contentDescription = label },
    )
}

/** Full-screen gallery of all images of a content: swipe, pinch to zoom (spec R3). */
@Composable
fun ImageGallery(images: List<ImageItem>, start: Int, onDismiss: () -> Unit) {
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        val pager = rememberPagerState(initialPage = start.coerceIn(0, (images.size - 1).coerceAtLeast(0))) { images.size }
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            HorizontalPager(pager, Modifier.fillMaxSize()) { page ->
                var scale by remember { mutableFloatStateOf(1f) }
                var offset by remember { mutableStateOf(Offset.Zero) }
                val img = images[page]
                AsyncImage(
                    model = img.url, contentDescription = img.alt?.takeIf { it.isNotBlank() }, contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize()
                        .pointerInput(Unit) {
                            detectTransformGestures { _, pan, zoom, _ ->
                                scale = (scale * zoom).coerceIn(1f, 5f)
                                offset = if (scale > 1f) offset + pan else Offset.Zero
                            }
                        }
                        .graphicsLayer { scaleX = scale; scaleY = scale; translationX = offset.x; translationY = offset.y },
                )
            }
            Row(Modifier.fillMaxWidth().padding(Tokens.spaceSm), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onDismiss) { androidx.compose.material3.Icon(ExpIcons.close, stringResource(R.string.actionClose), tint = Color.White) }
                Spacer(Modifier.weight(1f))
                Text(stringResource(R.string.contentImageCount, (pager.currentPage + 1).toString(), images.size.toString()), color = Color.White,
                    modifier = Modifier.padding(end = Tokens.spaceLg))
            }
        }
    }
}
