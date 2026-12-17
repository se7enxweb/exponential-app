// SPDX-License-Identifier: GPL-2.0-or-later
#include "JsonValue.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace expapp {

namespace {

const Json kNull;

struct Parser {
	const std::string& text;
	size_t at = 0;
	std::string error;
	int depth = 0;

	explicit Parser(const std::string& t) : text(t) {}

	void Space()
	{
		while (at < text.size() && (text[at] == ' ' || text[at] == '\t' || text[at] == '\n' || text[at] == '\r'))
			at++;
	}

	bool Fail(const char* message)
	{
		if (error.empty()) {
			char buffer[64];
			snprintf(buffer, sizeof(buffer), " at offset %zu", at);
			error = std::string(message) + buffer;
		}
		return false;
	}

	bool Literal(const char* word)
	{
		size_t length = std::char_traits<char>::length(word);
		if (text.compare(at, length, word) != 0)
			return Fail("unexpected token");
		at += length;
		return true;
	}

	static void AppendUtf8(std::string& out, uint32_t code)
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
		} else {
			out += (char)(0xF0 | (code >> 18));
			out += (char)(0x80 | ((code >> 12) & 0x3F));
			out += (char)(0x80 | ((code >> 6) & 0x3F));
			out += (char)(0x80 | (code & 0x3F));
		}
	}

	bool Hex4(uint32_t& code)
	{
		if (at + 4 > text.size())
			return Fail("short \\u escape");
		code = 0;
		for (int i = 0; i < 4; i++) {
			char c = text[at++];
			code <<= 4;
			if (c >= '0' && c <= '9')
				code |= c - '0';
			else if (c >= 'a' && c <= 'f')
				code |= c - 'a' + 10;
			else if (c >= 'A' && c <= 'F')
				code |= c - 'A' + 10;
			else
				return Fail("bad \\u escape");
		}
		return true;
	}

	bool String(std::string& out)
	{
		at++; // the opening quote
		while (at < text.size()) {
			char c = text[at++];
			if (c == '"')
				return true;
			if (c != '\\') {
				out += c;
				continue;
			}
			if (at >= text.size())
				break;
			char e = text[at++];
			switch (e) {
				case '"': out += '"'; break;
				case '\\': out += '\\'; break;
				case '/': out += '/'; break;
				case 'b': out += '\b'; break;
				case 'f': out += '\f'; break;
				case 'n': out += '\n'; break;
				case 'r': out += '\r'; break;
				case 't': out += '\t'; break;
				case 'u': {
					uint32_t code;
					if (!Hex4(code))
						return false;
					if (code >= 0xD800 && code < 0xDC00 && at + 1 < text.size() && text[at] == '\\'
						&& text[at + 1] == 'u') {
						at += 2;
						uint32_t low;
						if (!Hex4(low))
							return false;
						if (low >= 0xDC00 && low < 0xE000)
							code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
					}
					AppendUtf8(out, code);
					break;
				}
				default:
					return Fail("bad escape");
			}
		}
		return Fail("unterminated string");
	}

	bool Value(Json& out)
	{
		if (++depth > 200)
			return Fail("nested too deeply");
		Space();
		if (at >= text.size())
			return Fail("unexpected end");
		char c = text[at];
		bool ok = true;
		if (c == '{') {
			out = Json::MakeObject();
			at++;
			Space();
			if (at < text.size() && text[at] == '}') {
				at++;
			} else {
				while (ok) {
					Space();
					if (at >= text.size() || text[at] != '"') {
						ok = Fail("expected a key");
						break;
					}
					std::string key;
					if (!(ok = String(key)))
						break;
					Space();
					if (at >= text.size() || text[at] != ':') {
						ok = Fail("expected ':'");
						break;
					}
					at++;
					Json member;
					if (!(ok = Value(member)))
						break;
					out.Set(key, member);
					Space();
					if (at < text.size() && text[at] == ',') {
						at++;
						continue;
					}
					if (at < text.size() && text[at] == '}') {
						at++;
						break;
					}
					ok = Fail("expected ',' or '}'");
				}
			}
		} else if (c == '[') {
			out = Json::MakeArray();
			at++;
			Space();
			if (at < text.size() && text[at] == ']') {
				at++;
			} else {
				while (ok) {
					Json item;
					if (!(ok = Value(item)))
						break;
					out.Push(item);
					Space();
					if (at < text.size() && text[at] == ',') {
						at++;
						continue;
					}
					if (at < text.size() && text[at] == ']') {
						at++;
						break;
					}
					ok = Fail("expected ',' or ']'");
				}
			}
		} else if (c == '"') {
			std::string s;
			ok = String(s);
			out = Json::MakeString(s);
		} else if (c == 't') {
			ok = Literal("true");
			out = Json::MakeBool(true);
		} else if (c == 'f') {
			ok = Literal("false");
			out = Json::MakeBool(false);
		} else if (c == 'n') {
			ok = Literal("null");
			out = Json();
		} else if (c == '-' || (c >= '0' && c <= '9')) {
			size_t start = at;
			if (text[at] == '-')
				at++;
			while (at < text.size() && ((text[at] >= '0' && text[at] <= '9') || text[at] == '.' || text[at] == 'e'
				|| text[at] == 'E' || text[at] == '+' || text[at] == '-'))
				at++;
			std::string number = text.substr(start, at - start);
			char* end = nullptr;
			double value = strtod(number.c_str(), &end);
			if (end == nullptr || *end != '\0')
				ok = Fail("bad number");
			out = Json::MakeNumber(value);
		} else {
			ok = Fail("unexpected character");
		}
		depth--;
		return ok;
	}
};

} // namespace

Json
Json::MakeBool(bool value)
{
	Json json;
	json.fType = Bool;
	json.fBool = value;
	return json;
}

Json
Json::MakeNumber(double value)
{
	Json json;
	json.fType = Number;
	json.fNumber = value;
	return json;
}

Json
Json::MakeString(const std::string& value)
{
	Json json;
	json.fType = String;
	json.fString = value;
	return json;
}

Json
Json::MakeArray()
{
	Json json;
	json.fType = Array;
	return json;
}

Json
Json::MakeObject()
{
	Json json;
	json.fType = Object;
	return json;
}

Json
Json::Parse(const std::string& text, std::string* error)
{
	Parser parser(text);
	Json result;
	bool ok = parser.Value(result);
	if (ok) {
		parser.Space();
		if (parser.at != text.size())
			ok = parser.Fail("trailing characters");
	}
	if (!ok) {
		if (error != nullptr)
			*error = parser.error;
		return Json();
	}
	if (error != nullptr)
		error->clear();
	return result;
}

int64_t
Json::AsInt(int64_t fallback) const
{
	if (fType == Number)
		return (int64_t)llround(fNumber);
	if (fType == String && !fString.empty()) {
		char* end = nullptr;
		long long value = strtoll(fString.c_str(), &end, 10);
		if (end != nullptr && *end == '\0')
			return value;
	}
	return fallback;
}

std::string
Json::ToText() const
{
	switch (fType) {
		case String:
			return fString;
		case Bool:
			return fBool ? "true" : "false";
		case Number: {
			char buffer[64];
			if (std::fabs(fNumber - std::round(fNumber)) < 1e-9 && std::fabs(fNumber) < 1e15)
				snprintf(buffer, sizeof(buffer), "%lld", (long long)llround(fNumber));
			else
				snprintf(buffer, sizeof(buffer), "%.15g", fNumber);
			return buffer;
		}
		default:
			return std::string();
	}
}

const Json&
Json::At(size_t index) const
{
	if (fType != Array || index >= fItems.size())
		return kNull;
	return fItems[index];
}

void
Json::Push(const Json& value)
{
	if (fType != Array) {
		*this = MakeArray();
	}
	fItems.push_back(value);
}

bool
Json::Has(const std::string& key) const
{
	for (const auto& member : fMembers)
		if (member.first == key)
			return true;
	return false;
}

const Json&
Json::Get(const std::string& key) const
{
	if (fType != Object)
		return kNull;
	for (const auto& member : fMembers)
		if (member.first == key)
			return member.second;
	return kNull;
}

void
Json::Set(const std::string& key, const Json& value)
{
	if (fType != Object)
		*this = MakeObject();
	for (auto& member : fMembers) {
		if (member.first == key) {
			member.second = value;
			return;
		}
	}
	fMembers.emplace_back(key, value);
}

bool
Json::Remove(const std::string& key)
{
	for (auto it = fMembers.begin(); it != fMembers.end(); ++it) {
		if (it->first == key) {
			fMembers.erase(it);
			return true;
		}
	}
	return false;
}

std::string
Json::Str(const std::string& key, const std::string& fallback) const
{
	const Json& value = Get(key);
	if (value.IsString())
		return value.fString;
	if (value.IsNumber() || value.IsBool())
		return value.ToText();
	return fallback;
}

int64_t
Json::Int(const std::string& key, int64_t fallback) const
{
	return Get(key).AsInt(fallback);
}

bool
Json::Flag(const std::string& key, bool fallback) const
{
	const Json& value = Get(key);
	return value.IsBool() ? value.fBool : fallback;
}

std::string
Json::Quote(const std::string& text)
{
	std::string out = "\"";
	for (unsigned char c : text) {
		switch (c) {
			case '"': out += "\\\""; break;
			case '\\': out += "\\\\"; break;
			case '\n': out += "\\n"; break;
			case '\r': out += "\\r"; break;
			case '\t': out += "\\t"; break;
			case '\b': out += "\\b"; break;
			case '\f': out += "\\f"; break;
			default:
				if (c < 0x20) {
					char buffer[8];
					snprintf(buffer, sizeof(buffer), "\\u%04x", c);
					out += buffer;
				} else {
					out += (char)c;
				}
		}
	}
	out += '"';
	return out;
}

std::string
Json::Dump() const
{
	std::string out;
	DumpTo(out);
	return out;
}

void
Json::DumpTo(std::string& out) const
{
	switch (fType) {
		case Null: out += "null"; break;
		case Bool: out += fBool ? "true" : "false"; break;
		case Number: out += ToText(); break;
		case String: out += Quote(fString); break;
		case Array:
			out += '[';
			for (size_t i = 0; i < fItems.size(); i++) {
				if (i > 0)
					out += ',';
				fItems[i].DumpTo(out);
			}
			out += ']';
			break;
		case Object:
			out += '{';
			for (size_t i = 0; i < fMembers.size(); i++) {
				if (i > 0)
					out += ',';
				out += Quote(fMembers[i].first);
				out += ':';
				fMembers[i].second.DumpTo(out);
			}
			out += '}';
			break;
	}
}

} // namespace expapp
