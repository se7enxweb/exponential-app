// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Text.Json.Nodes;
using Exponential.Core.Auth;
using Exponential.Core.Config;
using Exponential.Core.Content;
using Exponential.Core.Design;
using Exponential.Core.GraphQL;
using Exponential.Core.Json;
using Exponential.Core.Localization;
using Exponential.Core.Net;
using Exponential.Core.Operations;
using Exponential.Core.RichText;
using Exponential.Core.Routing;
using Exponential.Core.Sites;
using Exponential.Core.Storage;
using Xunit;

namespace Exponential.Core.Tests;

public class ConfigTests
{
    [Fact]
    public void EmbeddedConfigHasDefaultsAndWindowsIdentity()
    {
        var c = AppConfig.LoadEmbedded();
        Assert.Equal("Exponential", c.App.Name);
        Assert.Equal("earth.exponential.app.windows", c.Windows.Identity);
        Assert.Equal("Exponential for Windows", c.Windows.DisplayName);
        Assert.Equal("earth.exponential.app.windows", c.Windows.DeepLinkScheme);
        Assert.Equal("earth.exponential.app:/oauth/callback", c.SchemeRedirectUri);
        Assert.Equal("http://127.0.0.1:47913/oauth/callback", c.LoopbackRedirectUri);
        Assert.Contains(c.Sites.List, s => s.Id == "demo");
        Assert.Equal("https://doc.exponential.earth", c.Support.DocsUrl);
        Assert.Equal("https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md", c.Support.HeadlessGuideUrl);
        Assert.Equal("https://doc.exponential.earth/exphelp/viewer/headless/authentication.md", c.Support.OAuthGuideUrl);
        Assert.Equal("https://ezpedia.exponential.earth", c.Support.WikiUrl);
        Assert.Equal("https://se7enxweb.github.io/exponential-app/", c.Support.TryOnlineUrl);
        Assert.Equal("https://se7enxweb.github.io/exponential-app/web/", c.Support.TryWebUrl);
        Assert.Equal("https://se7enxweb.github.io/exponential-app/web/about", c.Support.WebAppAboutUrl);
    }

    [Fact]
    public void MissingKeysTakeDefaultsAndUnknownKeysWarn()
    {
        var c = AppConfig.Parse("""{"app":{"name":"Acme"},"modes":{"admin":false},"surprise":1}""");
        Assert.Equal("Acme", c.App.Name);
        Assert.Equal("Acme for Windows", c.Windows.DisplayName);
        Assert.False(c.Modes.Admin);
        Assert.True(c.Modes.Reader);
        Assert.Single(c.Warnings);
        Assert.Equal("Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors", c.CopyrightLine(2026));
    }

    [Fact]
    public void BuildInfoReadsTheGeneratedFile()
    {
        var b = BuildInfo.Parse("""{"version":"0.1.0","line":"0.1","branch":"main","commit":"a1b2c3d","tag":null,"released":"2026-12-16","buildDate":"2026-12-16T15:04:05Z","contributors":["7x"]}""", "0.0.0");
        Assert.Equal("0.1 · main · a1b2c3d", b.BranchVersion);
        Assert.False(b.IsRelease);
        Assert.Equal(2026, b.BuildYear);
    }
}

public class AuthTests
{
    [Fact]
    public void PkceMatchesTheRfc7636Vector()
    {
        Assert.Equal("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", Pkce.ChallengeOf("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"));
        var p = Pkce.Create();
        Assert.Equal(64, p.Verifier.Length);
        Assert.Matches("^[A-Za-z0-9._~-]+$", p.Verifier);
        Assert.DoesNotContain("=", Pkce.RandomState());
    }

    [Fact]
    public void AuthorizeUrlCarriesPkceAndState()
    {
        var client = new OAuthClient(Fixtures.Demo, "earth.exponential.app:/oauth/callback", new HttpClient());
        var a = client.Begin(new Pkce("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "xyz");
        var q = OAuthClient.ParseQuery(a.Url.Query);
        Assert.StartsWith("https://demo.exponential.earth/oauth/authorize?", a.Url.AbsoluteUri);
        Assert.Equal("code", q["response_type"]);
        Assert.Equal("exponential-app", q["client_id"]);
        Assert.Equal("earth.exponential.app:/oauth/callback", q["redirect_uri"]);
        Assert.Equal("S256", q["code_challenge_method"]);
        Assert.Equal("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", q["code_challenge"]);
        Assert.Equal("xyz", q["state"]);
    }

    [Fact]
    public void CallbackChecksState()
    {
        Assert.Equal("abc", OAuthClient.CodeFromCallback(new Uri("http://127.0.0.1:47913/oauth/callback?code=abc&state=s1"), "s1"));
        var e = Assert.Throws<OAuthException>(() => OAuthClient.CodeFromCallback(new Uri("http://127.0.0.1:47913/oauth/callback?code=abc&state=bad"), "s1"));
        Assert.Equal(OAuthErrorKind.StateMismatch, e.Kind);
        var denied = Assert.Throws<OAuthException>(() => OAuthClient.CodeFromCallback(new Uri("earth.exponential.app:/oauth/callback?error=access_denied"), "s1"));
        Assert.Equal(OAuthErrorKind.Authorization, denied.Kind);
    }

    [Fact]
    public async Task ExchangeAndRefresh()
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_800_000_000);
        var handler = new FakeHandler(_ => FakeHandler.Json("""{"access_token":"A1","refresh_token":"R1","expires_in":3600}"""));
        var client = new OAuthClient(Fixtures.Demo, "x:/cb", new HttpClient(handler), () => now);
        var t = await client.ExchangeAsync("code1", "verifier1");
        Assert.Equal("A1", t.AccessToken);
        Assert.Equal(now.AddSeconds(3600), t.ExpiresAt);
        Assert.Equal("https://demo.exponential.earth/api/auth/v1/oauth/token", handler.Requests[0].Request.RequestUri!.AbsoluteUri);
        Assert.Contains("grant_type=authorization_code", handler.Requests[0].Body);
        Assert.Contains("code_verifier=verifier1", handler.Requests[0].Body);
        Assert.True(t.IsExpired(now.AddSeconds(3550)));
        Assert.False(t.IsExpired(now.AddSeconds(3500)));
    }

    [Fact]
    public async Task FailedRefreshSignsOut()
    {
        var handler = new FakeHandler(_ => FakeHandler.Json("""{"error":"invalid_grant"}""", HttpStatusCode.BadRequest));
        var secrets = new MemorySecretStore();
        var sessions = new SessionManager(secrets, Fixtures.Config, new HttpClient(handler));
        secrets.Write("demo", Credential.FromTokens(new TokenSet("old", "r", DateTimeOffset.UtcNow.AddSeconds(-10))));
        string? signedOut = null;
        sessions.SignedOut += id => signedOut = id;
        Assert.Null(await sessions.BearerAsync(Fixtures.Demo));
        Assert.Equal("demo", signedOut);
        Assert.False(sessions.IsSignedIn(Fixtures.Demo));
    }

    [Fact]
    public void CredentialRoundTrip()
    {
        var c = Credential.FromTokens(new TokenSet("a", "r", DateTimeOffset.FromUnixTimeSeconds(100)), "Anna");
        var back = Credential.Deserialize(c.Serialize())!;
        Assert.Equal("a", back.Bearer);
        Assert.Equal("r", back.OAuth!.RefreshToken);
        Assert.Equal("Anna", back.UserName);
        Assert.Equal("expk_1", Credential.Deserialize(Credential.FromApiKey("expk_1").Serialize())!.Bearer);
    }

    [Fact]
    public void LoopbackIsAPerSiteOptIn()
    {
        var sessions = new SessionManager(new MemorySecretStore(), Fixtures.Config, new HttpClient());
        Assert.Equal("earth.exponential.app:/oauth/callback", sessions.RedirectUriFor(Fixtures.Demo));
        Assert.Equal("http://127.0.0.1:47913/oauth/callback", sessions.RedirectUriFor(Fixtures.Demo with { UseLoopbackRedirect = true }));
    }
}

public class ErrorMappingTests
{
    [Theory]
    [InlineData(401, AppErrorKind.Unauthorized)]
    [InlineData(403, AppErrorKind.Forbidden)]
    [InlineData(404, AppErrorKind.NotFound)]
    [InlineData(409, AppErrorKind.Conflict)]
    [InlineData(429, AppErrorKind.RateLimited)]
    [InlineData(400, AppErrorKind.BadInput)]
    [InlineData(500, AppErrorKind.Server)]
    [InlineData(503, AppErrorKind.Server)]
    public void StatusCodes(int status, AppErrorKind kind) => Assert.Equal(kind, AppException.FromStatus(status, null).Kind);

    [Fact]
    public void ProblemJsonDisabledAndRequestId()
    {
        Assert.Equal(AppErrorKind.Disabled, AppException.FromStatus(404, """{"code":"disabled","title":"x","status":404,"type":"t"}"""u8.ToArray()).Kind);
        Assert.Equal("r-1", AppException.FromStatus(500, """{"code":"internal","requestId":"r-1"}"""u8.ToArray()).RequestId);
    }

    [Theory]
    [InlineData("FORBIDDEN", AppErrorKind.Forbidden)]
    [InlineData("NOT_FOUND", AppErrorKind.NotFound)]
    [InlineData("BAD_USER_INPUT", AppErrorKind.BadInput)]
    [InlineData("CONFLICT", AppErrorKind.Conflict)]
    [InlineData("MUTATIONS_DISABLED", AppErrorKind.Disabled)]
    [InlineData("INTERNAL", AppErrorKind.Server)]
    public void GraphQLCodes(string code, AppErrorKind kind) => Assert.Equal(kind, AppException.FromGraphQL(code, "m", null, null).Kind);

    [Fact]
    public void MessageKeysExistInTheCatalogs()
    {
        foreach (var kind in Enum.GetValues<AppErrorKind>())
        {
            var key = new AppException(kind).MessageKey;
            Assert.True(Strings.Load("en").Has(key), key);
            Assert.True(Strings.Load("de").Has(key), key);
        }
    }
}

public class CacheTests
{
    [Fact]
    public async Task ETagRevalidationAndStaleWhenOffline()
    {
        var cache = new ResponseCache(null);
        var calls = 0;
        var offline = false;
        var (http, handler, _, _) = Fixtures.Http(req =>
        {
            calls++;
            if (offline) throw new HttpRequestException("down");
            if (req.Headers.IfNoneMatch.Count > 0) return new HttpResponseMessage(HttpStatusCode.NotModified);
            return FakeHandler.Json(Fixtures.Read("location-170.json"), etag: "\"v1\"");
        }, cache);
        var api = new ClientContentApi(http, new HttpClient(handler));
        var first = await api.GetLocationAsync(170);
        Assert.False(first.FromCache);
        var second = await api.GetLocationAsync(170);
        Assert.True(second.FromCache);
        Assert.False(second.Stale);
        Assert.Equal("\"v1\"", handler.Requests[1].Request.Headers.IfNoneMatch.First().ToString());
        offline = true;
        var third = await api.GetLocationAsync(170);
        Assert.True(third.Stale);
        Assert.Equal(first.Value.Name, third.Value.Name);
        Assert.Equal(3, calls);
        Assert.NotNull(api.CachedLocation(170));
    }

    [Fact]
    public async Task ClientErrorsMapToTheSpec()
    {
        var (http, handler, _, _) = Fixtures.Http(_ => FakeHandler.Json("""{"type":"t","title":"Disabled","status":404,"code":"disabled"}""", HttpStatusCode.NotFound));
        var api = new ClientContentApi(http, new HttpClient(handler));
        Assert.Equal(AppErrorKind.Disabled, (await Assert.ThrowsAsync<AppException>(() => api.GetLocationAsync(2))).Kind);
        Assert.Contains("/api/content/v1/locations/2", handler.Requests[0].Request.RequestUri!.AbsoluteUri);
    }

    [Fact]
    public async Task SiteaccessGoesWithEveryRead()
    {
        var (http, handler, _, _) = Fixtures.Http(_ => FakeHandler.Json(Fixtures.Read("version.json")));
        var api = new ClientContentApi(http, new HttpClient(new SiteaccessHandler("eng", handler)));
        Assert.Equal("6.0.15stable", (await api.GetVersionAsync()).Value.Kernel);
        Assert.Equal("eng", handler.Requests[0].Request.Headers.GetValues("X-Siteaccess").Single());
    }

    [Fact]
    public void LruEvictsUnpinnedOnly()
    {
        var t = DateTimeOffset.UnixEpoch;
        var cache = new ResponseCache(null, limitBytes: 25, now: () => t = t.AddSeconds(1));
        cache.Store("a", new byte[10], null, false);
        cache.Store("b", new byte[10], null, false);
        cache.SetPinned("a", true);
        cache.Store("c", new byte[10], null, false);
        Assert.NotNull(cache.Lookup("a"));
        Assert.Null(cache.Lookup("b"));
        Assert.NotNull(cache.Lookup("c"));
    }

    [Fact]
    public void SignOutRemovesPrivateEntries()
    {
        var cache = new ResponseCache(null);
        cache.Store("public", new byte[1], null, false);
        cache.Store("private", new byte[1], null, true);
        cache.RemovePrivate();
        Assert.NotNull(cache.Lookup("public"));
        Assert.Null(cache.Lookup("private"));
    }

    [Fact]
    public void OfflineSearchFindsCachedNames()
    {
        var cache = new ResponseCache(null);
        cache.Store("k", new byte[1], null, false, "Healthy eating", "content:136", "fruit and vegetables");
        Assert.Single(cache.SearchLocal("vegetables"));
        Assert.Empty(cache.SearchLocal("bicycle"));
    }
}

public class ContentTests
{
    [Fact]
    public void ParsesTheRecordedLocation()
    {
        var item = ContentItem.From(JsonNode.Parse(Fixtures.Read("location-170.json")))!;
        Assert.Equal(170, item.LocationId);
        Assert.NotEmpty(item.Name);
        Assert.NotEmpty(item.Fields);
        Assert.Contains(item.Fields, f => FieldInterpreter.Interpret(f.Value) is FieldValue.RichText);
    }

    [Fact]
    public void ParsesTheRecordedChildren()
    {
        var page = ContentPage.From(JsonNode.Parse(Fixtures.Read("children-97.json")));
        Assert.NotEmpty(page.Items);
        Assert.All(page.Items, i => Assert.NotNull(i.Location));
        Assert.Equal(new[] { 1, 2, 97 }, page.Items[0].Location!.AncestorIds);
    }

    [Fact]
    public void InterpretsShapes()
    {
        Assert.IsType<FieldValue.Tags>(FieldInterpreter.Interpret(JsonValue.Create("32|#37|#Workout|#Running|#36|#36|#eng-US|#eng-US")));
        Assert.Equal(new[] { "Workout", "Running" }, ((FieldValue.Tags)FieldInterpreter.Interpret(JsonValue.Create("32|#37|#Workout|#Running|#36|#36|#eng-US|#eng-US"))!).Keywords);
        Assert.IsType<FieldValue.Link>(FieldInterpreter.Interpret(JsonValue.Create("https://exponential.earth")));
        Assert.IsType<FieldValue.Date>(FieldInterpreter.Interpret(JsonValue.Create("2018-07-23T03:24:01-07:00")));
        Assert.Null(FieldInterpreter.Interpret(JsonValue.Create("  ")));
        Assert.IsType<FieldValue.Image>(FieldInterpreter.Interpret(JsonNode.Parse("""{"alt":"a","url":"https://x/y.jpg","width":1,"height":1,"mimeType":"image/jpeg","focalPoint":null,"variations":[{"alias":"small","url":"https://x/s.jpg","width":1,"height":1,"mimeType":"image/jpeg"}]}""")));
        Assert.IsType<FieldValue.Relations>(FieldInterpreter.Interpret(JsonNode.Parse("""[{"id":1,"remoteId":"r","classIdentifier":"article","name":"A","mainLocationId":2,"url":null,"href":"h"}]""")));
        Assert.Null(FieldInterpreter.Interpret(JsonValue.Create("x"), "ezpassword"));
        Assert.Equal("Full intro", FieldInterpreter.Humanize("full_intro"));
    }
}

public class FieldEncodingTests
{
    static string Encode(string datatype, Action<EditorValue> set)
    {
        var v = EditorValue.Empty(datatype);
        set(v);
        return v.ToFieldInput("f")!.Value;
    }

    [Fact]
    public void EveryCoreDatatypeHasItsWriteFormat()
    {
        Assert.Equal("Hello", Encode("ezstring", v => v.Text = "Hello"));
        Assert.Equal("Line 1\nLine 2", Encode("eztext", v => v.Text = "Line 1\nLine 2"));
        Assert.Equal("42", Encode("ezinteger", v => v.Integer = 42));
        Assert.Equal("3.5", Encode("ezfloat", v => v.Decimal = 3.5));
        Assert.Equal("3", Encode("ezfloat", v => v.Decimal = 3.0));
        Assert.Equal("1", Encode("ezboolean", v => v.Flag = true));
        Assert.Equal("0", Encode("ezboolean", v => v.Flag = false));
        Assert.Equal("1766000000", Encode("ezdate", v => v.Seconds = 1766000000));
        Assert.Equal("1766000000", Encode("ezdatetime", v => v.Seconds = 1766000000));
        Assert.Equal("13:45", Encode("eztime", v => v.Seconds = 13 * 3600 + 45 * 60));
        Assert.Equal("a@b.de", Encode("ezemail", v => v.Text = "a@b.de"));
        Assert.Equal("https://x.de|X", Encode("ezurl", v => { v.Text = "https://x.de"; v.Label = "X"; }));
        Assert.Equal("https://x.de", Encode("ezurl", v => v.Text = "https://x.de"));
        Assert.Equal("Red|Blue", Encode("ezselection", v => v.List = new() { "Red", "Blue" }));
        Assert.Equal("57", Encode("ezobjectrelation", v => v.Ids = new() { 57 }));
        Assert.Equal("57-58-59", Encode("ezobjectrelationlist", v => v.Ids = new() { 57, 58, 59 }));
        Assert.Equal("a, b, c", Encode("ezkeyword", v => v.List = new() { "a", "b", "c" }));
        Assert.Equal("NO,DE", Encode("ezcountry", v => v.List = new() { "NO", "DE" }));
        Assert.Equal("Ann|a@b.de|1&Bob||", Encode("ezauthor", v => v.Rows = new() { new() { "Ann", "a@b.de", "1" }, new() { "Bob" } }));
        Assert.Equal("1|#59.9|#10.75|#Oslo", Encode("ezgmaplocation", v => { v.Latitude = 59.9; v.Longitude = 10.75; v.Text = "Oslo"; }));
        Assert.Equal("100|1|1", Encode("ezprice", v => { v.Decimal = 100; v.Integer = 1; v.Flag = true; }));
        Assert.Equal("a|b&c|d", Encode("ezmatrix", v => v.Rows = new() { new() { "a", "b" }, new() { "c", "d" } }));
    }

    [Fact]
    public void RichTextIsWrittenAsHtml()
    {
        var v = EditorValue.Empty("ezxmltext");
        v.Text = "## Title\n\nSome **bold** and *it* with [a link](https://x.de)\n\n- one\n- two";
        var input = v.ToFieldInput("body")!;
        Assert.Equal("HTML", input.Format);
        Assert.Equal("<h2>Title</h2>\n<p>Some <strong>bold</strong> and <em>it</em> with <a href=\"https://x.de\">a link</a></p>\n<ul><li>one</li><li>two</li></ul>", input.Value);
    }

    [Fact]
    public void FileWithoutNewUploadIsNotWritten()
    {
        Assert.Null(EditorValue.Empty("ezimage").ToFieldInput("image"));
        var v = EditorValue.Empty("ezimage");
        v.Upload = new PendingUpload("a.jpg", "image/jpeg", "/tmp/a.jpg");
        v.Text = "A cat";
        var input = v.ToFieldInput("image")!;
        Assert.Equal("A cat", input.Value);
        Assert.Null(input.ToJson()["upload"]);
        Assert.True(input.ToJson().ContainsKey("upload"));
    }

    [Fact]
    public void ReadsStoredValues()
    {
        Assert.Equal(new[] { "Red", "Blue" }, EditorValue.From(JsonValue.Create("Red|Blue"), "ezselection").List);
        Assert.Equal(new[] { 57, 58 }, EditorValue.From(JsonValue.Create("57-58"), "ezobjectrelationlist").Ids);
        Assert.Equal(13 * 3600 + 45 * 60, EditorValue.From(JsonValue.Create("13:45"), "eztime").Seconds);
        Assert.Equal("Bold **x**", EditorValue.From(JsonNode.Parse("""{"html":"<p>Bold <strong>x</strong></p>","text":"","xml":null,"links":[]}"""), "ezxmltext").Text);
    }

    [Fact]
    public void NewDraftsGetAnAppRemoteId()
    {
        var d = LocalDraft.New("demo", 2, "article", "Article", "eng-GB");
        Assert.StartsWith("app-", d.RemoteId);
        Assert.True(d.LocalOnly);
    }
}

public class GraphQLTests
{
    [Fact]
    public void FindsTheSharedOperations()
    {
        foreach (var op in new[] { "Session", "ContentVersion", "CreateContent", "UpdateContent", "UpdateDraft", "TranslateContent", "PublishDraft",
                     "DiscardDraft", "CreatePreviewToken", "AddLocation", "MoveContent", "HideContent", "RevealContent", "DeleteLocation", "UploadImage" })
            Assert.NotNull(GraphQLDocuments.Operation(op));
        Assert.StartsWith("mutation PublishDraft", GraphQLDocuments.Operation("PublishDraft"));
        Assert.Null(GraphQLDocuments.Operation("Nope"));
    }

    [Fact]
    public async Task MutationErrorsMapAndAreNotRetried()
    {
        var (http, handler, _, secrets) = Fixtures.Http(_ =>
            FakeHandler.Json("""{"errors":[{"message":"Newer version","extensions":{"code":"CONFLICT"}}],"data":null}"""));
        secrets.Write("demo", Credential.FromApiKey("expk_x"));
        var gql = new GraphQLClient(http, new HttpClient(handler));
        var e = await Assert.ThrowsAsync<AppException>(() => new ContentWriter(gql).PublishDraftAsync(1, 2, 1));
        Assert.Equal(AppErrorKind.Conflict, e.Kind);
        Assert.Single(handler.Requests);
        Assert.Equal("Bearer expk_x", handler.Requests[0].Request.Headers.Authorization!.ToString());
        var body = JsonNode.Parse(handler.Requests[0].Body!)!;
        Assert.Equal("PublishDraft", body.Str("operationName"));
        Assert.Equal(1, body["variables"]!["expectedVersion"]!.GetValue<int>());
    }

    [Fact]
    public async Task UploadsAreMultipart()
    {
        var (http, handler, _, _) = Fixtures.Http(_ => FakeHandler.Json("""{"data":{"uploadImage":{"status":"PUBLISHED","contentId":9,"nodeId":10,"version":1}}}"""));
        var gql = new GraphQLClient(http, new HttpClient(handler));
        var r = await new ContentWriter(gql).UploadImageAsync(new byte[] { 1, 2, 3 }, "a.png", "image/png", 51, "A", "Alt", null);
        Assert.True(r.IsPublished);
        Assert.Equal(10, r.NodeId);
        var body = handler.Requests[0].Body!;
        Assert.Contains("name=\"operations\"", body);
        Assert.Contains("name=\"map\"", body);
        Assert.Contains("{\"0\":[\"variables.file\"]}", body);
        Assert.Contains("filename=\"a.png\"", body);
    }
}

public class CapabilityTests
{
    static SiteCapabilities SignedIn => new SiteCapabilities().ApplySession(JsonNode.Parse(
        """{"currentUser":{"id":14,"login":"anna","name":"Anna","anonymous":false},"siteaccess":{"name":"site","languages":["eng-GB"],"rootNodeId":2},"translations":[{"code":"eng-GB","name":"English"}]}"""));

    [Fact]
    public void ReaderOnlyWhenAnonymous()
    {
        var anon = new SiteCapabilities().ApplySession(JsonNode.Parse("""{"currentUser":{"id":10,"name":"Anonymous","anonymous":true}}"""));
        Assert.Equal(new[] { AppMode.Reader }, anon.AvailableModes(Fixtures.Config.Modes));
    }

    [Fact]
    public void EditorWithGraphQLAndAdminWithASet()
    {
        Assert.Equal(new[] { AppMode.Reader, AppMode.Editor }, SignedIn.AvailableModes(Fixtures.Config.Modes));
        var withHealth = SignedIn.ApplyOperations(JsonNode.Parse("""{"sets":[{"set":"health"}]}"""));
        Assert.Equal(new[] { AppMode.Reader, AppMode.Editor, AppMode.Admin }, withHealth.AvailableModes(Fixtures.Config.Modes));
        Assert.Equal(new[] { AppMode.Reader, AppMode.Editor }, withHealth.AvailableModes(new AppConfig.ModesConfig(true, true, false)));
    }

    [Fact]
    public void AccessCheckDecides()
    {
        var c = SignedIn.ApplyOperations(JsonNode.Parse("""{"sets":[{"set":"access"}]}"""))
            .ApplyAccessCheck(JsonNode.Parse("""{"items":[{"module":"content","function":"create","access":"no"},{"module":"content","function":"edit","access":"no"},{"module":"setup","function":"managecache","access":"limited"}]}"""));
        Assert.Equal(new[] { AppMode.Reader, AppMode.Admin }, c.AvailableModes(Fixtures.Config.Modes));
    }

    [Fact]
    public void HealthAndSummary()
    {
        Assert.True(AdminService.HealthIsOk(JsonNode.Parse("""{"status":"ok"}""")));
        Assert.False(AdminService.HealthIsOk(JsonNode.Parse("""{"checks":[{"name":"db","ok":true},{"name":"search","ok":false}]}""")));
        var s = AdminService.DiagnosticSummary(Fixtures.Demo, ApiVersionInfo.From(JsonNode.Parse(Fixtures.Read("version.json"))),
            JsonNode.Parse("""{"checks":[{"name":"db","ok":true}]}"""), new[] { "health", "cache" }, "0.1.0");
        Assert.Contains("Kernel: 6.0.15stable", s);
        Assert.Contains("Feature sets: cache, health", s);
        Assert.Contains("Check db: ok", s);
        Assert.Equal(12, AdminService.PublishedTotal(JsonNode.Parse("""{"days":[{"count":5},{"count":7}]}""")));
    }
}

public class RichTextTests
{
    [Fact]
    public void ParsesTheSupportedTags()
    {
        var blocks = RichTextParser.Parse("<h2>Title</h2><p>A <strong>b</strong> <em>i</em> <a href=\"/x\">link</a><br/>next</p>"
            + "<ul><li>one</li><li>two</li></ul><blockquote><p>q</p></blockquote><pre>code\n  x</pre>"
            + "<table><tr><th>h</th></tr><tr><td>c</td></tr></table><figure><img src=\"/i.jpg\" alt=\"alt\"/><figcaption>cap</figcaption></figure><hr/><custom>text</custom>");
        Assert.IsType<RichBlock.Heading>(blocks[0]);
        var p = Assert.IsType<RichBlock.Paragraph>(blocks[1]);
        Assert.Contains(p.Inlines, i => i.Style.HasFlag(InlineStyle.Bold) && i.Text == "b");
        Assert.Contains(p.Inlines, i => i.Link == "/x");
        Assert.Contains(p.Inlines, i => i.Text == "\n");
        Assert.Equal(2, Assert.IsType<RichBlock.ListBlock>(blocks[2]).Items.Count);
        Assert.IsType<RichBlock.Quote>(blocks[3]);
        Assert.Equal("code\n  x", Assert.IsType<RichBlock.Code>(blocks[4]).Text);
        Assert.True(Assert.IsType<RichBlock.Table>(blocks[5]).HasHeader);
        var img = Assert.IsType<RichBlock.Image>(blocks[6]);
        Assert.Equal("cap", img.Caption);
        Assert.IsType<RichBlock.Rule>(blocks[7]);
        Assert.Equal("text", string.Concat(Assert.IsType<RichBlock.Paragraph>(blocks[8]).Inlines.Select(i => i.Text)));
    }

    [Fact]
    public void MarkupRoundTrip()
    {
        const string markup = "## Title\n\nSome **bold** text\n\n1. a\n2. b\n\n> quoted";
        Assert.Equal(markup, RichTextMarkup.FromHtml(RichTextMarkup.ToHtml(markup)));
        Assert.Equal("&lt;script&gt;", RichTextMarkup.InlineHtml("<script>"));
        Assert.DoesNotContain("javascript", RichTextMarkup.InlineHtml("[x](javascript:alert(1))").Replace("[x](javascript:alert(1))", ""));
    }

    [Fact]
    public void ToolbarWrapsTheSelection()
    {
        var (text, start, length) = RichTextMarkup.Apply("make this bold", 10, 4, "bold");
        Assert.Equal("make this **bold**", text);
        Assert.Equal(12, start);
        Assert.Equal(4, length);
        Assert.Equal("## Title", RichTextMarkup.Apply("Title", 0, 0, "heading").Text);
    }

    [Fact]
    public void RecordedRichTextRenders()
    {
        var item = ContentItem.From(JsonNode.Parse(Fixtures.Read("location-170.json")))!;
        var rich = item.Fields.Select(f => FieldInterpreter.Interpret(f.Value)).OfType<FieldValue.RichText>().First();
        Assert.NotEmpty(RichTextParser.Parse(rich.Html));
    }
}

public class RouteTests
{
    [Theory]
    [InlineData("/", typeof(Route.Home))]
    [InlineData("/s/demo", typeof(Route.Site))]
    [InlineData("/browse", typeof(Route.Browse))]
    [InlineData("/browse/97", typeof(Route.Browse))]
    [InlineData("/content/57", typeof(Route.Content))]
    [InlineData("/location/170", typeof(Route.Location))]
    [InlineData("/path/fitness/running", typeof(Route.AliasPath))]
    [InlineData("/search?q=run&classes=article,blog_post", typeof(Route.Search))]
    [InlineData("/saved", typeof(Route.Saved))]
    [InlineData("/edit/drafts", typeof(Route.Drafts))]
    [InlineData("/edit/new?parent=2&class=article", typeof(Route.NewContent))]
    [InlineData("/edit/57/3?language=ger-DE", typeof(Route.Edit))]
    [InlineData("/edit/57/current?language=eng-GB", typeof(Route.Edit))]
    [InlineData("/edit/media", typeof(Route.Media))]
    [InlineData("/edit/57/versions", typeof(Route.Versions))]
    [InlineData("/edit/57/locations", typeof(Route.Locations))]
    [InlineData("/edit/57/translations", typeof(Route.Translations))]
    [InlineData("/signin", typeof(Route.SignIn))]
    [InlineData("/add-site?url=https%3A%2F%2Fdemo.exponential.earth", typeof(Route.AddSite))]
    [InlineData("/admin", typeof(Route.Admin))]
    [InlineData("/admin/cache", typeof(Route.Admin))]
    [InlineData("/settings", typeof(Route.Settings))]
    [InlineData("/about", typeof(Route.About))]
    [InlineData("/oauth/callback", typeof(Route.OAuthCallback))]
    public void RoundTrips(string path, Type type)
    {
        var r = Route.ParsePath(path)!;
        Assert.IsType(type, r);
        Assert.Equal(path, r.ToPath());
    }

    [Fact]
    public void DeepLinksUseTheWindowsScheme()
    {
        var r = Route.Parse(new Uri("earth.exponential.app.windows:/browse/97"), new[] { "earth.exponential.app.windows" });
        Assert.Equal(new Route.Browse(97), r);
        Assert.Null(Route.Parse(new Uri("https://x/browse/97"), new[] { "earth.exponential.app.windows" }));
        Assert.Null(Route.ParsePath("/admin/nope"));
        Assert.Equal(new Route.Edit(57, null, null), Route.ParsePath("/edit/57"));
        Assert.Equal(new Route.AddSite("https://demo.exponential.earth"), Route.ParsePath("/add-site?url=https%3A%2F%2Fdemo.exponential.earth"));
    }
}

public class SiteTests
{
    [Theory]
    [InlineData("demo.exponential.earth", "https://demo.exponential.earth/")]
    [InlineData("https://Demo.Exponential.Earth/de/?x=1#y", "https://demo.exponential.earth/de")]
    [InlineData("http://demo.exponential.earth", null)]
    [InlineData("not a url", null)]
    [InlineData("localhost", "https://localhost/")]
    public void NormalizesAddresses(string input, string? expected)
        => Assert.Equal(expected, SiteDescriptor.NormalizeBaseUrl(input)?.AbsoluteUri);

    [Fact]
    public void ProbeClassifies()
    {
        var b = new Uri("https://x.de");
        Assert.Equal(SiteProbeOutcome.Ok, SiteProbe.Classify(200, System.Text.Encoding.UTF8.GetBytes(Fixtures.Read("version.json")), null, b).Outcome);
        Assert.Equal(SiteProbeOutcome.ApiDisabled, SiteProbe.Classify(404, """{"code":"disabled"}"""u8.ToArray(), null, b).Outcome);
        Assert.Equal(SiteProbeOutcome.TooOld, SiteProbe.Classify(404, """{"error_message":"Not Found"}"""u8.ToArray(), null, b).Outcome);
        Assert.Equal(SiteProbeOutcome.NotExponential, SiteProbe.Classify(404, "<html>"u8.ToArray(), null, b).Outcome);
    }

    [Fact]
    public void UrlsOfASite()
    {
        var s = Fixtures.Demo with { BaseUrl = new Uri("https://x.de/sub") };
        Assert.Equal("https://x.de/api/content/v1/health/status", s.OperationUrl("health/status").AbsoluteUri);
        Assert.Equal("https://x.de/api/graphql", s.GraphQLUrl.AbsoluteUri);
        Assert.Equal("https://x.de/sub/oauth/authorize", s.AuthorizeUrl.AbsoluteUri);
        Assert.Equal("x-de-sub", SiteDescriptor.Slug(s.BaseUrl));
    }
}

public class LocalizationTests
{
    [Fact]
    public void GermanHasEveryEnglishKey()
    {
        var en = Strings.Load("en");
        var de = Strings.Load("de");
        var missing = en.Keys.Where(k => !de.Keys.Contains(k)).ToList();
        Assert.True(missing.Count == 0, "Missing in German: " + string.Join(", ", missing));
    }

    [Fact]
    public void Placeholders()
    {
        Assert.Equal("Signed in as Anna", Strings.Load("en").Get("signedInAs", ("name", "Anna")));
        Assert.Equal("Angemeldet als Anna", Strings.Load("de-DE").Get("signedInAs", ("name", "Anna")));
        Assert.Equal("missingKey", Strings.Load("en")["missingKey"]);
        var c = System.Globalization.CultureInfo.InvariantCulture;
        Assert.Equal("1 item", Strings.Format("{n, plural, one{# item} other{# items}}", new Dictionary<string, object?> { ["n"] = 1 }, c));
        Assert.Equal("3 items", Strings.Format("{n, plural, one{# item} other{# items}}", new Dictionary<string, object?> { ["n"] = 3 }, c));
        Assert.Equal("none", Strings.Format("{n, plural, =0{none} other{# items}}", new Dictionary<string, object?> { ["n"] = 0 }, c));
    }

    [Fact]
    public void WindowsOverlayReplacesFlutterBuildSteps()
    {
        Assert.Contains("apps/windows", Strings.Load("en")["aboutBuildOwnBody"]);
        Assert.Contains("apps/windows", Strings.Load("de")["aboutBuildOwnBody"]);
    }
}

public class DesignTests
{
    [Fact]
    public void TokenPairsMeetContrast()
    {
        var t = DesignTokens.LoadEmbedded();
        foreach (var scheme in new[] { t.Light, t.Dark })
        {
            Assert.True(Rgb.Contrast(Rgb.Parse(scheme["textPrimary"]), Rgb.Parse(scheme["background"])) >= 4.5);
            Assert.True(Rgb.Contrast(Rgb.Parse(scheme["textSecondary"]), Rgb.Parse(scheme["surface"])) >= 4.5);
            Assert.True(Rgb.Contrast(Rgb.Parse(scheme["primaryText"]), Rgb.Parse(scheme["background"])) >= 4.5);
        }
        Assert.Equal(16, t.Space["lg"]);
        Assert.Equal(10, t.Radius["md"]);
    }

    [Fact]
    public void DarkPrimaryFollowsTheLighteningRule()
    {
        // the default: tokens.json says #F7A489 for #F15A28 lightened 45 %
        Assert.Equal("#F7A489", Accessible.TowardWhite(Rgb.Parse("#F15A28"), 0.45).ToString());
        var t = DesignTokens.LoadEmbedded(new AppConfig.BrandInfo("#0A7C3E", "#1F5FD6", null));
        Assert.Equal(Accessible.TowardWhite(Rgb.Parse("#0A7C3E"), 0.45).ToString(), t.Dark["primary"]);
    }

    [Fact]
    public void AdjustsAnInaccessibleBrand()
    {
        var yellow = Rgb.Parse("#FFE500");
        var white = Rgb.Parse("#FFFFFF");
        Assert.True(Rgb.Contrast(Accessible.Adjust(yellow, white, 4.5), white) >= 4.5);
        Assert.Equal(21, Math.Round(Rgb.Contrast(Rgb.Parse("#000"), white)));
    }
}

public class StoreTests
{
    [Fact]
    public void RecentSearchesKeepTwenty()
    {
        var list = new List<string>();
        for (var i = 0; i < 25; i++) RecentSearches.Add(list, "query " + i);
        RecentSearches.Add(list, "QUERY 24");
        Assert.Equal(20, list.Count);
        Assert.Equal("QUERY 24", list[0]);
        RecentSearches.Add(list, "x");
        Assert.Equal(20, list.Count);
    }

    [Fact]
    public void UploadBackoff()
    {
        Assert.Equal(TimeSpan.FromSeconds(5), Storage.UploadBackoff.Next(1));
        Assert.Equal(TimeSpan.FromMinutes(10), Storage.UploadBackoff.Next(4));
        Assert.Null(Storage.UploadBackoff.Next(5));
    }

    [Fact]
    public void DraftsSurviveAndBookmarksMerge()
    {
        var dir = Path.Combine(Path.GetTempPath(), "exp-tests-" + Guid.NewGuid().ToString("N"));
        try
        {
            var drafts = new DraftStore(dir);
            var d = LocalDraft.New("demo", 2, "article", "Article", "eng-GB");
            d.Values["title"] = EditorValue.Empty("ezstring");
            d.Values["title"].Text = "Typed";
            drafts.Save(d);
            var again = new DraftStore(dir).Get("demo", d.Id)!;
            Assert.Equal("Typed", again.Values["title"].Text);

            var bookmarks = new BookmarkStore(dir);
            bookmarks.Add(new Bookmark { SiteId = "demo", ContentId = 1, LocationId = 10, Name = "Local" });
            bookmarks.Merge("demo", new[] { new Bookmark { SiteId = "demo", ContentId = 1, LocationId = 10, Name = "Server", ServerId = 5 } });
            Assert.Equal("Server", Assert.Single(bookmarks.All("demo")).Name);
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }
}

public class FixtureModeTests
{
    [Fact]
    public async Task HomeFlowAnswersFromTheRecordings()
    {
        var dir = Path.Combine(AppContext.BaseDirectory, "fixtures");
        var client = new HttpClient(new FixtureHandler(dir));
        var sessions = new SessionManager(new MemorySecretStore(), Fixtures.Config, client);
        var http = new SiteHttp(Fixtures.Demo, sessions, client, null);
        var caps = await SiteCapabilities.DiscoverAsync(http, new GraphQLClient(http, client));
        Assert.Equal(97, caps.RootNodeId);
        Assert.False(caps.IsSignedIn);
        Assert.Empty(caps.FeatureSets);
        var api = new ClientContentApi(http, client);
        var root = await api.ResolvePathAsync("/");
        Assert.Equal(97, root.Value.LocationId);
        var children = await api.ListChildrenAsync(97);
        Assert.Equal(6, children.Value.Items.Count);
        Assert.Equal("Power-up Smoothie", (await api.GetLocationAsync(170)).Value.Name);
        Assert.Equal("Fitness", (await api.GetLocationAsync(100)).Value.Name);
        await Assert.ThrowsAsync<AppException>(() => api.ListClassesAsync());
    }
}
