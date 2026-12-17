// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import coil3.compose.AsyncImage
import earth.exponential.android.R
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Thumbnail
import earth.exponential.android.ui.formatDate
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import earth.exponential.client.models.Content

/** The first image of a content (hero, thumbnails). */
fun Content.firstImage(): ImageItem? = fields.values.firstNotNullOfOrNull { FieldShapes.image(it) }

fun Content.allImages(): List<ImageItem> = fields.values.mapNotNull { FieldShapes.image(it) }

val Content.locationIdOrMain: Int? get() = location?.id ?: mainLocationId

/** A card of R1: image, name, class name, published date. */
@Composable
fun ContentCard(item: Content, thumbAlias: String, imageAlias: String, onClick: () -> Unit) {
    val image = item.firstImage()
    val date = formatDate(item.published)
    Card(onClick = onClick, modifier = Modifier.fillMaxWidth()
        .semantics(mergeDescendants = true) { contentDescription = listOfNotNull(item.name, item.className, date).joinToString(", ") }) {
        Column {
            if (image != null) {
                AsyncImage(
                    model = image.url(imageAlias), contentDescription = null, contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxWidth().aspectRatio(16f / 9f).clearAndSetSemantics { },
                )
            }
            Column(Modifier.padding(Tokens.spaceLg), verticalArrangement = Arrangement.spacedBy(Tokens.spaceXs)) {
                Text(item.name, style = MaterialTheme.typography.titleMedium, maxLines = 3, overflow = TextOverflow.Ellipsis)
                Text(listOfNotNull(item.className, date).joinToString(" · "), style = MaterialTheme.typography.bodySmall, color = LocalExpColors.current.textSecondary)
            }
        }
    }
}

/** A row of R2 and search results: thumbnail, name, class, modified, hidden badge for editors. */
@Composable
fun ContentRow(item: Content, thumbAlias: String, showHidden: Boolean, container: Boolean, onClick: () -> Unit, onBrowse: (() -> Unit)? = null) {
    val hidden = showHidden && (item.location?.hidden == true || item.location?.invisible == true)
    ListRow(
        title = item.name,
        subtitle = listOfNotNull(item.className, formatDate(item.modified), if (hidden) stringResource(R.string.contentHidden) else null).joinToString(" · "),
        leading = { Thumbnail(item.firstImage()?.url(thumbAlias)) },
        trailing = if (container) ({
            if (onBrowse != null) androidx.compose.material3.IconButton(onClick = onBrowse) {
                ExpIcon(ExpIcons.chevron, stringResource(R.string.a11yOpenSection, item.name), mirror = true)
            } else ExpIcon(ExpIcons.chevron, null, mirror = true)
        }) else null,
        onClick = onClick,
    )
}

@Composable
fun HiddenBadge() {
    Row(verticalAlignment = Alignment.CenterVertically) {
        ExpIcon(ExpIcons.hide, null)
        Spacer(Modifier.width(Tokens.spaceXs))
        Text(stringResource(R.string.contentHidden), style = MaterialTheme.typography.labelMedium)
    }
}

@Composable
fun HeroImage(image: ImageItem, alias: String) {
    AsyncImage(
        model = image.url(alias), contentDescription = image.alt?.takeIf { it.isNotBlank() }, contentScale = ContentScale.Crop,
        modifier = Modifier.fillMaxWidth().heightIn(max = 320.dp_hero()).aspectRatio(16f / 9f).clip(RoundedCornerShape(Tokens.radiusLg)),
    )
}

private fun Int.dp_hero() = androidx.compose.ui.unit.Dp(toFloat())

@Suppress("unused")
@Composable
private fun TagChip(word: String, onClick: () -> Unit) = AssistChip(onClick = onClick, label = { Text(word) })
