// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import java.io.File

/** Files of the repository (unit tests run in apps/android/app). */
object TestFiles {
    val repo: File = generateSequence(File("").absoluteFile) { it.parentFile }.first { File(it, "contract/graphql").isDirectory }
    fun text(path: String): String = File(repo, path).readText()
}
