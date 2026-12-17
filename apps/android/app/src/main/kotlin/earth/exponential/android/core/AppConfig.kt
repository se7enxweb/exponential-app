// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

import kotlinx.serialization.Serializable

/**
 * The white-label configuration (spec 14), read from config/app.config.json, which the build copies into the
 * assets. Missing keys take the defaults below, which are the spec's defaults; unknown keys are ignored.
 */
@Serializable
data class AppConfig(
    val app: App = App(),
    val support: Support = Support(),
    val brand: Brand = Brand(),
    val sites: Sites = Sites(),
    val modes: Modes = Modes(),
    val features: Features = Features(),
    val media: Media = Media(),
    val locales: List<String> = listOf("en", "de"),
    val defaultLocale: String = "en",
    val android: AndroidApp = AndroidApp(),
) {
    @Serializable
    data class App(
        val name: String = "Exponential",
        val shortName: String = "Exponential",
        val bundleId: String = "earth.exponential.app",
        val urlScheme: String = "earth.exponential.app",
        val webOrigin: String = "https://app.exponential.earth",
        val supportUrl: String = "https://exponential.earth/support",
        val privacyUrl: String = "https://github.com/se7enxweb/exponential-app/blob/main/docs/privacy.md",
        val sourceUrl: String = "https://github.com/se7enxweb/exponential-app",
        val copyrightHolder: String = "Exponential Foundation and 7x",
        val copyrightStartYear: Int = 1998,
    )

    @Serializable
    data class Support(
        val forumUrl: String = "https://share.exponential.earth",
        val wikiUrl: String = "https://ezpedia.exponential.earth",
        val issuesUrl: String = "https://github.com/se7enxweb/exponential-app/issues",
        val commercialUrl: String = "https://se7enx.com",
        val websiteUrl: String = "https://exponential.earth",
        val docsUrl: String = "https://doc.exponential.earth",
        val headlessGuideUrl: String = "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md",
        val oauthGuideUrl: String = "https://doc.exponential.earth/exphelp/viewer/headless/authentication.md",
        val flutterWebUrl: String = "https://se7enxweb.github.io/exponential-app/",
        val webAppUrl: String = "https://se7enxweb.github.io/exponential-app/web/",
        val webAppAboutUrl: String = "https://se7enxweb.github.io/exponential-app/web/about",
    )

    @Serializable
    data class Brand(
        val primary: String = "#F15A28",
        val secondary: String = "#1F5FD6",
        val fontFamily: String? = null,
    )

    @Serializable
    data class SiteEntry(
        val id: String,
        val name: String,
        val baseUrl: String,
        val siteaccess: String? = null,
        val oauth: OAuth? = null,
    )

    @Serializable
    data class OAuth(val clientId: String = "exponential-app")

    @Serializable
    data class Sites(
        val default: String? = "demo",
        val allowUserSites: Boolean = true,
        val list: List<SiteEntry> = listOf(
            SiteEntry("demo", "Exponential Demo", "https://demo.exponential.earth", null, OAuth()),
        ),
    )

    @Serializable
    data class Modes(val reader: Boolean = true, val editor: Boolean = true, val admin: Boolean = true)

    @Serializable
    data class Features(
        val offline: Boolean = true,
        val bookmarks: Boolean = true,
        val share: Boolean = true,
        val requireAltText: Boolean = true,
    )

    @Serializable
    data class Media(
        val defaultParentLocationId: Int? = null,
        val imageAlias: String = "large",
        val thumbnailAlias: String = "small",
    )

    /** The native Android app's own store identity (spec 14, object `android`); null values take the defaults. */
    @Serializable
    data class AndroidApp(
        val applicationId: String? = null,
        val deepLinkScheme: String? = null,
        val displayName: String? = null,
    )

    /** Android application id: `android.applicationId`, else `app.bundleId + ".android"`. */
    val androidApplicationId: String get() = android.applicationId ?: "${app.bundleId}.android"

    /** Scheme of the app's own deep links (spec 3.3), separate from the shared sign-in scheme. */
    val deepLinkScheme: String get() = android.deepLinkScheme ?: "${app.urlScheme}.android"

    /** Store and launcher name: `android.displayName`, else `app.name + " for Android"`. */
    val androidDisplayName: String get() = android.displayName ?: "${app.name} for Android"

    /** The shared OAuth redirect of every native app (spec 6, G2). */
    val oauthRedirectUri: String get() = "${app.urlScheme}:/oauth/callback"

    companion object {
        fun parse(json: String): AppConfig = AppJson.decodeFromString(serializer(), json)
    }
}
