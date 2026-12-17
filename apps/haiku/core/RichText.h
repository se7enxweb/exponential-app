// SPDX-License-Identifier: GPL-2.0-or-later
// Rich text (spec 10) and the content screen (R3) as a list of blocks of styled runs, built without any Haiku kit so
// it is tested on Linux. The Haiku view turns the blocks into a BTextView's text_run_array; no web view.
#ifndef EXP_CORE_RICHTEXT_H
#define EXP_CORE_RICHTEXT_H

#include <cstdint>
#include <string>
#include <vector>

#include "JsonValue.h"

namespace expapp {

enum RunStyle : uint32_t {
	kBold = 1, kItalic = 2, kUnderline = 4, kStrike = 8, kCode = 16
};

struct Run {
	std::string text;
	uint32_t style = 0;
	std::string link;	// absolute; same-site links open in the app
};

struct Block {
	enum Kind { Paragraph, Heading, ListItem, Quote, Pre, Rule, Image, TableRow, Caption, Field };
	Kind kind = Paragraph;
	int level = 0;			// Heading 1-6
	bool ordered = false;	// ListItem
	int number = 0;			// ListItem of an ordered list
	int depth = 0;			// ListItem / Quote nesting
	std::vector<Run> runs;
	std::string src;		// Image
	std::string alt;		// Image
	std::string label;		// Field: the field's name
	int boolValue = -1;		// Field: 0/1 for a checkbox value, -1 otherwise

	std::string PlainText() const;
};

// Parses the html form of a RichText value. baseUrl makes relative links and images absolute.
std::vector<Block> ParseHtml(const std::string& html, const std::string& baseUrl);
std::string DecodeEntities(const std::string& text);
std::string AbsoluteUrl(const std::string& url, const std::string& baseUrl);
// The scheme and host of a URL: "https://www.example.com".
std::string Origin(const std::string& url);

struct ImageRef {
	std::string url;		// the configured alias, else the original
	std::string original;
	std::string alt;
	int64_t width = 0;
	int64_t height = 0;
};

struct ContentDoc {
	int64_t contentId = 0;
	int64_t locationId = 0;
	std::string title;
	std::string className;
	std::string classIdentifier;
	std::string published;
	std::string modified;
	std::string url;
	std::vector<std::string> languages;
	std::vector<Block> blocks;
	std::vector<ImageRef> images;	// every image of the object, for the gallery
	std::string text;				// all text, for the offline search
};

// Builds R3 from a core-contract content answer, in the order the server sent the fields (gap G14). imageAlias is
// the variation shown (config media.imageAlias).
ContentDoc BuildContentDoc(const Json& content, const std::string& imageAlias);
// "teaser_intro" -> "Teaser intro" (no class contract for anonymous readers, gap G14).
std::string HumanizeIdentifier(const std::string& identifier);
// The best image of an image value for an alias, or the original.
ImageRef ImageOf(const Json& image, const std::string& alias);

} // namespace expapp

#endif
