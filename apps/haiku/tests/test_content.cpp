// SPDX-License-Identifier: GPL-2.0-or-later
// Field values, rich text and the content screen, the offline store, the About screen and the app model.
#include "Check.h"

#include "AppModel.h"
#include "FieldCodec.h"
#include "HttpCache.h"
#include "JsonValue.h"
#include "RichText.h"

using namespace expapp;

namespace {

std::string
Encode(const std::string& datatype, const std::string& text, bool required = false, int tz = 0)
{
	FieldValue field;
	field.datatype = datatype;
	field.text = text;
	Encoded encoded = EncodeField(field, required, tz);
	return encoded.ok ? encoded.value : "ERROR: " + encoded.error;
}

} // namespace

TEST(fieldcodec, editor_per_datatype)
{
	CHECK(EditorFor("ezstring") == EditorKind::Line);
	CHECK(EditorFor("eztext") == EditorKind::Text);
	CHECK(EditorFor("ezboolean") == EditorKind::Switch);
	CHECK(EditorFor("ezobjectrelationlist") == EditorKind::RelationList);
	CHECK(EditorFor("ezuser") == EditorKind::Hidden);
	CHECK(EditorFor("ezpassword") == EditorKind::Hidden);
	// No native editor yet: edited on the website, never faked.
	CHECK(EditorFor("ezxmltext") == EditorKind::Website);
	CHECK(EditorFor("ezimage") == EditorKind::Website);
	CHECK(EditorFor("ezmatrix") == EditorKind::Website);
}

TEST(fieldcodec, round_trip_per_core_datatype)
{
	CHECK_EQ(Encode("ezstring", "  Title  "), "Title");
	CHECK_EQ(Encode("eztext", "line 1\nline 2"), "line 1\nline 2");
	CHECK_EQ(Encode("ezinteger", "42"), "42");
	CHECK_EQ(Encode("ezinteger", "-7"), "-7");
	CHECK_EQ(Encode("ezinteger", "4.2"), "ERROR: Enter a whole number.");
	CHECK_EQ(Encode("ezfloat", "3,5"), "3.5");
	CHECK_EQ(Encode("ezfloat", "3.5"), "3.5");
	CHECK_EQ(Encode("ezfloat", "1.2.3"), "ERROR: Enter a number.");
	CHECK_EQ(Encode("ezdate", "2000-01-01"), "946684800");
	CHECK_EQ(Encode("ezdate", "2023-02-29"), "ERROR: Enter a date as YYYY-MM-DD.");
	CHECK_EQ(Encode("ezdatetime", "2000-01-01 01:30", false, 3600), "946686600");
	CHECK_EQ(Encode("eztime", "13:45"), "13:45");
	CHECK_EQ(Encode("eztime", "13:45:07"), "13:45:07");
	CHECK_EQ(Encode("eztime", "25:00"), "ERROR: Enter a time as HH:MM.");
	CHECK_EQ(Encode("ezemail", "a@example.com"), "a@example.com");
	CHECK_EQ(Encode("ezemail", "a@b"), "ERROR: Enter a valid email address.");
	CHECK_EQ(Encode("ezselection", "Red | Blue"), "Red|Blue");
	CHECK_EQ(Encode("ezobjectrelation", "57"), "57");
	CHECK_EQ(Encode("ezobjectrelationlist", "57, 58,59"), "57-58-59");
	CHECK_EQ(Encode("ezkeyword", "a,b , c"), "a, b, c");
	CHECK_EQ(Encode("ezisbn", "978-3-16-148410-0"), "978-3-16-148410-0");
	CHECK_EQ(Encode("ezisbn", "978-3-16-148410-1"), "ERROR: Enter a valid ISBN.");
	CHECK_EQ(Encode("ezstring", "", true), "ERROR: This field is required.");
	CHECK_EQ(Encode("ezstring", "", false), "");

	FieldValue url;
	url.datatype = "ezurl";
	url.text = "https://exponential.earth";
	url.label = "Exponential";
	CHECK_EQ(EncodeField(url, false).value, "https://exponential.earth|Exponential");
	FieldValue back = DecodeField("link", "ezurl", "https://exponential.earth|Exponential", false);
	CHECK_EQ(back.text, "https://exponential.earth");
	CHECK_EQ(back.label, "Exponential");

	FieldValue flag;
	flag.datatype = "ezboolean";
	flag.checked = true;
	CHECK_EQ(EncodeField(flag, true).value, "1");
	flag.checked = false;
	CHECK_EQ(EncodeField(flag, true).value, "0");
	CHECK(DecodeField("f", "ezboolean", "1", false).checked);

	CHECK_EQ(DecodeField("d", "ezdate", "946684800", false).text, "2000-01-01");
	CHECK_EQ(DecodeField("d", "ezdatetime", "946686600", false, 3600).text, "2000-01-01 01:30");
	CHECK_EQ(DecodeField("r", "ezobjectrelationlist", "57-58", false).text, "57,58");
	for (const char* date : {"1970-01-02", "1999-12-31", "2024-02-29", "2026-12-16"})
		CHECK_EQ(DecodeField("d", "ezdate", Encode("ezdate", date), false).text, date);

	Json inputs = FieldInputs({{"title", "Hello"}, {"body", "<p>x</p>"}});
	CHECK_EQ(inputs.Dump(), "[{\"identifier\":\"title\",\"value\":\"Hello\"},"
		"{\"identifier\":\"body\",\"value\":\"<p>x</p>\"}]");
}

TEST(richtext, html_subset)
{
	std::vector<Block> blocks = ParseHtml(
		"<h2>Title &amp; more</h2><p>Some <strong>bold</strong>, <em>italic</em> and <a href=\"/about\">a link</a>."
		"</p><ul><li>one</li><li>two<ol><li>nested</li></ol></li></ul><blockquote><p>quoted</p></blockquote>"
		"<pre>  code\n  kept</pre><hr/><img src=\"/img.png\" alt=\"Alt\"><table><tr><th>A</th><th>B</th></tr>"
		"<tr><td>1</td><td>2</td></tr></table><p>x<br>y</p><script>alert(1)</script>"
		"<p><a href=\"javascript:alert(1)\">bad</a> <unknown>text kept</unknown></p>",
		"https://demo.exponential.earth/recipes/x");
	size_t i = 0;
	CHECK(blocks.size() >= 13);
	if (blocks.size() < 13)
		return;
	CHECK(blocks[i].kind == Block::Heading);
	CHECK_EQ(blocks[i].level, 2);
	CHECK_EQ(blocks[i++].PlainText(), "Title & more");
	CHECK(blocks[i].kind == Block::Paragraph);
	CHECK_EQ(blocks[i].PlainText(), "Some bold, italic and a link.");
	CHECK_EQ(blocks[i].runs[1].style, (uint32_t)kBold);
	CHECK_EQ(blocks[i].runs[3].style, (uint32_t)kItalic);
	CHECK_EQ(blocks[i++].runs[5].link, "https://demo.exponential.earth/about");
	CHECK(blocks[i].kind == Block::ListItem);
	CHECK_EQ(blocks[i++].PlainText(), "one");
	CHECK_EQ(blocks[i++].PlainText(), "two");
	CHECK(blocks[i].ordered);
	CHECK_EQ(blocks[i].depth, 1);
	CHECK_EQ(blocks[i].number, 1);
	CHECK_EQ(blocks[i++].PlainText(), "nested");
	CHECK(blocks[i].kind == Block::Quote);
	CHECK_EQ(blocks[i++].PlainText(), "quoted");
	CHECK(blocks[i].kind == Block::Pre);
	CHECK_EQ(blocks[i++].PlainText(), "  code\n  kept");
	CHECK(blocks[i++].kind == Block::Rule);
	CHECK(blocks[i].kind == Block::Image);
	CHECK_EQ(blocks[i].src, "https://demo.exponential.earth/img.png");
	CHECK_EQ(blocks[i++].alt, "Alt");
	CHECK(blocks[i].kind == Block::TableRow);
	CHECK_EQ(blocks[i++].PlainText(), "A | B");
	CHECK_EQ(blocks[i++].PlainText(), "1 | 2");
	CHECK_EQ(blocks[i++].PlainText(), "x\ny");
	CHECK_EQ(blocks[i].PlainText(), "bad text kept");
	CHECK_EQ(blocks[i].runs[0].link, "");
	for (const Block& block : blocks)
		CHECK(block.PlainText().find("alert") == std::string::npos);
}

TEST(richtext, urls_and_entities)
{
	CHECK_EQ(AbsoluteUrl("/a", "https://x.example/b/c"), "https://x.example/a");
	CHECK_EQ(AbsoluteUrl("d", "https://x.example/b/c"), "https://x.example/b/d");
	CHECK_EQ(AbsoluteUrl("//cdn.example/i.png", "https://x.example"), "https://cdn.example/i.png");
	CHECK_EQ(AbsoluteUrl("mailto:a@b.c", "https://x.example"), "mailto:a@b.c");
	CHECK_EQ(AbsoluteUrl("ftp://x", "https://x.example"), "");
	CHECK_EQ(Origin("https://x.example/b/c?d"), "https://x.example");
	CHECK_EQ(DecodeEntities("&lt;&#65;&#x42;&nbsp;&auml;&unknown;"), "<AB\xC2\xA0\xC3\xA4&unknown;");
	CHECK_EQ(HumanizeIdentifier("teaser_intro"), "Teaser intro");
}

TEST(richtext, content_screen_of_a_recorded_recipe)
{
	Json content = Json::Parse(check::ReadFixture("contract/fixtures/location-170.json"));
	ContentDoc doc = BuildContentDoc(content, "large");
	CHECK_EQ(doc.title, "Power-up Smoothie");
	CHECK_EQ(doc.className, "Recipe");
	CHECK_EQ(doc.locationId, 170);
	CHECK_EQ(doc.contentId, 168);
	CHECK(doc.images.size() >= 2);
	CHECK(!doc.images.empty() && doc.images[0].alt == "Power-up Smoothie");
	bool heading = false, list = false, number = false, rawTags = false;
	for (const Block& block : doc.blocks) {
		heading = heading || (block.kind == Block::Heading && block.PlainText() == "INGREDIENTS");
		list = list || block.kind == Block::ListItem;
		number = number || (block.kind == Block::Field && block.label == "Serving calories"
			&& block.PlainText() == "261");
		rawTags = rawTags || block.PlainText().find("|#") != std::string::npos;
		// The title is the screen's title and not repeated as a field.
		CHECK(!(block.kind == Block::Field && block.PlainText() == "Power-up Smoothie"));
	}
	CHECK(heading);
	CHECK(list);
	CHECK(number);
	CHECK(!rawTags);	// gap G11: the serialized eztags value is not shown
	CHECK(doc.text.find("spinach") != std::string::npos);
}

TEST(cache, etag_lru_pins_and_purge)
{
	HttpCache cache(check::TemporaryDirectory(), HttpCache::kMinimumLimit);
	std::string key = HttpCache::Key("demo", "GET", "/locations/2", "limit=25", "");
	CHECK_EQ(key, "demo GET /locations/2?limit=25 ");
	cache.Put(key, "demo", "{\"a\":1}", "\"e1\"", false, 100);
	std::string body;
	CacheEntry entry;
	CHECK(cache.Get(key, body, &entry, 101));
	CHECK_EQ(body, "{\"a\":1}");
	CHECK_EQ(cache.ETag(key), "\"e1\"");
	CHECK(!HttpCache::IsStale(entry, 400));
	CHECK(HttpCache::IsStale(entry, 401));
	cache.Revalidated(key, 1000);
	CHECK(cache.Lookup(key, entry));
	CHECK_EQ(entry.fetchedAt, 1000);

	// Over the limit: the least recently used unpinned entries go first; pinned ones stay.
	std::string big(20 * 1024 * 1024, 'x');
	cache.Put("k1", "demo", big, "", false, 10);
	cache.Pin("k1", true);
	cache.Put("k2", "demo", big, "", false, 20);
	cache.Put("k3", "demo", big, "", false, 30);
	CHECK(cache.Lookup("k1", entry));
	CHECK(!cache.Lookup("k2", entry));
	CHECK(cache.Lookup("k3", entry));
	CHECK(cache.TotalBytes() <= cache.Limit());

	cache.Put("private", "demo", "{}", "", true, 50);
	cache.Put("other", "news", "{}", "", true, 50);
	cache.PurgePrivate("demo");
	CHECK(!cache.Lookup("private", entry));
	CHECK(cache.Lookup("other", entry));

	cache.Describe(key, "Power-up Smoothie", "spinach and banana");
	CHECK_EQ(cache.SearchLocal("demo", "SPINACH smoothie").size(), (size_t)1);
	CHECK_EQ(cache.SearchLocal("news", "spinach").size(), (size_t)0);
	CHECK_EQ(cache.Pinned("demo").size(), (size_t)1);

	CHECK(cache.Save());
	HttpCache again(check::TemporaryDirectory());
	CHECK(!again.Load());
	cache.Clear();
	CHECK_EQ(cache.TotalBytes(), 0);
}

TEST(cache, index_survives_a_restart)
{
	std::string directory = check::TemporaryDirectory();
	{
		HttpCache cache(directory);
		cache.Put("k", "demo", "body", "\"e\"", false, 5);
		cache.Pin("k", true);
		CHECK(cache.Save());
	}
	HttpCache cache(directory);
	CHECK(cache.Load());
	std::string body;
	CHECK(cache.Get("k", body, nullptr, 6));
	CHECK_EQ(body, "body");
	CHECK_EQ(cache.Pinned("demo").size(), (size_t)1);
}

// The required test of spec S2: About, rendered from the default configuration, shows a link to
// doc.exponential.earth, to the Flutter web app and to the web app; the documentation is reachable in three places.
TEST(about, documentation_and_try_it_online)
{
	AppConfig config = AppConfig::FromJson(check::ReadFixture("config/app.config.json"));
	BuildInfo build;
	build.version = "0.1.0";
	build.line = "0.1";
	build.branch = "main";
	build.commit = "a1b2c3d";
	build.released = "2026-12-16";
	build.buildDate = "2026-12-16T15:04:05Z";
	build.contributors = {"7x"};
	std::vector<AboutSection> about = BuildAbout(config, build);

	std::vector<std::string> order;
	for (const AboutSection& section : about)
		order.push_back(section.id);
	std::vector<std::string> expected = {"program", "version", "documentation", "try", "copyright", "license",
		"credits", "support", "extending", "build", "links"};
	CHECK(order == expected);

	auto hasLink = [&](const std::string& url) {
		for (const AboutSection& section : about)
			for (const LinkItem& link : section.links)
				if (link.url == url)
					return true;
		return false;
	};
	CHECK(hasLink("https://doc.exponential.earth"));
	CHECK(hasLink("https://se7enxweb.github.io/exponential-app/"));
	CHECK(hasLink("https://se7enxweb.github.io/exponential-app/web/"));

	const AboutSection& documentation = about[2];
	CHECK_EQ(documentation.heading, "Documentation");
	CHECK_EQ(documentation.links[0].url, "https://doc.exponential.earth");
	CHECK(documentation.links[0].primary);
	CHECK_EQ(documentation.links[0].label, "doc.exponential.earth \xE2\x80\x94 Documentation");
	CHECK_EQ(about[3].heading, "Try it online");
	CHECK_EQ(about[0].lines[1], "Built on the Exponential App");
	CHECK_EQ(about[1].lines[1], "0.1 \xC2\xB7 main \xC2\xB7 a1b2c3d");
	CHECK_EQ(about[1].lines[2], "Development build");
	CHECK_EQ(about[4].lines[0], "Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors");

	std::vector<DocPlace> places = DocumentationPlaces(config);
	CHECK_EQ(places.size(), (size_t)3);
	for (const DocPlace& place : places)
		CHECK_EQ(place.url, "https://doc.exponential.earth");
	CHECK_EQ(places[1].label, "Help & documentation");
	CHECK_EQ(places[2].shortcut, "F1");
	std::vector<LinkItem> help = HelpMenu(config);
	CHECK_EQ(help[0].url, "https://doc.exponential.earth");
	CHECK_EQ(help[0].label, "Exponential Documentation");

	// A white label overrides the addresses and the name; the credit stays.
	AppConfig label = AppConfig::FromJson("{\"app\":{\"name\":\"News\"},\"support\":{\"docsUrl\":\"https://d.example\"}}");
	std::vector<AboutSection> labelled = BuildAbout(label, build);
	CHECK_EQ(labelled[0].lines[0], "News");
	CHECK_EQ(labelled[0].lines[1], "Built on the Exponential App");
	CHECK_EQ(labelled[2].links[0].url, "https://d.example");
	CHECK_EQ(HelpMenu(label)[0].label, "News Documentation");
	build.tag = "haiku-v0.1.0";
	CHECK_EQ(BuildAbout(config, build)[1].lines[2], "haiku-v0.1.0");
}

TEST(model, feature_sets_and_modes)
{
	CHECK(ParseFeatureSets(404, "{\"error_message\":\"Not Found\"}").empty());
	std::set<std::string> sets = ParseFeatureSets(200, "{\"sets\":[\"editorial\",\"health\"]}");
	CHECK_EQ(sets.size(), (size_t)2);
	CHECK(ParseFeatureSets(200, "{\"sets\":{\"cache\":true,\"users\":false}}").count("cache") == 1);
	CHECK(ParseFeatureSets(200, "{\"sets\":{\"cache\":true,\"users\":false}}").count("users") == 0);
	CHECK(ParseFeatureSets(200, "{\"operations\":[{\"name\":\"notifications.list\"}]}").count("notifications") == 1);

	AppConfig config = AppConfig::Defaults();
	Modes anonymous = ComputeModes(config, false, "", sets, true);
	CHECK(anonymous.reader && !anonymous.editor && !anonymous.admin);
	Modes checked = ComputeModes(config, true, "{\"items\":[{\"module\":\"content\",\"function\":\"create\","
		"\"access\":\"limited\"},{\"module\":\"setup\",\"function\":\"managecache\",\"access\":\"no\"}]}", sets, false);
	CHECK(checked.editor && !checked.admin);
	Modes fallback = ComputeModes(config, true, "", sets, false);
	CHECK(fallback.editor && fallback.admin);
	config.admin = false;
	CHECK(!ComputeModes(config, true, "", sets, false).admin);
}

TEST(model, adding_a_site)
{
	CHECK_EQ(NormalizeSiteUrl(" www.example.com/ "), "https://www.example.com");
	CHECK_EQ(NormalizeSiteUrl("https://a.example/api/content/v1/"), "https://a.example");
	CHECK(CheckSiteAnswer("https://a", 200, check::ReadFixture("contract/fixtures/version.json")) == SiteCheck::Ok);
	CHECK(CheckSiteAnswer("http://a", 200, "{\"api\":1}") == SiteCheck::NotHttps);
	CHECK(CheckSiteAnswer("https://a", 0, "") == SiteCheck::NotReachable);
	CHECK(CheckSiteAnswer("https://a", 200, "<html>") == SiteCheck::NotExponential);
	CHECK(CheckSiteAnswer("https://a", 404, "{\"code\":\"DISABLED\"}") == SiteCheck::ApiDisabled);
	CHECK(CheckSiteAnswer("https://a", 404, "{\"error_message\":\"Not Found\"}") == SiteCheck::TooOld);
	CHECK(CheckSiteAnswer("https://a", 404, "<html>") == SiteCheck::NotExponential);
	Site demo;
	demo.id = "www-example-com";
	CHECK_EQ(SiteIdFor("https://www.example.com", {}), "www-example-com");
	CHECK_EQ(SiteIdFor("https://www.example.com", {demo}), "www-example-com-2");
}

TEST(model, graphql_requests)
{
	std::string document = check::ReadFixture("contract/graphql/content.graphql");
	Json variables = Json::MakeObject();
	variables.Set("id", Json::MakeNumber(12));
	Json request = Json::Parse(GraphQLRequest(document, "PublishDraft", variables));
	CHECK_EQ(request.Str("operationName"), "PublishDraft");
	CHECK(request.Str("query").find("mutation PublishDraft") != std::string::npos);
	CHECK_EQ(request["variables"].Int("id"), 12);

	std::string publish = GraphQLOperation(document, "PublishDraft");
	CHECK_EQ(publish.find("mutation PublishDraft("), (size_t)0);
	CHECK(publish.find("DiscardDraft") == std::string::npos);
	CHECK(publish.find("expectedVersion: $expectedVersion") != std::string::npos);
	std::string session = GraphQLOperation(check::ReadFixture("contract/graphql/session.graphql"), "Session");
	CHECK_EQ(session.find("# Who is signed in"), (size_t)0);
	CHECK(session.find("currentUser") != std::string::npos);
	CHECK_EQ(GraphQLOperation(document, "Nope"), "");
	std::string all = document + "\n" + check::ReadFixture("contract/graphql/media.graphql");
	CHECK(GraphQLOperation(all, "UploadImage").find("uploadImage(file: $file") != std::string::npos);
	CHECK(GraphQLOperation(all, "CreatePreviewToken").find("UploadImage") == std::string::npos);

	std::string body = MultipartUpload("b0", "mutation UploadImage { x }", Json::MakeObject(), "a\"b.png",
		"image/png", "PNG");
	CHECK(body.find("--b0\r\nContent-Disposition: form-data; name=\"operations\"\r\n\r\n") == 0);
	CHECK(body.find("\"variables\":{\"file\":null}") != std::string::npos);
	CHECK(body.find("{\"0\":[\"variables.file\"]}") != std::string::npos);
	CHECK(body.find("filename=\"a_b.png\"\r\nContent-Type: image/png\r\n\r\nPNG\r\n--b0--\r\n") != std::string::npos);

	std::string remoteId = RemoteIdFrom(std::vector<uint8_t>(16, 0xAB));
	CHECK_EQ(remoteId, "app-abababab-abab-4bab-abab-abababababab");
	CHECK_EQ(FormatBytes(1536), "1.5 KB");
}
