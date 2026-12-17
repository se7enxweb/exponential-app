// SPDX-License-Identifier: GPL-2.0-or-later
#include "RichText.h"

#include <cctype>
#include <cstdlib>
#include <cstring>

namespace expapp {

namespace {

std::string
Lower(std::string text)
{
	for (char& c : text)
		c = (char)tolower((unsigned char)c);
	return text;
}

void
AppendUtf8(std::string& out, uint32_t code)
{
	if (code < 0x80) {
		out += (char)code;
	} else if (code < 0x800) {
		out += (char)(0xC0 | (code >> 6));
		out += (char)(0x80 | (code & 0x3F));
	} else if (code < 0x10000) {
		out += (char)(0xE0 | (code >> 12));
		out += (char)(0x80 | ((code >> 6) & 0x3F));
		out += (char)(0x80 | (code & 0x3F));
	} else if (code < 0x110000) {
		out += (char)(0xF0 | (code >> 18));
		out += (char)(0x80 | ((code >> 12) & 0x3F));
		out += (char)(0x80 | ((code >> 6) & 0x3F));
		out += (char)(0x80 | (code & 0x3F));
	}
}

struct Entity {
	const char* name;
	uint32_t code;
};

const Entity kEntities[] = {
	{"amp", '&'}, {"lt", '<'}, {"gt", '>'}, {"quot", '"'}, {"apos", '\''}, {"nbsp", 0xA0}, {"shy", 0xAD},
	{"copy", 0xA9}, {"reg", 0xAE}, {"trade", 0x2122}, {"euro", 0x20AC}, {"pound", 0xA3}, {"yen", 0xA5},
	{"sect", 0xA7}, {"deg", 0xB0}, {"middot", 0xB7}, {"para", 0xB6}, {"times", 0xD7}, {"divide", 0xF7},
	{"ndash", 0x2013}, {"mdash", 0x2014}, {"hellip", 0x2026}, {"lsquo", 0x2018}, {"rsquo", 0x2019},
	{"ldquo", 0x201C}, {"rdquo", 0x201D}, {"laquo", 0xAB}, {"raquo", 0xBB}, {"bull", 0x2022},
	{"auml", 0xE4}, {"ouml", 0xF6}, {"uuml", 0xFC}, {"Auml", 0xC4}, {"Ouml", 0xD6}, {"Uuml", 0xDC},
	{"szlig", 0xDF}, {"eacute", 0xE9}, {"egrave", 0xE8}, {"aacute", 0xE1}, {"agrave", 0xE0}, {"oslash", 0xF8},
	{"aring", 0xE5}, {"aelig", 0xE6}, {"Oslash", 0xD8}, {"Aring", 0xC5}, {"AElig", 0xC6}, {"ccedil", 0xE7},
	{"frac12", 0xBD}, {"frac14", 0xBC}, {"frac34", 0xBE}, {"rarr", 0x2192}, {"larr", 0x2190}};

bool
IsSpace(char c)
{
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

struct Tag {
	std::string name;
	bool closing = false;
	bool selfClosing = false;
	std::vector<std::pair<std::string, std::string>> attributes;

	std::string Attribute(const char* key) const
	{
		for (const auto& attribute : attributes)
			if (attribute.first == key)
				return attribute.second;
		return std::string();
	}
};

class HtmlBuilder {
public:
	HtmlBuilder(const std::string& baseUrl) : fBase(baseUrl) {}

	std::vector<Block> Build(const std::string& html)
	{
		size_t at = 0;
		while (at < html.size()) {
			if (html[at] == '<') {
				if (html.compare(at, 4, "<!--") == 0) {
					size_t end = html.find("-->", at + 4);
					at = end == std::string::npos ? html.size() : end + 3;
					continue;
				}
				if (at + 1 < html.size() && (html[at + 1] == '!' || html[at + 1] == '?')) {
					size_t end = html.find('>', at);
					at = end == std::string::npos ? html.size() : end + 1;
					continue;
				}
				Tag tag;
				size_t end = ReadTag(html, at, tag);
				if (end == at) {
					Text("<");
					at++;
					continue;
				}
				at = end;
				Handle(tag);
				if (!tag.closing && !tag.selfClosing && fSkipDepth == 1 && fSkipTag == tag.name) {
					// Skip the raw contents of script and style.
					std::string close = "</" + tag.name;
					size_t found = std::string::npos;
					for (size_t i = at; i + close.size() <= html.size(); i++) {
						if (Lower(html.substr(i, close.size())) == close) {
							found = i;
							break;
						}
					}
					if (found == std::string::npos) {
						at = html.size();
					} else {
						size_t gt = html.find('>', found);
						at = gt == std::string::npos ? html.size() : gt + 1;
					}
					fSkipDepth = 0;
				}
				continue;
			}
			size_t next = html.find('<', at);
			if (next == std::string::npos)
				next = html.size();
			if (fSkipDepth == 0)
				Text(DecodeEntities(html.substr(at, next - at)));
			at = next;
		}
		Flush();
		return fBlocks;
	}

private:
	static size_t ReadTag(const std::string& html, size_t at, Tag& tag)
	{
		size_t i = at + 1;
		if (i < html.size() && html[i] == '/') {
			tag.closing = true;
			i++;
		}
		size_t nameStart = i;
		while (i < html.size() && (isalnum((unsigned char)html[i]) || html[i] == '-' || html[i] == ':'))
			i++;
		if (i == nameStart)
			return at;
		tag.name = Lower(html.substr(nameStart, i - nameStart));
		while (i < html.size() && html[i] != '>') {
			if (IsSpace(html[i])) {
				i++;
				continue;
			}
			if (html[i] == '/') {
				tag.selfClosing = true;
				i++;
				continue;
			}
			size_t keyStart = i;
			while (i < html.size() && !IsSpace(html[i]) && html[i] != '=' && html[i] != '>' && html[i] != '/')
				i++;
			std::string key = Lower(html.substr(keyStart, i - keyStart));
			std::string value;
			while (i < html.size() && IsSpace(html[i]))
				i++;
			if (i < html.size() && html[i] == '=') {
				i++;
				while (i < html.size() && IsSpace(html[i]))
					i++;
				if (i < html.size() && (html[i] == '"' || html[i] == '\'')) {
					char quote = html[i++];
					size_t valueEnd = html.find(quote, i);
					if (valueEnd == std::string::npos)
						valueEnd = html.size();
					value = html.substr(i, valueEnd - i);
					i = valueEnd + 1;
				} else {
					size_t valueStart = i;
					while (i < html.size() && !IsSpace(html[i]) && html[i] != '>')
						i++;
					value = html.substr(valueStart, i - valueStart);
				}
			}
			if (!key.empty())
				tag.attributes.emplace_back(key, DecodeEntities(value));
			else if (i < html.size() && html[i] != '>')
				i++;
		}
		if (i >= html.size())
			return at;
		return i + 1;
	}

	uint32_t Style() const
	{
		uint32_t style = 0;
		if (fBold > 0)
			style |= kBold;
		if (fItalic > 0)
			style |= kItalic;
		if (fUnderline > 0)
			style |= kUnderline;
		if (fStrike > 0)
			style |= kStrike;
		if (fCode > 0 || fPre > 0)
			style |= kCode;
		return style;
	}

	void Append(const std::string& text, bool raw)
	{
		if (text.empty())
			return;
		std::string link = fLinks.empty() ? std::string() : fLinks.back();
		uint32_t style = Style();
		std::string piece;
		if (raw) {
			piece = text;
		} else {
			bool space = false;
			for (char c : text) {
				if (IsSpace(c)) {
					space = true;
					continue;
				}
				if (space)
					piece += ' ';
				space = false;
				piece += c;
			}
			if (space)
				piece += ' ';
			bool atStart = fCurrent.runs.empty();
			if (!atStart) {
				const std::string& last = fCurrent.runs.back().text;
				atStart = last.empty() || last.back() == ' ' || last.back() == '\n';
			}
			if (atStart && !piece.empty() && piece[0] == ' ')
				piece.erase(0, 1);
		}
		if (piece.empty())
			return;
		if (!fCurrent.runs.empty() && fCurrent.runs.back().style == style && fCurrent.runs.back().link == link) {
			fCurrent.runs.back().text += piece;
			return;
		}
		Run run;
		run.text = piece;
		run.style = style;
		run.link = link;
		fCurrent.runs.push_back(run);
	}

	void Text(const std::string& text)
	{
		Append(text, fPre > 0);
	}

	void Flush()
	{
		while (!fCurrent.runs.empty()) {
			std::string& last = fCurrent.runs.back().text;
			if (fCurrent.kind != Block::Pre) {
				while (!last.empty() && (last.back() == ' ' || last.back() == '\n'))
					last.pop_back();
			} else {
				while (!last.empty() && last.back() == '\n')
					last.pop_back();
			}
			if (!last.empty())
				break;
			fCurrent.runs.pop_back();
		}
		if (!fCurrent.runs.empty() || fCurrent.kind == Block::Image || fCurrent.kind == Block::Rule)
			fBlocks.push_back(fCurrent);
		fCurrent = Block();
		if (!fLists.empty()) {
			// Text after a nested block inside a list item continues indented as a paragraph of the list.
			fCurrent.depth = (int)fLists.size();
		}
		if (fQuote > 0) {
			fCurrent.kind = Block::Quote;
			fCurrent.depth = fQuote;
		}
	}

	void Start(Block::Kind kind)
	{
		Flush();
		fCurrent.kind = kind;
	}

	void Handle(const Tag& tag)
	{
		const std::string& n = tag.name;
		bool open = !tag.closing;
		if (n == "script" || n == "style" || n == "head" || n == "title" || n == "noscript" || n == "template") {
			if (open && !tag.selfClosing) {
				fSkipDepth = 1;
				fSkipTag = n;
			}
			return;
		}
		if (n == "p" || n == "div" || n == "section" || n == "article" || n == "header" || n == "footer"
			|| n == "main" || n == "aside" || n == "center" || n == "address" || n == "dl" || n == "dt"
			|| n == "dd" || n == "nav") {
			Flush();
			return;
		}
		if (n.size() == 2 && n[0] == 'h' && n[1] >= '1' && n[1] <= '6') {
			if (open) {
				Start(Block::Heading);
				fCurrent.level = n[1] - '0';
			} else {
				Flush();
			}
			return;
		}
		if (n == "ul" || n == "ol") {
			Flush();
			if (open) {
				List list;
				list.ordered = n == "ol";
				std::string start = tag.Attribute("start");
				list.counter = start.empty() ? 0 : atoi(start.c_str()) - 1;
				fLists.push_back(list);
			} else if (!fLists.empty()) {
				fLists.pop_back();
			}
			Flush();
			return;
		}
		if (n == "li") {
			if (open) {
				Start(Block::ListItem);
				if (!fLists.empty()) {
					List& list = fLists.back();
					fCurrent.ordered = list.ordered;
					fCurrent.number = ++list.counter;
					fCurrent.depth = (int)fLists.size() - 1;
				}
			} else {
				Flush();
			}
			return;
		}
		if (n == "blockquote") {
			Flush();
			fQuote += open ? 1 : (fQuote > 0 ? -1 : 0);
			Flush();
			return;
		}
		if (n == "pre") {
			if (open) {
				Start(Block::Pre);
				fPre++;
			} else {
				Flush();
				if (fPre > 0)
					fPre--;
			}
			return;
		}
		if (n == "figcaption") {
			if (open) {
				Start(Block::Caption);
				fItalic++;
			} else {
				Flush();
				if (fItalic > 0)
					fItalic--;
			}
			return;
		}
		if (n == "figure") {
			Flush();
			return;
		}
		if (n == "table" || n == "thead" || n == "tbody" || n == "tfoot") {
			Flush();
			return;
		}
		if (n == "tr") {
			if (open) {
				Start(Block::TableRow);
				fCell = 0;
			} else {
				Flush();
			}
			return;
		}
		if (n == "td" || n == "th") {
			if (open) {
				if (fCurrent.kind != Block::TableRow)
					Start(Block::TableRow);
				if (fCell++ > 0)
					Append(" | ", true);
				if (n == "th")
					fBold++;
			} else if (n == "th" && fBold > 0) {
				fBold--;
			}
			return;
		}
		if (n == "br") {
			if (open)
				Append("\n", true);
			return;
		}
		if (n == "hr") {
			if (open) {
				Flush();
				fCurrent.kind = Block::Rule;
				Flush();
			}
			return;
		}
		if (n == "img") {
			if (open) {
				std::string src = AbsoluteUrl(tag.Attribute("src"), fBase);
				if (!src.empty() && src.compare(0, 4, "http") == 0) {
					Flush();
					fCurrent.kind = Block::Image;
					fCurrent.src = src;
					fCurrent.alt = tag.Attribute("alt");
					Flush();
				}
			}
			return;
		}
		if (n == "a") {
			if (open && !tag.selfClosing) {
				std::string href = tag.Attribute("href");
				std::string lowered = Lower(href);
				if (lowered.compare(0, 11, "javascript:") == 0 || lowered.compare(0, 5, "data:") == 0
					|| lowered.compare(0, 9, "vbscript:") == 0 || href.empty() || href[0] == '#')
					href.clear();
				else
					href = AbsoluteUrl(href, fBase);
				fLinks.push_back(href);
			} else if (tag.closing && !fLinks.empty()) {
				fLinks.pop_back();
			}
			return;
		}
		int* counter = nullptr;
		if (n == "strong" || n == "b")
			counter = &fBold;
		else if (n == "em" || n == "i" || n == "cite" || n == "var" || n == "dfn")
			counter = &fItalic;
		else if (n == "u" || n == "ins")
			counter = &fUnderline;
		else if (n == "s" || n == "strike" || n == "del")
			counter = &fStrike;
		else if (n == "code" || n == "kbd" || n == "samp" || n == "tt")
			counter = &fCode;
		if (counter != nullptr && !tag.selfClosing) {
			if (open)
				(*counter)++;
			else if (*counter > 0)
				(*counter)--;
		}
		// Every other tag: its text is shown, the tag itself is not.
	}

	struct List {
		bool ordered = false;
		int counter = 0;
	};

	std::string fBase;
	std::vector<Block> fBlocks;
	Block fCurrent;
	std::vector<List> fLists;
	std::vector<std::string> fLinks;
	int fBold = 0, fItalic = 0, fUnderline = 0, fStrike = 0, fCode = 0, fPre = 0, fQuote = 0, fCell = 0;
	int fSkipDepth = 0;
	std::string fSkipTag;
};

bool
IsImageValue(const Json& value)
{
	if (!value.IsObject() || !value.Get("url").IsString())
		return false;
	return value.Has("variations") || value.Str("mimeType").compare(0, 6, "image/") == 0;
}

bool
IsRelationValue(const Json& value)
{
	return value.IsObject() && value.Has("name") && (value.Has("mainLocationId") || value.Has("href"))
		&& !value.Has("html");
}

void
AddText(std::string& all, const std::string& text)
{
	if (text.empty())
		return;
	if (!all.empty())
		all += '\n';
	all += text;
}

Block
FieldLine(const std::string& label, const std::string& value, const std::string& link = std::string())
{
	Block block;
	block.kind = Block::Field;
	block.label = label;
	Run run;
	run.text = value;
	run.link = link;
	block.runs.push_back(run);
	return block;
}

} // namespace

std::string
Block::PlainText() const
{
	std::string text;
	for (const Run& run : runs)
		text += run.text;
	return text;
}

std::string
DecodeEntities(const std::string& text)
{
	if (text.find('&') == std::string::npos)
		return text;
	std::string out;
	for (size_t i = 0; i < text.size(); i++) {
		if (text[i] != '&') {
			out += text[i];
			continue;
		}
		size_t semicolon = text.find(';', i);
		if (semicolon == std::string::npos || semicolon - i > 10) {
			out += '&';
			continue;
		}
		std::string name = text.substr(i + 1, semicolon - i - 1);
		uint32_t code = 0;
		if (!name.empty() && name[0] == '#') {
			if (name.size() > 1 && (name[1] == 'x' || name[1] == 'X'))
				code = (uint32_t)strtoul(name.c_str() + 2, nullptr, 16);
			else
				code = (uint32_t)strtoul(name.c_str() + 1, nullptr, 10);
		} else {
			for (const Entity& entity : kEntities) {
				if (name == entity.name) {
					code = entity.code;
					break;
				}
			}
		}
		if (code == 0) {
			out += '&';
			continue;
		}
		AppendUtf8(out, code);
		i = semicolon;
	}
	return out;
}

std::string
Origin(const std::string& url)
{
	size_t scheme = url.find("://");
	if (scheme == std::string::npos)
		return std::string();
	size_t slash = url.find('/', scheme + 3);
	return slash == std::string::npos ? url : url.substr(0, slash);
}

std::string
AbsoluteUrl(const std::string& url, const std::string& baseUrl)
{
	if (url.empty())
		return url;
	std::string lowered = Lower(url.substr(0, 12));
	if (lowered.compare(0, 7, "http://") == 0 || lowered.compare(0, 8, "https://") == 0
		|| lowered.compare(0, 7, "mailto:") == 0 || lowered.compare(0, 4, "tel:") == 0)
		return url;
	if (url.compare(0, 2, "//") == 0)
		return "https:" + url;
	std::string origin = Origin(baseUrl);
	if (origin.empty())
		return url;
	if (url[0] == '/')
		return origin + url;
	if (lowered.find(':') != std::string::npos && lowered.find(':') < lowered.find('/'))
		return std::string();	// another scheme
	std::string base = baseUrl;
	size_t query = base.find_first_of("?#");
	if (query != std::string::npos)
		base = base.substr(0, query);
	size_t lastSlash = base.rfind('/');
	if (lastSlash == std::string::npos || lastSlash < origin.size())
		return origin + "/" + url;
	return base.substr(0, lastSlash + 1) + url;
}

std::vector<Block>
ParseHtml(const std::string& html, const std::string& baseUrl)
{
	HtmlBuilder builder(baseUrl);
	return builder.Build(html);
}

std::string
HumanizeIdentifier(const std::string& identifier)
{
	std::string out;
	for (char c : identifier)
		out += (c == '_' || c == '-') ? ' ' : c;
	if (!out.empty())
		out[0] = (char)toupper((unsigned char)out[0]);
	return out;
}

ImageRef
ImageOf(const Json& image, const std::string& alias)
{
	ImageRef ref;
	ref.original = image.Str("url");
	ref.url = ref.original;
	ref.alt = image.Str("alt", image.Str("alternativeText"));
	ref.width = image.Int("width", 0);
	ref.height = image.Int("height", 0);
	for (const Json& variation : image["variations"].Items()) {
		if (variation.Str("alias") == alias && !variation.Str("url").empty()) {
			ref.url = variation.Str("url");
			ref.width = variation.Int("width", ref.width);
			ref.height = variation.Int("height", ref.height);
			break;
		}
	}
	return ref;
}

ContentDoc
BuildContentDoc(const Json& content, const std::string& imageAlias)
{
	ContentDoc doc;
	doc.contentId = content.Int("id", 0);
	doc.title = content.Str("name");
	doc.className = content.Str("className");
	doc.classIdentifier = content.Str("classIdentifier");
	doc.published = content.Str("published");
	doc.modified = content.Str("modified");
	doc.url = content.Str("url");
	doc.locationId = content["location"].Int("id", content.Int("mainLocationId", 0));
	for (const Json& language : content["languages"].Items())
		if (language.IsString())
			doc.languages.push_back(language.AsString());
	std::string base = doc.url.empty() ? content.Str("href") : doc.url;
	AddText(doc.text, doc.title);

	for (const auto& member : content["fields"].Members()) {
		const std::string& identifier = member.first;
		const Json& value = member.second;
		std::string label = HumanizeIdentifier(identifier);
		if (value.IsNull())
			continue;
		if (value.IsString()) {
			const std::string& text = value.AsString();
			if (text.empty() || text == doc.title)
				continue;
			// A datatype the contract does not convert yet arrives serialized (gap G11): not shown.
			if (text.find("|#") != std::string::npos)
				continue;
			doc.blocks.push_back(FieldLine(label, text));
			AddText(doc.text, text);
			continue;
		}
		if (value.IsNumber()) {
			doc.blocks.push_back(FieldLine(label, value.ToText()));
			continue;
		}
		if (value.IsBool()) {
			Block block = FieldLine(label, std::string());
			block.runs.clear();
			block.boolValue = value.AsBool() ? 1 : 0;
			doc.blocks.push_back(block);
			continue;
		}
		if (value.IsObject() && (value.Get("html").IsString() || value.Get("text").IsString())
			&& !value.Has("url")) {
			std::string html = value.Str("html");
			std::vector<Block> blocks = html.empty() ? std::vector<Block>() : ParseHtml(html, base);
			if (blocks.empty() && !value.Str("text").empty())
				blocks.push_back(FieldLine(std::string(), value.Str("text")));
			for (Block& block : blocks) {
				if (block.kind == Block::Field)
					block.kind = Block::Paragraph;
				if (block.kind == Block::Image) {
					ImageRef ref;
					ref.url = ref.original = block.src;
					ref.alt = block.alt;
					doc.images.push_back(ref);
				}
				doc.blocks.push_back(block);
			}
			continue;
		}
		if (IsImageValue(value)) {
			ImageRef ref = ImageOf(value, imageAlias);
			bool known = false;
			for (const ImageRef& image : doc.images)
				known = known || image.original == ref.original;
			if (known)
				continue;
			doc.images.push_back(ref);
			Block block;
			block.kind = Block::Image;
			block.src = ref.url;
			block.alt = ref.alt;
			doc.blocks.push_back(block);
			continue;
		}
		if (value.IsObject() && value.Has("latitude") && value.Has("longitude")) {
			std::string latitude = value["latitude"].ToText();
			std::string longitude = value["longitude"].ToText();
			std::string text = value.Str("address");
			if (text.empty())
				text = latitude + ", " + longitude;
			doc.blocks.push_back(FieldLine(label, text, "https://www.openstreetmap.org/?mlat=" + latitude
				+ "&mlon=" + longitude + "#map=16/" + latitude + "/" + longitude));
			continue;
		}
		if (value.IsObject() && value.Get("url").IsString() && (value.Has("fileName") || value.Has("size"))) {
			std::string name = value.Str("fileName", value.Str("url"));
			doc.blocks.push_back(FieldLine(label, name, AbsoluteUrl(value.Str("url"), base)));
			continue;
		}
		if (value.IsObject() && value.Get("url").IsString()) {
			std::string url = AbsoluteUrl(value.Str("url"), base);
			std::string text = value.Str("text");
			doc.blocks.push_back(FieldLine(label, text.empty() ? url : text, url));
			continue;
		}
		if (IsRelationValue(value)) {
			int64_t location = value.Int("mainLocationId", 0);
			doc.blocks.push_back(FieldLine(label, value.Str("name"),
				location > 0 ? "route:/location/" + std::to_string(location) : value.Str("url")));
			continue;
		}
		if (value.IsObject() && value["columns"].IsArray() && value["rows"].IsArray()) {
			Block header;
			header.kind = Block::TableRow;
			std::string line;
			for (const Json& column : value["columns"].Items())
				line += (line.empty() ? "" : " | ") + (column.IsString() ? column.AsString() : column.Str("name"));
			Run run;
			run.text = line;
			run.style = kBold;
			header.runs.push_back(run);
			if (!line.empty())
				doc.blocks.push_back(header);
			for (const Json& row : value["rows"].Items()) {
				Block block;
				block.kind = Block::TableRow;
				std::string cells;
				const Json& list = row.IsArray() ? row : row["columns"];
				for (const Json& cell : list.Items())
					cells += (cells.empty() ? "" : " | ") + cell.ToText();
				Run cellRun;
				cellRun.text = cells;
				block.runs.push_back(cellRun);
				doc.blocks.push_back(block);
			}
			continue;
		}
		if (value.IsArray() && value.Size() > 0) {
			// Relations open in the app; authors, countries and selections are a list of names.
			if (IsRelationValue(value.At(0))) {
				for (const Json& item : value.Items()) {
					int64_t location = item.Int("mainLocationId", 0);
					doc.blocks.push_back(FieldLine(label, item.Str("name"),
						location > 0 ? "route:/location/" + std::to_string(location) : item.Str("url")));
				}
				continue;
			}
			std::string names;
			for (const Json& item : value.Items()) {
				std::string name = item.IsObject() ? item.Str("name", item.Str("keyword")) : item.ToText();
				if (!name.empty())
					names += (names.empty() ? "" : ", ") + name;
			}
			if (!names.empty()) {
				doc.blocks.push_back(FieldLine(label, names));
				AddText(doc.text, names);
			}
			continue;
		}
		// Any other shape (metadata, prices without a renderer here) is left out rather than shown raw.
	}

	for (const Block& block : doc.blocks)
		if (block.kind != Block::Field)
			AddText(doc.text, block.PlainText());
	return doc;
}

} // namespace expapp
