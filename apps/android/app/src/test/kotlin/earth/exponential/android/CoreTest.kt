// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.AppError
import earth.exponential.android.core.BuildInfo
import earth.exponential.android.core.Pkce
import earth.exponential.android.core.Route
import earth.exponential.android.data.Capabilities
import earth.exponential.android.data.AppMode
import earth.exponential.android.data.GraphQLDocuments
import earth.exponential.android.core.AppJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PkceTest {
    @Test fun rfc7636TestVector() {
        assertEquals("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", Pkce.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"))
    }

    @Test fun verifierIs64UnreservedCharacters() {
        val v = Pkce.verifier()
        assertEquals(64, v.length)
        assertTrue(v.all { it.isLetterOrDigit() || it in "-._~" })
    }

    @Test fun stateIs32BytesBase64Url() {
        val s = Pkce.state()
        assertEquals(43, s.length)
        assertFalse(s.contains('=') || s.contains('+') || s.contains('/'))
    }

    @Test fun authorizeUrlCarriesEveryParameter() {
        val url = Pkce.authorizeUrl("https://demo.exponential.earth/", "exponential-app", "earth.exponential.app:/oauth/callback", "st", "ch")
        assertEquals(
            "https://demo.exponential.earth/oauth/authorize?response_type=code&client_id=exponential-app" +
                "&redirect_uri=earth.exponential.app%3A%2Foauth%2Fcallback&state=st&code_challenge=ch&code_challenge_method=S256",
            url,
        )
    }
}

class RouteTest {
    private val cases = mapOf(
        "/" to Route.Home,
        "/s/demo" to Route.Site("demo"),
        "/browse" to Route.Browse(null),
        "/browse/97" to Route.Browse(97),
        "/content/168" to Route.ContentById(168),
        "/location/170" to Route.LocationById(170),
        "/path/recipes/power-up-smoothie" to Route.Path("/recipes/power-up-smoothie"),
        "/search?q=smoothie&classes=ng_recipe,article" to Route.Search("smoothie", listOf("ng_recipe", "article")),
        "/saved" to Route.Saved,
        "/edit/drafts" to Route.Drafts,
        "/edit/new?parent=2&class=article" to Route.NewContent(2, "article"),
        "/edit/media" to Route.Media,
        "/edit/57/3?language=eng-GB" to Route.Edit(57, 3, "eng-GB"),
        "/edit/57/current" to Route.Edit(57, null, null),
        "/edit/57/versions" to Route.ObjectTab(57, Route.Tab.Versions),
        "/edit/57/locations" to Route.ObjectTab(57, Route.Tab.Locations),
        "/edit/57/translations" to Route.ObjectTab(57, Route.Tab.Translations),
        "/admin" to Route.Admin(Route.AdminScreen.Dashboard),
        "/admin/approvals" to Route.Admin(Route.AdminScreen.Approvals),
        "/admin/notifications" to Route.Admin(Route.AdminScreen.Notifications),
        "/admin/users" to Route.Admin(Route.AdminScreen.Users),
        "/admin/cache" to Route.Admin(Route.AdminScreen.Cache),
        "/admin/system" to Route.Admin(Route.AdminScreen.System),
        "/settings" to Route.Settings,
        "/signin" to Route.SignIn,
        "/about" to Route.About,
        "/add-site?url=https%3A%2F%2Fwww.example.com" to Route.AddSite("https://www.example.com"),
    )

    @Test fun everyRouteOfSpec33Parses() {
        for ((path, route) in cases) assertEquals(path, route, Route.parse(path))
    }

    @Test fun routesRoundTrip() {
        for ((_, route) in cases) assertEquals(route, Route.parse(route.path()))
    }

    @Test fun deepLinksWithTheAppScheme() {
        assertEquals(Route.Browse(2), Route.parse("earth.exponential.app.android://browse/2"))
        assertEquals(Route.Edit(12, null, null), Route.parse("earth.exponential.app.android://edit/12/current"))
        assertEquals(Route.About, Route.parse("earth.exponential.app.android:/about"))
    }

    @Test fun oauthCallbackOfTheSharedScheme() {
        assertEquals(Route.OAuthCallback("abc", "xyz", null), Route.parse("earth.exponential.app:/oauth/callback?code=abc&state=xyz"))
        assertEquals(Route.OAuthCallback(null, "s", "access_denied"), Route.parse("earth.exponential.app:/oauth/callback?error=access_denied&state=s"))
        assertEquals(Route.OAuthCallback("c", "s", null), Route.parse("https://app.exponential.earth/android/oauth/callback?code=c&state=s"))
    }

    @Test fun shareLinksOfAKnownSite() {
        assertEquals("/recipes/power-up-smoothie", Route.sitePath("https://demo.exponential.earth/recipes/power-up-smoothie", listOf("https://demo.exponential.earth")))
        assertEquals(null, Route.sitePath("https://other.example.com/x", listOf("https://demo.exponential.earth")))
    }

    @Test fun unknownRoutesAreNull() {
        assertEquals(null, Route.parse("/nowhere/at/all"))
    }
}

class AppConfigTest {
    private val config = AppConfig.parse(TestFiles.text("config/app.config.json"))

    @Test fun repositoryConfigurationParses() {
        assertEquals("Exponential", config.app.name)
        assertEquals("https://doc.exponential.earth", config.support.docsUrl)
        assertEquals("https://se7enxweb.github.io/exponential-app/", config.support.flutterWebUrl)
        assertEquals("https://se7enxweb.github.io/exponential-app/web/", config.support.webAppUrl)
        assertEquals("https://se7enxweb.github.io/exponential-app/web/about", config.support.webAppAboutUrl)
        assertEquals("demo", config.sites.default)
        assertTrue(config.sites.list.any { it.baseUrl == "https://demo.exponential.earth" })
    }

    @Test fun androidIdentityDefaults() {
        assertEquals("earth.exponential.app.android", config.androidApplicationId)
        assertEquals("earth.exponential.app.android", config.deepLinkScheme)
        assertEquals("Exponential for Android", config.androidDisplayName)
        assertEquals("earth.exponential.app:/oauth/callback", config.oauthRedirectUri)
    }

    @Test fun missingKeysTakeDefaultsAndUnknownKeysAreIgnored() {
        val c = AppConfig.parse("""{"app":{"name":"Acme"},"unknown":{"x":1},"android":{"applicationId":"com.acme.app"}}""")
        assertEquals("Acme", c.app.name)
        assertEquals("https://doc.exponential.earth", c.support.docsUrl)
        assertEquals("com.acme.app", c.androidApplicationId)
        assertEquals("Acme for Android", c.androidDisplayName)
        assertTrue(c.modes.admin)
    }

    @Test fun readerOnlyBrand() {
        val c = AppConfig.parse("""{"modes":{"reader":true,"editor":false,"admin":false}}""")
        val caps = Capabilities(userId = 14, anonymous = false, graphQL = true, featureSets = setOf("health"))
        assertEquals(listOf(AppMode.Reader), caps.modes(c.modes))
    }
}

class BuildInfoTest {
    @Test fun copyrightLineMatchesTheKernel() {
        val b = BuildInfo.parse("""{"version":"0.1.0","line":"0.1","branch":"main","commit":"a1b2c3d","tag":null,"released":"2026-12-16","buildDate":"2026-12-16T15:04:05Z","contributors":["7x"]}""")
        assertEquals("Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors", b.copyright(AppConfig()))
        assertEquals("0.1 · main · a1b2c3d", b.branchVersion)
        assertEquals(null, b.tag)
    }
}

class AppErrorTest {
    @Test fun httpStatusesMapToTheSpecWording() {
        assertEquals(AppError.Unauthorized, AppError.fromStatus(401, "invalid_token", null, null))
        assertEquals(AppError.Forbidden, AppError.fromStatus(403, null, null, null))
        assertEquals(AppError.NotFound, AppError.fromStatus(404, null, null, null))
        assertEquals(AppError.Disabled, AppError.fromStatus(404, "disabled", null, null))
        assertEquals(AppError.RateLimited(12), AppError.fromStatus(429, null, null, 12))
        assertEquals(AppError.Server(503, "r-1"), AppError.fromStatus(503, null, "r-1", null))
        assertTrue(AppError.fromStatus(409, null, null, null) is AppError.Conflict)
    }

    @Test fun graphQLCodesMapToTheSpecWording() {
        assertEquals(AppError.Forbidden, AppError.fromGraphQL("FORBIDDEN", "x", null, null))
        assertEquals(AppError.BadInput("title", "The field title is required."), AppError.fromGraphQL("BAD_USER_INPUT", "The field title is required.", "title", null))
        assertTrue(AppError.fromGraphQL("CONFLICT", "newer", null, null) is AppError.Conflict)
        assertEquals(AppError.Disabled, AppError.fromGraphQL("MUTATIONS_DISABLED", null, null, null))
    }
}

class GraphQLDocumentsTest {
    @Test fun everySharedOperationIsFound() {
        val source = listOf("content", "locations", "media", "session").joinToString("\n") { TestFiles.text("contract/graphql/$it.graphql") }
        val docs = GraphQLDocuments(source)
        for (name in listOf("ContentVersion", "CreateContent", "UpdateContent", "UpdateDraft", "TranslateContent", "PublishDraft", "DiscardDraft",
            "CreatePreviewToken", "AddLocation", "MoveContent", "HideContent", "RevealContent", "DeleteLocation", "RestoreContent", "UploadImage", "Session")) {
            val op = docs.operation(name)
            assertNotNull(name, op)
            assertTrue(op!!.contains(name))
        }
        assertTrue(docs.operation("UploadImage")!!.startsWith("mutation UploadImage"))
    }
}

class CapabilitiesTest {
    @Test fun anonymousSeesOnlyReader() {
        val caps = Capabilities().applySession(AppJson.parseToJsonElement(
            """{"currentUser":{"id":10,"login":"anonymous","name":"Anonymous","anonymous":true},"siteaccess":{"name":"site","languages":["eng-US"],"rootNodeId":2},"translations":[]}""",
        ))
        assertEquals(listOf(AppMode.Reader), caps.modes(AppConfig.Modes()))
        assertEquals(2, caps.rootNodeId)
    }

    @Test fun accessCheckDecidesEditorAndAdmin() {
        val caps = Capabilities(userId = 14, anonymous = false, graphQL = true)
            .applyOperations(AppJson.parseToJsonElement("""{"sets":[{"set":"access"},{"set":"editorial"}]}"""))
            .applyAccess(AppJson.parseToJsonElement("""{"items":[{"module":"content","function":"edit","access":"limited"},{"module":"setup","function":"managecache","access":"no"},{"module":"user","function":"read","access":"no"},{"module":"setup","function":"system_info","access":"no"}]}"""))
        assertTrue(caps.editorAvailable)
        assertTrue(caps.adminAvailable) // the editorial set is an admin set
        assertEquals(listOf(AppMode.Reader, AppMode.Editor, AppMode.Admin), caps.modes(AppConfig.Modes()))
        assertEquals(listOf(AppMode.Reader, AppMode.Editor), caps.modes(AppConfig.Modes(admin = false)))
    }
}
