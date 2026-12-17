// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

/**
 * The native rich text model of spec 10: the `html` form of `RichText` parsed into blocks and styled runs. No web
 * view. Unknown tags render their text; scripts and styles are dropped.
 */
object RichText {
    data class Run(
        val text: String,
        val bold: Boolean = false,
        val italic: Boolean = false,
        val underline: Boolean = false,
        val strike: Boolean = false,
        val code: Boolean = false,
        val href: String? = null,
    )

    sealed class Block {
        data class Paragraph(val runs: List<Run>) : Block()
        data class Heading(val level: Int, val runs: List<Run>) : Block()
        data class ListBlock(val ordered: Boolean, val items: List<List<Run>>) : Block()
        data class Quote(val runs: List<Run>) : Block()
        data class Code(val text: String) : Block()
        data class Table(val rows: List<List<List<Run>>>, val headerRow: Boolean) : Block()
        data class Image(val src: String, val alt: String?, val caption: String?) : Block()
        object Rule : Block()
    }

    // --- Tokenizer ----------------------------------------------------------------------------------------------

    private sealed class Token {
        data class Text(val text: String) : Token()
        data class Open(val name: String, val attrs: Map<String, String>, val selfClosing: Boolean) : Token()
        data class Close(val name: String) : Token()
    }

    private val voidTags = setOf("br", "hr", "img", "meta", "link", "input", "source", "col", "wbr")
    private val dropTags = setOf("script", "style", "head", "template", "noscript", "iframe", "object")

    private fun tokenize(html: String): List<Token> {
        val out = ArrayList<Token>()
        var i = 0
        val n = html.length
        val text = StringBuilder()
        fun flush() {
            if (text.isNotEmpty()) { out += Token.Text(decodeEntities(text.toString())); text.setLength(0) }
        }
        while (i < n) {
            val c = html[i]
            if (c == '<') {
                if (html.startsWith("<!--", i)) {
                    val end = html.indexOf("-->", i + 4)
                    i = if (end < 0) n else end + 3
                    continue
                }
                val end = findTagEnd(html, i + 1)
                if (end < 0) { text.append(c); i++; continue }
                val inner = html.substring(i + 1, end).trim()
                i = end + 1
                if (inner.startsWith("!") || inner.startsWith("?")) continue
                flush()
                if (inner.startsWith("/")) {
                    out += Token.Close(inner.substring(1).trim().lowercase().substringBefore(' '))
                } else {
                    val selfClosing = inner.endsWith("/")
                    val body = inner.removeSuffix("/").trim()
                    val name = body.takeWhile { !it.isWhitespace() }.lowercase()
                    if (name in dropTags && !selfClosing) {
                        val close = html.indexOf("</$name", i, ignoreCase = true)
                        i = if (close < 0) n else (html.indexOf('>', close).takeIf { it >= 0 } ?: (n - 1)) + 1
                        continue
                    }
                    out += Token.Open(name, parseAttrs(body.substring(name.length)), selfClosing || name in voidTags)
                }
            } else {
                text.append(c); i++
            }
        }
        flush()
        return out
    }

    private fun findTagEnd(s: String, from: Int): Int {
        var quote: Char? = null
        for (j in from until s.length) {
            val c = s[j]
            if (quote != null) { if (c == quote) quote = null; continue }
            if (c == '"' || c == '\'') quote = c
            else if (c == '>') return j
        }
        return -1
    }

    private val attrRegex = Regex("""([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*(?:=\s*("([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?""")

    private fun parseAttrs(s: String): Map<String, String> = attrRegex.findAll(s).associate { m ->
        m.groupValues[1].lowercase() to decodeEntities(m.groups[3]?.value ?: m.groups[4]?.value ?: m.groups[5]?.value ?: "")
    }

    private val entities = mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to " ", "shy" to "­",
        "ndash" to "–", "mdash" to "—", "hellip" to "…", "laquo" to "«", "raquo" to "»", "ldquo" to "“", "rdquo" to "”",
        "lsquo" to "‘", "rsquo" to "’", "bdquo" to "„", "copy" to "©", "reg" to "®", "trade" to "™", "euro" to "€",
        "auml" to "ä", "ouml" to "ö", "uuml" to "ü", "Auml" to "Ä", "Ouml" to "Ö", "Uuml" to "Ü", "szlig" to "ß",
        "eacute" to "é", "egrave" to "è", "aacute" to "á", "agrave" to "à", "deg" to "°", "middot" to "·", "times" to "×",
    )

    fun decodeEntities(s: String): String {
        if (!s.contains('&')) return s
        return Regex("&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);").replace(s) { m ->
            val e = m.groupValues[1]
            when {
                e.startsWith("#x") -> e.substring(2).toIntOrNull(16)?.let { String(Character.toChars(it)) } ?: m.value
                e.startsWith("#") -> e.substring(1).toIntOrNull()?.let { String(Character.toChars(it)) } ?: m.value
                else -> entities[e] ?: m.value
            }
        }
    }

    // --- Parser -------------------------------------------------------------------------------------------------

    private data class Style(
        val bold: Boolean = false, val italic: Boolean = false, val underline: Boolean = false,
        val strike: Boolean = false, val code: Boolean = false, val href: String? = null,
    )

    private class Builder {
        val blocks = ArrayList<Block>()
        var runs = ArrayList<Run>()
        val styles = ArrayDeque<Pair<String, Style>>()
        var heading = 0
        var quote = 0
        var pre = 0
        val preText = StringBuilder()
        val lists = ArrayDeque<Pair<Boolean, ArrayList<List<Run>>>>()
        var table: ArrayList<List<List<Run>>>? = null
        var row: ArrayList<List<Run>>? = null
        var headerRow = false
        var inCell = false
        var inItem = false
        var caption: StringBuilder? = null
        var figureImage: Block.Image? = null

        val style: Style get() = styles.lastOrNull()?.second ?: Style()

        fun addText(raw: String) {
            if (pre > 0) { preText.append(raw); return }
            caption?.let { it.append(raw); return }
            val t = raw.replace(Regex("[\\t\\r\\n ]+"), " ")
            if (t.isEmpty()) return
            if (t.isBlank() && (runs.isEmpty() || runs.last().text.endsWith(" "))) return
            val s = style
            val last = runs.lastOrNull()
            if (last != null && last.copy(text = "") == Run("", s.bold, s.italic, s.underline, s.strike, s.code, s.href)) {
                runs[runs.size - 1] = last.copy(text = last.text + t)
            } else {
                runs += Run(t, s.bold, s.italic, s.underline, s.strike, s.code, s.href)
            }
        }

        fun lineBreak() {
            if (runs.isNotEmpty()) runs[runs.size - 1] = runs.last().let { it.copy(text = it.text.trimEnd(' ') + "\n") }
        }

        fun takeRuns(): List<Run> {
            val r = trim(runs)
            runs = ArrayList()
            return r
        }

        fun flushParagraph() {
            if (inCell || inItem) return
            val r = takeRuns()
            if (r.isEmpty()) return
            blocks += when {
                heading > 0 -> Block.Heading(heading, r)
                quote > 0 -> Block.Quote(r)
                else -> Block.Paragraph(r)
            }
        }
    }

    private fun trim(runs: List<Run>): List<Run> {
        if (runs.isEmpty()) return runs
        val list = runs.toMutableList()
        list[0] = list[0].copy(text = list[0].text.trimStart(' ', '\n'))
        list[list.size - 1] = list.last().copy(text = list.last().text.trimEnd(' ', '\n'))
        return list.filter { it.text.isNotEmpty() }
    }

    private val blockTags = setOf("p", "div", "section", "article", "header", "footer", "main", "aside", "nav", "address", "center")

    fun parse(html: String?): List<Block> {
        if (html.isNullOrBlank()) return emptyList()
        val b = Builder()
        for (token in tokenize(html)) {
            when (token) {
                is Token.Text -> b.addText(token.text)
                is Token.Open -> open(b, token)
                is Token.Close -> close(b, token.name)
            }
        }
        b.flushParagraph()
        return b.blocks
    }

    private fun push(b: Builder, name: String, change: (Style) -> Style) {
        b.styles.addLast(name to change(b.style))
    }

    private fun open(b: Builder, t: Token.Open) {
        when (t.name) {
            in blockTags -> b.flushParagraph()
            "h1", "h2", "h3", "h4", "h5", "h6" -> { b.flushParagraph(); b.heading = t.name[1] - '0' }
            "blockquote" -> { b.flushParagraph(); b.quote++ }
            "pre" -> { b.flushParagraph(); b.pre++; b.preText.setLength(0) }
            "br" -> if (b.pre > 0) b.preText.append('\n') else b.lineBreak()
            "hr" -> { b.flushParagraph(); b.blocks += Block.Rule }
            "strong", "b" -> push(b, t.name) { it.copy(bold = true) }
            "em", "i", "cite", "dfn" -> push(b, t.name) { it.copy(italic = true) }
            "u", "ins" -> push(b, t.name) { it.copy(underline = true) }
            "s", "strike", "del" -> push(b, t.name) { it.copy(strike = true) }
            "code", "kbd", "samp", "tt" -> push(b, t.name) { it.copy(code = true) }
            "a" -> push(b, "a") { it.copy(href = t.attrs["href"]?.takeIf { h -> h.isNotBlank() && !h.trim().lowercase().startsWith("javascript:") }) }
            "ul", "ol" -> {
                if (b.inItem) {
                    // a nested list: close the current item's text into the outer list first
                    val outer = b.lists.lastOrNull()
                    val r = b.takeRuns()
                    if (outer != null && r.isNotEmpty()) outer.second += r
                    b.inItem = false
                } else b.flushParagraph()
                b.lists.addLast((t.name == "ol") to ArrayList())
            }
            "li" -> { if (b.inItem) closeItem(b); b.inItem = true }
            "table" -> { b.flushParagraph(); b.table = ArrayList(); b.headerRow = false }
            "tr" -> b.row = ArrayList()
            "td", "th" -> {
                b.inCell = true
                if (t.name == "th" && b.table?.isEmpty() == true) b.headerRow = true
            }
            "img" -> {
                val src = t.attrs["src"] ?: return
                val image = Block.Image(src, t.attrs["alt"], null)
                if (b.figureImage == null && b.caption == null && b.styles.none { it.first == "figure" }) {
                    b.flushParagraph(); b.blocks += image
                } else b.figureImage = image
            }
            "figure" -> { b.flushParagraph(); b.styles.addLast("figure" to b.style); b.figureImage = null }
            "figcaption" -> b.caption = StringBuilder()
        }
    }

    private fun closeItem(b: Builder) {
        val list = b.lists.lastOrNull()
        val r = b.takeRuns()
        if (list != null && r.isNotEmpty()) list.second += r
        b.inItem = false
    }

    private fun close(b: Builder, name: String) {
        when (name) {
            in blockTags -> b.flushParagraph()
            "h1", "h2", "h3", "h4", "h5", "h6" -> { b.flushParagraph(); b.heading = 0 }
            "blockquote" -> { b.flushParagraph(); b.quote = maxOf(0, b.quote - 1) }
            "pre" -> {
                b.pre = maxOf(0, b.pre - 1)
                if (b.pre == 0) { b.blocks += Block.Code(b.preText.toString().trim('\n')); b.preText.setLength(0) }
            }
            "strong", "b", "em", "i", "cite", "dfn", "u", "ins", "s", "strike", "del", "code", "kbd", "samp", "tt", "a" -> {
                val idx = b.styles.indexOfLast { it.first == name || (name == "b" && it.first == "strong") }
                if (idx >= 0) while (b.styles.size > idx) b.styles.removeLast()
            }
            "li" -> closeItem(b)
            "ul", "ol" -> {
                if (b.inItem) closeItem(b)
                val list = b.lists.removeLastOrNull() ?: return
                val outer = b.lists.lastOrNull()
                if (outer != null) {
                    // nested lists are flattened into the outer list, indented by a marker
                    list.second.forEach { item -> outer.second += listOf(Run("– ")) + item }
                } else if (list.second.isNotEmpty()) {
                    b.blocks += Block.ListBlock(list.first, list.second)
                }
            }
            "td", "th" -> { b.row?.add(trim(b.runs)); b.runs = ArrayList(); b.inCell = false }
            "tr" -> { b.row?.let { if (it.isNotEmpty()) b.table?.add(it) }; b.row = null }
            "table" -> {
                b.table?.let { if (it.isNotEmpty()) b.blocks += Block.Table(it, b.headerRow) }
                b.table = null
            }
            "figcaption" -> { /* kept until the figure closes */ }
            "figure" -> {
                val cap = b.caption?.toString()?.trim()?.takeIf { it.isNotEmpty() }
                b.figureImage?.let { b.blocks += it.copy(caption = cap) } ?: cap?.let { b.blocks += Block.Paragraph(listOf(Run(it, italic = true))) }
                b.caption = null
                b.figureImage = null
                val idx = b.styles.indexOfLast { it.first == "figure" }
                if (idx >= 0) while (b.styles.size > idx) b.styles.removeLast()
            }
        }
    }

    /** Plain text of blocks, for search in the offline cache and for screen readers. */
    fun plainText(blocks: List<Block>): String = blocks.joinToString("\n") { block ->
        when (block) {
            is Block.Paragraph -> block.runs.joinToString("") { it.text }
            is Block.Heading -> block.runs.joinToString("") { it.text }
            is Block.Quote -> block.runs.joinToString("") { it.text }
            is Block.ListBlock -> block.items.joinToString("\n") { item -> item.joinToString("") { it.text } }
            is Block.Code -> block.text
            is Block.Table -> block.rows.joinToString("\n") { r -> r.joinToString("\t") { c -> c.joinToString("") { it.text } } }
            is Block.Image -> block.alt ?: ""
            Block.Rule -> ""
        }
    }
}
