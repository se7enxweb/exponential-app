// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.math.BigDecimal
import java.text.NumberFormat
import java.text.ParseException
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/** The editor a datatype gets (spec 9). */
enum class EditorKind(val set: String) {
    Text("core"), TextArea("core"), RichText("core"), Integer("core"), Decimal("core"), Boolean("core"),
    Date("core"), DateTime("core"), Time("core"), Email("core"), Url("core"), Image("core"), File("core"),
    Selection("core"), Relation("core"), RelationList("core"), Keywords("core"),
    Media("extended"), Country("extended"), Authors("extended"), MapLocation("extended"), Tags("extended"),
    Price("extended"), Matrix("extended"), Isbn("extended"),
    Generic("generic"),
}

/**
 * The string formats every field is written in (`FieldInput.value`, kernel doc headless/datatypes.md, "Writing
 * fields"), and the reverse: the editor's starting value from a read answer. Pure Kotlin, tested per datatype.
 */
object FieldCodec {
    /** Never shown (spec 9). */
    val hiddenDatatypes = setOf("ezuser", "ezpassword")

    /** Fields the reader leaves out: settings of the media design, not content. */
    val readerHiddenIdentifiers = setOf(
        "metadata", "css_class", "url_text", "internal_redirect", "external_redirect", "show_children",
        "children_class_filter_include", "fetch_subtree", "page_limit", "grid_columns", "view_type",
        "honeypot_field_name", "honeypot_field_label", "gtm_event_prefix", "referer", "newsletter_1_group_ids",
        "sponsored_content_disclosure", "teaser_title", "teaser_intro", "teaser_image",
    )

    fun kind(datatype: String): EditorKind = when (datatype) {
        "ezstring", "ezidentifier" -> EditorKind.Text
        "eztext" -> EditorKind.TextArea
        "ezxmltext", "ezrichtext" -> EditorKind.RichText
        "ezinteger" -> EditorKind.Integer
        "ezfloat" -> EditorKind.Decimal
        "ezboolean", "ezsubtreesubscription" -> EditorKind.Boolean
        "ezdate" -> EditorKind.Date
        "ezdatetime" -> EditorKind.DateTime
        "eztime" -> EditorKind.Time
        "ezemail" -> EditorKind.Email
        "ezurl" -> EditorKind.Url
        "ezimage" -> EditorKind.Image
        "ezbinaryfile" -> EditorKind.File
        "ezselection" -> EditorKind.Selection
        "ezobjectrelation" -> EditorKind.Relation
        "ezobjectrelationlist" -> EditorKind.RelationList
        "ezkeyword" -> EditorKind.Keywords
        "ezmedia" -> EditorKind.Media
        "ezcountry" -> EditorKind.Country
        "ezauthor" -> EditorKind.Authors
        "ezgmaplocation" -> EditorKind.MapLocation
        "eztags" -> EditorKind.Tags
        "ezprice", "ezmultiprice" -> EditorKind.Price
        "ezmatrix" -> EditorKind.Matrix
        "ezisbn" -> EditorKind.Isbn
        else -> EditorKind.Generic
    }

    /** Datatypes written with an upload instead of a value. */
    fun isUpload(kind: EditorKind) = kind == EditorKind.Image || kind == EditorKind.File || kind == EditorKind.Media

    // --- Encoders ---------------------------------------------------------------------------------------------

    fun boolean(value: Boolean) = if (value) "1" else "0"

    /** A Unix timestamp of a date at midnight UTC, as the kernel stores ezdate. */
    fun date(date: LocalDate): String = date.atStartOfDay(ZoneOffset.UTC).toEpochSecond().toString()

    fun dateTime(dateTime: LocalDateTime, zone: ZoneId): String = dateTime.atZone(zone).toEpochSecond().toString()

    fun time(time: LocalTime): String = "%02d:%02d".format(time.hour, time.minute)

    fun url(url: String, label: String?): String = if (label.isNullOrBlank()) url.trim() else url.trim() + "|" + label.trim()

    fun selection(names: List<String>): String = names.joinToString("|")

    fun relationList(ids: List<Int>): String = ids.joinToString("-")

    fun keywords(words: List<String>): String = words.map { it.trim() }.filter { it.isNotEmpty() }.joinToString(", ")

    fun countries(codes: List<String>): String = codes.joinToString(",")

    data class Author(val name: String, val email: String, val id: Int)

    fun authors(list: List<Author>): String = list.joinToString("&") { "${it.name}|${it.email}|${it.id}" }

    fun mapLocation(latitude: Double, longitude: Double, address: String): String = "1|#$latitude|#$longitude|#$address"

    fun price(amount: String, vatTypeId: Int, vatIncluded: Boolean): String = "$amount|$vatTypeId|${if (vatIncluded) 1 else 0}"

    fun matrix(rows: List<List<String>>): String = rows.joinToString("&") { it.joinToString("|") }

    /** A locale-aware decimal input, written with a dot (spec 9: ezfloat). Null when it is not a number. */
    fun decimal(input: String, locale: Locale): String? {
        val text = input.trim()
        if (text.isEmpty()) return ""
        text.toBigDecimalOrNull()?.let { return it.stripTrailingZeros().toPlainString().let(::plain) }
        return try {
            val pos = java.text.ParsePosition(0)
            val n = NumberFormat.getNumberInstance(locale).parse(text, pos)
            if (pos.index != text.length || n == null) null else BigDecimal(n.toString()).stripTrailingZeros().toPlainString().let(::plain)
        } catch (_: ParseException) {
            null
        }
    }

    private fun plain(s: String) = if (s.contains('.')) s else s

    fun integer(input: String): String? {
        val t = input.trim()
        if (t.isEmpty()) return ""
        return if (Regex("^-?\\d+$").matches(t)) t.toBigInteger().toString() else null
    }

    fun isValidEmail(s: String): Boolean = s.isEmpty() || Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$").matches(s.trim())

    fun isValidUrl(s: String): Boolean {
        val t = s.trim().lowercase()
        return t.isEmpty() || t.startsWith("https://") || t.startsWith("http://") || t.startsWith("mailto:") || t.startsWith("/")
    }

    /** ISBN-10 or ISBN-13 with a valid check digit (hyphens and spaces ignored). */
    fun isValidIsbn(s: String): Boolean {
        val d = s.replace("-", "").replace(" ", "").uppercase()
        if (d.isEmpty()) return true
        return when (d.length) {
            10 -> {
                if (!Regex("^\\d{9}[\\dX]$").matches(d)) return false
                val sum = d.mapIndexed { i, c -> (10 - i) * (if (c == 'X') 10 else c - '0') }.sum()
                sum % 11 == 0
            }
            13 -> {
                if (!Regex("^\\d{13}$").matches(d)) return false
                val sum = d.mapIndexed { i, c -> (c - '0') * (if (i % 2 == 0) 1 else 3) }.sum()
                sum % 10 == 0
            }
            else -> false
        }
    }

    // --- Decoders: the editor's starting value -----------------------------------------------------------------

    fun parseSelection(value: String): List<String> = value.split('|').map { it.trim() }.filter { it.isNotEmpty() }
    fun parseRelationList(value: String): List<Int> = value.split('-', ',').mapNotNull { it.trim().toIntOrNull() }
    fun parseKeywords(value: String): List<String> = value.split(',').map { it.trim() }.filter { it.isNotEmpty() }
    fun parseCountries(value: String): List<String> = value.split(',').map { it.trim() }.filter { it.isNotEmpty() }
    fun parseUrl(value: String): Pair<String, String> = value.split('|', limit = 2).let { it[0] to it.getOrElse(1) { "" } }
    fun parseMatrix(value: String): List<List<String>> = if (value.isEmpty()) emptyList() else value.split('&').map { it.split('|') }

    fun parseAuthors(value: String): List<Author> = if (value.isBlank()) emptyList() else value.split('&').mapIndexed { i, a ->
        val p = a.split('|')
        Author(p.getOrElse(0) { "" }, p.getOrElse(1) { "" }, p.getOrNull(2)?.toIntOrNull() ?: i)
    }

    data class MapPoint(val latitude: Double?, val longitude: Double?, val address: String)

    fun parseMapLocation(value: String): MapPoint {
        val p = value.split("|#")
        return MapPoint(p.getOrNull(1)?.toDoubleOrNull(), p.getOrNull(2)?.toDoubleOrNull(), p.getOrElse(3) { "" })
    }

    fun parseTimestampDate(value: String): LocalDate? =
        value.trim().toLongOrNull()?.takeIf { it > 0 }?.let { Instant.ofEpochSecond(it).atZone(ZoneOffset.UTC).toLocalDate() }

    fun parseTimestampDateTime(value: String, zone: ZoneId): LocalDateTime? =
        value.trim().toLongOrNull()?.takeIf { it > 0 }?.let { Instant.ofEpochSecond(it).atZone(zone).toLocalDateTime() }

    fun parseTime(value: String): LocalTime? = runCatching {
        val p = value.trim().split(':')
        LocalTime.of(p[0].toInt(), p.getOrElse(1) { "0" }.toInt())
    }.getOrNull()

    /** ISBN-style keyword list of an eztags raw value: `ids|#keywords|#parents|#locales` (gap G11). */
    fun tagKeywords(value: String): List<String> {
        val parts = value.split("|#")
        if (parts.size < 4 || parts.size % 4 != 0) return emptyList()
        val n = parts.size / 4
        if (!parts.subList(0, n).all { it.toIntOrNull() != null }) return emptyList()
        return parts.subList(n, 2 * n)
    }

    /**
     * The string form of a field as the core REST contract delivers it (`Content.fields`), for the editor to start
     * from. Rich text answers html (the editor converts it to its markup); images and files answer "" (a new upload
     * replaces them; their current value is shown as a preview).
     */
    fun initialValue(datatype: String, json: JsonElement?, zone: ZoneId = ZoneId.systemDefault()): String {
        if (json == null || json is JsonNull) return ""
        return when (kind(datatype)) {
            EditorKind.Boolean -> boolean(json.bool ?: false)
            EditorKind.Date -> json.long?.toString() ?: json.str?.let { s -> parseIsoInstant(s)?.epochSecond?.toString()
                ?: runCatching { date(LocalDate.parse(s.take(10))) }.getOrNull() } ?: ""
            EditorKind.DateTime -> json.long?.toString() ?: json.str?.let { parseIsoInstant(it)?.epochSecond?.toString() } ?: ""
            EditorKind.Time -> json.str?.let { s -> parseTime(s)?.let(::time) } ?: ""
            EditorKind.RichText -> json["html"].str ?: json.str ?: ""
            EditorKind.Url -> if (json is JsonObject) url(json["url"].str ?: "", json["text"].str) else json.str ?: ""
            EditorKind.Selection -> if (json is JsonArray) selection(json.mapNotNull { it["name"].str ?: it.str }) else json.str ?: ""
            EditorKind.Relation -> (json["id"].int ?: json.int)?.toString() ?: ""
            EditorKind.RelationList -> if (json is JsonArray) relationList(json.mapNotNull { it["id"].int ?: it.int }) else json.str ?: ""
            EditorKind.Keywords -> if (json is JsonArray) keywords(json.mapNotNull { it.str }) else json["keywords"].arr.mapNotNull { it.str }
                .takeIf { it.isNotEmpty() }?.let(::keywords) ?: json.str ?: ""
            EditorKind.Country -> if (json is JsonArray) countries(json.mapNotNull { it["alpha2"].str ?: it["code"].str ?: it.str }) else json.str ?: ""
            EditorKind.Authors -> if (json is JsonArray) authors(json.mapIndexed { i, a -> Author(a["name"].str ?: "", a["email"].str ?: "", a["id"].int ?: i) }) else json.str ?: ""
            EditorKind.MapLocation -> if (json is JsonObject) {
                val lat = json["latitude"].str?.toDoubleOrNull(); val lon = json["longitude"].str?.toDoubleOrNull()
                if (lat == null || lon == null) "" else mapLocation(lat, lon, json["address"].str ?: "")
            } else json.str ?: ""
            EditorKind.Price -> if (json is JsonObject) {
                val amount = json["price"].str ?: json["value"].str ?: ""
                if (amount.isEmpty()) "" else price(amount, json["vatTypeId"].int ?: json["vatType"]["id"].int ?: 1,
                    json["vatIncluded"].bool ?: json["isVatIncluded"].bool ?: true)
            } else json.str ?: ""
            EditorKind.Matrix -> if (json is JsonObject) matrix(json["rows"].arr.map { r ->
                (r["columns"] ?: r).let { c -> if (c is JsonArray) c.map { it.str ?: "" } else (c as? JsonObject)?.values?.map { it.str ?: "" }.orEmpty() }
            }) else json.str ?: ""
            EditorKind.Image, EditorKind.File, EditorKind.Media -> ""
            else -> when (json) {
                is JsonPrimitive -> json.str ?: ""
                else -> json.toString()
            }
        }
    }

    fun parseIsoInstant(s: String): Instant? = runCatching { OffsetDateTime.parse(s).toInstant() }.getOrNull()
        ?: runCatching { Instant.parse(s) }.getOrNull()

    val isoDate: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE
}
