// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.data.SiteApi
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.reader.locationIdOrMain
import earth.exponential.android.ui.theme.Tokens
import earth.exponential.client.models.Content
import kotlinx.coroutines.delay

/**
 * A tree picker (R2 in picker mode) with search: E2 parent, E4 folder, E5 add/move, relation fields, A5 subtree.
 * [allowPickHere] picks the location being browsed ("Choose this location"); otherwise rows are picked.
 */
@Composable
fun ContentPickerDialog(
    api: SiteApi,
    rootId: Int?,
    title: String,
    allowPickHere: Boolean,
    onPick: (Content) -> Unit,
    onDismiss: () -> Unit,
) {
    var current by remember { mutableStateOf<Content?>(null) }
    val stack = remember { mutableStateListOf<Int>() }
    var children by remember { mutableStateOf<List<Content>?>(null) }
    var error by remember { mutableStateOf<AppError?>(null) }
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<Content>?>(null) }
    var target by remember { mutableStateOf(rootId) }

    LaunchedEffect(target) {
        error = null
        children = null
        try {
            val here = target?.let { api.location(it) } ?: api.resolve("/")
            current = here
            children = here.locationIdOrMain?.let { api.children(it, limit = 100).items }.orEmpty()
        } catch (e: AppError) {
            error = e
        }
    }
    LaunchedEffect(query) {
        if (query.trim().length < 2) { results = null; return@LaunchedEffect }
        delay(300)
        results = runCatching { api.searchContent(query.trim(), null, 0, 30).items }.getOrNull()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(Modifier.fillMaxWidth()) {
                OutlinedTextField(
                    query, { query = it }, singleLine = true, label = { Text(stringResource(R.string.searchHint)) },
                    leadingIcon = { ExpIcon(ExpIcons.search, null) }, modifier = Modifier.fillMaxWidth().testTag("picker_search"),
                )
                current?.let { c ->
                    ListRow(
                        c.name, subtitle = c.className,
                        leading = if (stack.isNotEmpty()) ({
                            IconButton(onClick = { target = stack.removeAt(stack.size - 1) }) { ExpIcon(ExpIcons.back, stringResource(R.string.actionBack), mirror = true) }
                        }) else null,
                    )
                }
                LazyColumn(Modifier.heightIn(max = 360.dp)) {
                    val list = results ?: children
                    when {
                        error != null -> item { ErrorState(error!!, onRetry = { target = target }) }
                        list == null -> item { Loading() }
                        else -> items(list, key = { it.id }) { c ->
                            ListRow(
                                c.name, subtitle = c.className,
                                trailing = if (results == null) ({
                                    IconButton(onClick = {
                                        current?.locationIdOrMain?.let { stack.add(it) }
                                        query = ""
                                        target = c.locationIdOrMain
                                    }) { ExpIcon(ExpIcons.chevron, stringResource(R.string.a11yOpenSection, c.name), mirror = true) }
                                }) else null,
                                onClick = { onPick(c) },
                            )
                        }
                    }
                }
            }
        },
        confirmButton = {
            if (allowPickHere) TextButton(onClick = { current?.let(onPick) }, enabled = current != null, modifier = Modifier.testTag("picker_here")) {
                Text(stringResource(R.string.editorPickHere))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.actionCancel)) } },
    )
}

@Suppress("unused")
@Composable
private fun PickerHint() = Text("", style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(Tokens.spaceXs))
