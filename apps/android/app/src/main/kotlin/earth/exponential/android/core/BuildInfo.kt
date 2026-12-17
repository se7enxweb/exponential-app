// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

import kotlinx.serialization.Serializable

/** The generated build_info.json (spec S2). Nothing here is typed by hand. */
@Serializable
data class BuildInfo(
    val version: String = "0.0.0",
    val line: String = "0.0",
    val branch: String? = null,
    val commit: String? = null,
    val tag: String? = null,
    val released: String = "",
    val buildDate: String = "",
    val contributors: List<String> = emptyList(),
    val components: List<Component> = emptyList(),
) {
    @Serializable
    data class Component(val name: String, val version: String? = null, val license: String? = null, val url: String? = null)

    /** "0.1 · main · a1b2c3d" */
    val branchVersion: String get() = listOfNotNull(line, branch, commit).joinToString(" · ")

    /** The build year, for the copyright line. */
    val buildYear: Int get() = buildDate.take(4).toIntOrNull() ?: released.take(4).toIntOrNull() ?: 2026

    fun copyright(config: AppConfig): String =
        "Copyright (C) ${config.app.copyrightStartYear} - $buildYear ${config.app.copyrightHolder} and contributors"

    companion object {
        fun parse(json: String): BuildInfo = AppJson.decodeFromString(serializer(), json)
    }
}
