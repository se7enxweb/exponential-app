// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import earth.exponential.android.core.AppJson
import earth.exponential.android.core.EditorKind
import earth.exponential.android.core.FieldCodec
import earth.exponential.android.core.RichText
import earth.exponential.android.core.RichTextMarkup
import earth.exponential.client.infrastructure.Serializer
import earth.exponential.client.models.Content
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneOffset
import java.util.Locale

/** spec 9: one round trip per Core datatype, in the string formats of the kernel's "Writing fields". */
class FieldCodecTest {
    @Test fun everyCoreDatatypeHasItsEditor() {
        val core = mapOf(
            "ezstring" to EditorKind.Text, "eztext" to EditorKind.TextArea, "ezxmltext" to EditorKind.RichText, "ezinteger" to EditorKind.Integer,
            "ezfloat" to EditorKind.Decimal, "ezboolean" to EditorKind.Boolean, "ezdate" to EditorKind.Date, "ezdatetime" to EditorKind.DateTime,
            "eztime" to EditorKind.Time, "ezemail" to EditorKind.Email, "ezurl" to EditorKind.Url, "ezimage" to EditorKind.Image,
            "ezbinaryfile" to EditorKind.File, "ezselection" to EditorKind.Selection, "ezobjectrelation" to EditorKind.Relation,
            "ezobjectrelationlist" to EditorKind.RelationList, "ezkeyword" to EditorKind.Keywords,
        )
        for ((dt, kind) in core) {
            assertEquals(dt, kind, FieldCodec.kind(dt))
            assertEquals(dt, "core", kind.set)
        }
        assertEquals(EditorKind.Generic, FieldCodec.kind("ezsrrating"))
    }

    @Test fun textAndNumbers() {
        assertEquals("42", FieldCodec.integer(" 42 "))
        assertEquals("-7", FieldCodec.integer("-7"))
        assertNull(FieldCodec.integer("4.2"))
        assertEquals("", FieldCodec.integer(""))
        assertEquals("3.5", FieldCodec.decimal("3,5", Locale.GERMANY))
        assertEquals("3.5", FieldCodec.decimal("3.5", Locale.US))
        assertEquals("1000.25", FieldCodec.decimal("1.000,25", Locale.GERMANY))
        assertNull(FieldCodec.decimal("drei", Locale.GERMANY))
    }

    @Test fun booleanDateTime() {
        assertEquals("1", FieldCodec.boolean(true))
        assertEquals("0", FieldCodec.boolean(false))
        assertEquals("1793232000", FieldCodec.date(LocalDate.of(2026, 10, 29)))
        assertEquals(LocalDate.of(2026, 10, 29), FieldCodec.parseTimestampDate("1793232000"))
        val dt = LocalDateTime.of(2026, 10, 29, 9, 15)
        assertEquals(dt, FieldCodec.parseTimestampDateTime(FieldCodec.dateTime(dt, ZoneOffset.UTC), ZoneOffset.UTC))
        assertEquals("13:45", FieldCodec.time(LocalTime.of(13, 45)))
        assertEquals(LocalTime.of(13, 45), FieldCodec.parseTime("13:45:00"))
    }

    @Test fun emailUrlSelectionRelationsKeywords() {
        assertTrue(FieldCodec.isValidEmail("a@example.com"))
        assertFalse(FieldCodec.isValidEmail("a@b"))
        assertEquals("https://www.example.org/smoothies|More smoothies", FieldCodec.url("https://www.example.org/smoothies", "More smoothies"))
        assertEquals("https://x.org" to "", FieldCodec.parseUrl("https://x.org"))
        assertFalse(FieldCodec.isValidUrl("javascript:alert(1)"))
        assertEquals("Red|Blue", FieldCodec.selection(listOf("Red", "Blue")))
        assertEquals(listOf("Red", "Blue"), FieldCodec.parseSelection("Red|Blue"))
        assertEquals("57-58-59", FieldCodec.relationList(listOf(57, 58, 59)))
        assertEquals(listOf(57, 58, 59), FieldCodec.parseRelationList("57-58-59"))
        assertEquals("smoothie, breakfast, vegan", FieldCodec.keywords(listOf("smoothie", " breakfast", "vegan", "")))
        assertEquals(listOf("smoothie", "breakfast"), FieldCodec.parseKeywords("smoothie, breakfast"))
    }

    @Test fun extendedFormats() {
        assertEquals("NO,DE", FieldCodec.countries(listOf("NO", "DE")))
        assertEquals("Ann|ann@example.com|0&Bo|bo@example.com|1", FieldCodec.authors(listOf(FieldCodec.Author("Ann", "ann@example.com", 0), FieldCodec.Author("Bo", "bo@example.com", 1))))
        assertEquals(2, FieldCodec.parseAuthors("Ann|ann@example.com|0&Bo|bo@example.com|1").size)
        assertEquals("1|#59.91|#10.75|#Oslo", FieldCodec.mapLocation(59.91, 10.75, "Oslo"))
        assertEquals(FieldCodec.MapPoint(59.91, 10.75, "Oslo"), FieldCodec.parseMapLocation("1|#59.91|#10.75|#Oslo"))
        assertEquals("19.90|1|1", FieldCodec.price("19.90", 1, true))
        assertEquals("a|b&c|d", FieldCodec.matrix(listOf(listOf("a", "b"), listOf("c", "d"))))
        assertEquals(listOf(listOf("a", "b"), listOf("c", "d")), FieldCodec.parseMatrix("a|b&c|d"))
        assertTrue(FieldCodec.isValidIsbn("978-3-16-148410-0"))
        assertTrue(FieldCodec.isValidIsbn("0-306-40615-2"))
        assertFalse(FieldCodec.isValidIsbn("978-3-16-148410-1"))
        assertEquals(listOf("Workout", "Running"), FieldCodec.tagKeywords("32|#37|#Workout|#Running|#0|#32|#eng-US|#eng-US"))
    }

    /** Round trips against the recorded answer of contract/fixtures/location-170.json. */
    @Test fun initialValuesFromTheSharedFixture() {
        val content = Serializer.kotlinxSerializationJson.decodeFromString(Content.serializer(), TestFiles.text("contract/fixtures/location-170.json"))
        assertEquals("Power-up Smoothie", FieldCodec.initialValue("ezstring", content.fields["title"]))
        assertEquals("", FieldCodec.initialValue("ezimage", content.fields["image"]))
        val html = FieldCodec.initialValue("ezxmltext", content.fields["body"])
        assertTrue(html.isNotBlank())
        // the editor's markup goes back as HTML the kernel reads, and keeps its text
        val markup = RichTextMarkup.fromHtml(html)
        val again = RichText.plainText(RichText.parse(RichTextMarkup.toHtml(markup))).replace(Regex("\\s+"), " ").trim()
        val original = RichText.plainText(RichText.parse(html)).replace(Regex("\\s+"), " ").trim()
        assertEquals(original, again)
        assertEquals("1", FieldCodec.initialValue("ezboolean", JsonPrimitive(true)))
        assertEquals("1793232000", FieldCodec.initialValue("ezdate", JsonPrimitive("2026-10-29")))
        assertEquals("57-58", FieldCodec.initialValue("ezobjectrelationlist", AppJson.parseToJsonElement("""[{"id":57},{"id":58}]""")))
        assertEquals("https://a.org|A", FieldCodec.initialValue("ezurl", AppJson.parseToJsonElement("""{"url":"https://a.org","text":"A"}""")))
        assertEquals("Red|Blue", FieldCodec.initialValue("ezselection", AppJson.parseToJsonElement("""[{"id":1,"name":"Red"},{"id":2,"name":"Blue"}]""")))
    }
}

class RichTextTest {
    @Test fun blocksAndRuns() {
        val blocks = RichText.parse(
            "<h2>Steps</h2><p>Start <strong>small</strong>, <em>daily</em> and <a href=\"/about\">read</a>.</p>" +
                "<ol><li>Blend</li><li>Serve</li></ol><blockquote><p>Quote</p></blockquote><pre>code\n  more</pre>" +
                "<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table><hr/>" +
                "<figure><img src=\"https://x/i.jpg\" alt=\"Alt\"/><figcaption>Cap</figcaption></figure><script>alert(1)</script><custom>kept</custom>",
        )
        assertEquals(RichText.Block.Heading(2, listOf(RichText.Run("Steps"))), blocks[0])
        val p = blocks[1] as RichText.Block.Paragraph
        assertTrue(p.runs.any { it.bold && it.text == "small" })
        assertTrue(p.runs.any { it.italic && it.text == "daily" })
        assertTrue(p.runs.any { it.href == "/about" && it.text == "read" })
        assertEquals(RichText.Block.ListBlock(true, listOf(listOf(RichText.Run("Blend")), listOf(RichText.Run("Serve")))), blocks[2])
        assertTrue(blocks[3] is RichText.Block.Quote)
        assertEquals(RichText.Block.Code("code\n  more"), blocks[4])
        val table = blocks[5] as RichText.Block.Table
        assertTrue(table.headerRow)
        assertEquals(2, table.rows.size)
        assertEquals(RichText.Block.Rule, blocks[6])
        assertEquals(RichText.Block.Image("https://x/i.jpg", "Alt", "Cap"), blocks[7])
        assertFalse(RichText.plainText(blocks).contains("alert"))
        assertTrue(RichText.plainText(blocks).contains("kept"))
    }

    @Test fun entitiesAndScriptLinks() {
        assertEquals("Grüße & „Zitat“ é", RichText.decodeEntities("Gr&uuml;&szlig;e &amp; &bdquo;Zitat&ldquo; &#233;"))
        val blocks = RichText.parse("<p><a href=\"javascript:alert(1)\">x</a></p>")
        assertNull((blocks[0] as RichText.Block.Paragraph).runs[0].href)
    }

    @Test fun markupToHtml() {
        assertEquals("<h2>Title</h2><p><strong>bold</strong> and <em>it</em> <a href=\"https://a.org\">link</a></p><ul><li>a</li><li>b</li></ul><ol><li>x</li></ol><blockquote><p>q</p></blockquote>",
            RichTextMarkup.toHtml("## Title\n\n**bold** and *it* [link](https://a.org)\n\n- a\n- b\n\n1. x\n\n> q"))
        assertEquals("<p>&lt;script&gt;</p>", RichTextMarkup.toHtml("<script>"))
    }
}
