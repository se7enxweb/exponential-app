// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

/**
 * The rich text editor's markup (spec 9, ezxmltext): paragraphs, `## heading` (H2–H4), `**bold**`, `*italic*`,
 * `[text](https://…)`, `- ` and `1. ` lists and `> ` quotes. Written as `format: HTML`, a subset the kernel's HTML
 * input parser reads. [fromHtml] turns a stored value back into markup, so editing keeps the structure.
 */
object RichTextMarkup {
    fun toHtml(markup: String): String {
        val out = StringBuilder()
        val lines = markup.replace("\r\n", "\n").split('\n')
        var i = 0
        while (i < lines.size) {
            val line = lines[i]
            val trimmed = line.trim()
            when {
                trimmed.isEmpty() -> i++
                Regex("^#{1,6}\\s").containsMatchIn(trimmed) -> {
                    val hashes = trimmed.takeWhile { it == '#' }.length
                    val level = hashes.coerceIn(2, 4)
                    out.append("<h$level>").append(inline(trimmed.drop(hashes).trim())).append("</h$level>")
                    i++
                }
                trimmed.startsWith("- ") || trimmed.startsWith("* ") -> {
                    out.append("<ul>")
                    while (i < lines.size && (lines[i].trim().startsWith("- ") || lines[i].trim().startsWith("* "))) {
                        out.append("<li>").append(inline(lines[i].trim().drop(2).trim())).append("</li>"); i++
                    }
                    out.append("</ul>")
                }
                Regex("^\\d+[.)]\\s").containsMatchIn(trimmed) -> {
                    out.append("<ol>")
                    while (i < lines.size && Regex("^\\d+[.)]\\s").containsMatchIn(lines[i].trim())) {
                        out.append("<li>").append(inline(lines[i].trim().replaceFirst(Regex("^\\d+[.)]\\s+"), ""))).append("</li>"); i++
                    }
                    out.append("</ol>")
                }
                trimmed.startsWith(">") -> {
                    val parts = ArrayList<String>()
                    while (i < lines.size && lines[i].trim().startsWith(">")) { parts += lines[i].trim().drop(1).trim(); i++ }
                    out.append("<blockquote><p>").append(parts.joinToString("<br/>") { inline(it) }).append("</p></blockquote>")
                }
                else -> {
                    val parts = ArrayList<String>()
                    while (i < lines.size && lines[i].isNotBlank() && !isBlockStart(lines[i].trim())) { parts += lines[i].trim(); i++ }
                    out.append("<p>").append(parts.joinToString("<br/>") { inline(it) }).append("</p>")
                }
            }
        }
        return out.toString()
    }

    private fun isBlockStart(t: String) = Regex("^#{1,6}\\s").containsMatchIn(t) || t.startsWith("- ") || t.startsWith("* ") ||
        t.startsWith(">") || Regex("^\\d+[.)]\\s").containsMatchIn(t)

    fun escape(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

    private fun inline(text: String): String {
        var s = escape(text)
        s = Regex("\\[([^\\]]+)]\\(((?:https?://|mailto:|/)[^)\\s]+)\\)").replace(s) { "<a href=\"${it.groupValues[2]}\">${it.groupValues[1]}</a>" }
        s = Regex("\\*\\*(.+?)\\*\\*").replace(s) { "<strong>${it.groupValues[1]}</strong>" }
        s = Regex("(?<![*\\w])\\*(?!\\s)(.+?)(?<!\\s)\\*(?![*\\w])").replace(s) { "<em>${it.groupValues[1]}</em>" }
        return s
    }

    fun fromHtml(html: String): String = RichText.parse(html).joinToString("\n\n") { block ->
        when (block) {
            is RichText.Block.Heading -> "#".repeat(block.level.coerceIn(2, 4)) + " " + runs(block.runs)
            is RichText.Block.Paragraph -> runs(block.runs)
            is RichText.Block.Quote -> runs(block.runs).lines().joinToString("\n") { "> $it" }
            is RichText.Block.ListBlock -> block.items.mapIndexed { i, item -> (if (block.ordered) "${i + 1}. " else "- ") + runs(item) }.joinToString("\n")
            is RichText.Block.Code -> block.text
            is RichText.Block.Table -> block.rows.joinToString("\n") { r -> r.joinToString(" | ") { runs(it) } }
            is RichText.Block.Image -> block.alt ?: ""
            RichText.Block.Rule -> ""
        }
    }.trim()

    private fun runs(list: List<RichText.Run>): String = list.joinToString("") { r ->
        // markers go around the words only: spaces and line breaks stay outside
        val lead = r.text.takeWhile { it.isWhitespace() }
        val trail = r.text.drop(lead.length).takeLastWhile { it.isWhitespace() }
        var t = r.text.substring(lead.length, r.text.length - trail.length)
        if (t.isNotEmpty()) {
            if (r.bold) t = "**$t**"
            if (r.italic) t = "*$t*"
            if (r.href != null) t = "[$t](${r.href})"
        }
        lead + t + trail
    }

    /** True for a value that is HTML (the content API sends rich text of some datatypes as an HTML string). */
    fun looksLikeHtml(s: String): Boolean = s.trimStart().startsWith("<") && Regex("</?[a-zA-Z][a-zA-Z0-9]*(\\s[^>]*)?/?>").containsMatchIn(s)
}
