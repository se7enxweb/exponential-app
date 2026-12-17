// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui

import androidx.activity.compose.LocalActivity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.WindowManager
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.draw.scale
import coil3.compose.AsyncImage
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import java.text.DateFormat
import java.time.OffsetDateTime
import java.util.Date
import java.util.Locale

/** A Lucide icon; directional icons mirror in right-to-left layouts (spec 13). Decorative unless [label] is given. */
@Composable
fun ExpIcon(icon: ImageVector, label: String?, modifier: Modifier = Modifier, mirror: Boolean = false) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    Icon(icon, contentDescription = label, modifier = modifier.size(Tokens.icon).let { if (mirror && rtl) it.scale(-1f, 1f) else it })
}

/** The text of an error (spec 15 wording keys). */
@Composable
fun errorText(error: AppError): String = errorTextPlain(LocalContext.current, error)

fun errorTextPlain(context: Context, error: AppError): String = when (error) {
    AppError.Offline -> context.getString(R.string.errorNetwork)
    AppError.Unauthorized -> context.getString(R.string.errorUnauthorized)
    AppError.Forbidden -> context.getString(R.string.errorForbidden)
    AppError.NotFound -> context.getString(R.string.errorNotFound)
    is AppError.RateLimited -> context.getString(R.string.errorRateLimited, (error.retryAfterSeconds ?: 30).toString())
    is AppError.BadInput -> error.detail ?: context.getString(R.string.errorBadInput)
    is AppError.Conflict -> context.getString(R.string.errorConflict)
    AppError.Disabled -> context.getString(R.string.errorDisabled)
    is AppError.Server -> context.getString(R.string.errorServer, error.requestId ?: "–")
    is AppError.NotSupported -> context.getString(R.string.errorDisabled)
    is AppError.Unknown -> context.getString(R.string.errorUnknown)
}

@Composable
fun Loading(modifier: Modifier = Modifier) {
    val label = stringResource(R.string.a11yLoading)
    Box(modifier.fillMaxWidth().padding(Tokens.spaceX3xl).semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        CircularProgressIndicator()
    }
}

/** An error with a retry button; announced as a live region (spec 12). */
@Composable
fun ErrorState(error: AppError, onRetry: (() -> Unit)?, modifier: Modifier = Modifier) {
    val text = errorText(error)
    val context = LocalContext.current
    Column(
        modifier.fillMaxWidth().padding(Tokens.spaceX2xl).semantics { liveRegion = LiveRegionMode.Polite },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd),
    ) {
        ExpIcon(if (error is AppError.Offline) ExpIcons.offline else ExpIcons.warning, null)
        Text(text, style = MaterialTheme.typography.bodyLarge)
        if (error is AppError.Server && error.requestId != null) {
            OutlinedButton(onClick = { copyText(context, error.requestId) }) { Text(stringResource(R.string.actionCopyRequestId)) }
        }
        if (onRetry != null) Button(onClick = onRetry) { Text(stringResource(R.string.actionRetry)) }
    }
}

@Composable
fun EmptyState(text: String, icon: ImageVector = ExpIcons.info, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(Tokens.spaceX3xl), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
        ExpIcon(icon, null)
        Text(text, style = MaterialTheme.typography.bodyLarge, color = LocalExpColors.current.textSecondary)
    }
}

/** spec 8: "Offline – showing saved content", and the "Updated …" stamp when older than 5 minutes. */
@Composable
fun FreshnessBanner(offline: Boolean, fetchedAt: Long?, modifier: Modifier = Modifier) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(fetchedAt) { now = System.currentTimeMillis() }
    if (offline) {
        Surface(color = MaterialTheme.colorScheme.secondaryContainer, modifier = modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }) {
            Row(Modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceSm), verticalAlignment = Alignment.CenterVertically) {
                ExpIcon(ExpIcons.offline, null)
                Spacer(Modifier.width(Tokens.spaceSm))
                Text(stringResource(R.string.offlineBanner), style = MaterialTheme.typography.bodyMedium)
            }
        }
    } else if (fetchedAt != null && now - fetchedAt > 5 * 60_000) {
        Text(
            stringResource(R.string.updatedAgo, relativeTime(fetchedAt)),
            style = MaterialTheme.typography.labelMedium,
            color = LocalExpColors.current.textSecondary,
            modifier = modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceXs),
        )
    }
}

fun relativeTime(millis: Long): String =
    android.text.format.DateUtils.getRelativeTimeSpanString(millis, System.currentTimeMillis(), android.text.format.DateUtils.MINUTE_IN_MILLIS).toString()

/** A date of the API (ISO 8601) in the user's locale (spec 13). */
fun formatDate(iso: String?, locale: Locale = Locale.getDefault()): String? {
    if (iso.isNullOrBlank()) return null
    val instant = runCatching { OffsetDateTime.parse(iso).toInstant() }.getOrNull() ?: return iso.take(10)
    return DateFormat.getDateInstance(DateFormat.MEDIUM, locale).format(Date.from(instant))
}

fun formatBytes(bytes: Long): String = when {
    bytes >= 1L shl 30 -> String.format(Locale.getDefault(), "%.1f GB", bytes / (1L shl 30).toDouble())
    bytes >= 1L shl 20 -> String.format(Locale.getDefault(), "%.1f MB", bytes / (1L shl 20).toDouble())
    bytes >= 1L shl 10 -> String.format(Locale.getDefault(), "%.0f KB", bytes / (1L shl 10).toDouble())
    else -> "$bytes B"
}

/** spec 15: a screen whose operations are missing explains which setting switches it on. */
@Composable
fun FeatureOffCard(setting: String, modifier: Modifier = Modifier) {
    Card(modifier.fillMaxWidth().padding(Tokens.spaceLg), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)) {
        Column(Modifier.padding(Tokens.spaceLg), verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ExpIcon(ExpIcons.info, null)
                Spacer(Modifier.width(Tokens.spaceSm))
                Text(stringResource(R.string.featureOffTitle), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
            }
            Text(stringResource(R.string.featureOffBody, setting), style = MaterialTheme.typography.bodyMedium)
        }
    }
}

@Composable
fun SectionHeader(text: String, modifier: Modifier = Modifier) {
    Text(
        text, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary,
        modifier = modifier.padding(start = Tokens.spaceLg, end = Tokens.spaceLg, top = Tokens.spaceX2xl, bottom = Tokens.spaceSm).semantics { heading() },
    )
}

/** A visible link: label and address, announced as a link (spec S2 accessibility). */
@Composable
fun LinkRow(label: String, url: String, modifier: Modifier = Modifier, primary: Boolean = false, testTag: String? = null) {
    val context = LocalContext.current
    val opens = stringResource(R.string.aboutOpenLink)
    val content: @Composable () -> Unit = {
        Row(Modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceMd), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(label, style = if (primary) MaterialTheme.typography.titleMedium else MaterialTheme.typography.bodyLarge,
                    color = if (primary) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurface)
                Text(url, style = MaterialTheme.typography.bodySmall, color = if (primary) MaterialTheme.colorScheme.onPrimaryContainer else LocalExpColors.current.textSecondary,
                    maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            ExpIcon(ExpIcons.openExternal, null, mirror = true)
        }
    }
    val m = modifier.fillMaxWidth().heightIn(min = Tokens.touchTargetMin)
        .semantics(mergeDescendants = true) { contentDescription = "$label, $url. $opens" }
        .clickable(role = Role.Button, onClickLabel = opens) { openUrl(context, url) }
        .let { if (testTag != null) it.testTag(testTag) else it }
    if (primary) {
        Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(Tokens.radiusMd),
            modifier = m.padding(horizontal = Tokens.spaceSm)) { content() }
    } else Box(m) { content() }
}

/** A thumbnail of an image alias; decorative (the row has the name). */
@Composable
fun Thumbnail(url: String?, modifier: Modifier = Modifier, size: androidx.compose.ui.unit.Dp = 56.dp) {
    if (url == null) {
        Box(modifier.size(size).clip(RoundedCornerShape(Tokens.radiusSm)), contentAlignment = Alignment.Center) { ExpIcon(ExpIcons.file, null) }
        return
    }
    AsyncImage(model = url, contentDescription = null, contentScale = ContentScale.Crop,
        modifier = modifier.size(size).clip(RoundedCornerShape(Tokens.radiusSm)).clearAndSetSemantics { })
}

/** Opens an address: same-site links are handled by the caller; others in a Custom Tab (spec 10). */
fun openUrl(context: Context, url: String, external: Boolean = false) {
    val uri = Uri.parse(url)
    try {
        if (!external && (uri.scheme == "https" || uri.scheme == "http")) {
            CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(context, uri)
        } else {
            context.startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    } catch (_: ActivityNotFoundException) {
        runCatching { CustomTabsIntent.Builder().build().launchUrl(context, uri) }
    }
}

fun shareText(context: Context, text: String, title: String?) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    if (title != null) send.putExtra(Intent.EXTRA_SUBJECT, title)
    context.startActivity(Intent.createChooser(send, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

fun copyText(context: Context, text: String) {
    context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Exponential", text))
}

/** Sensitive screens (sign-in, account, users) stay out of the app switcher (spec 16). */
@Composable
fun SecureScreen() {
    val activity = LocalActivity.current ?: return
    DisposableEffect(Unit) {
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }
}

/** A centered reading column (spec 11: max 720 dp). */
@Composable
fun ReadingColumn(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Box(Modifier.widthIn(max = Tokens.readingColumnMax).fillMaxWidth()) { content() }
    }
}

/** A row of a list: icon, title, subtitle, trailing; at least 48 dp high (spec 12). */
@Composable
fun ListRow(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    onClick: (() -> Unit)? = null,
) {
    Row(
        modifier.fillMaxWidth().heightIn(min = Tokens.touchTargetMin)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceMd),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Tokens.spaceMd),
    ) {
        leading?.invoke()
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            if (!subtitle.isNullOrBlank()) Text(subtitle, style = MaterialTheme.typography.bodySmall, color = LocalExpColors.current.textSecondary)
        }
        trailing?.invoke()
    }
}
