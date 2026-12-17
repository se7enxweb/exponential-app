// SPDX-License-Identifier: GPL-2.0-or-later
#include "FieldCodec.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace expapp {

namespace {

std::string
Trim(const std::string& text)
{
	size_t start = text.find_first_not_of(" \t\r\n");
	if (start == std::string::npos)
		return std::string();
	size_t end = text.find_last_not_of(" \t\r\n");
	return text.substr(start, end - start + 1);
}

bool
AllDigits(const std::string& text, size_t from = 0)
{
	if (text.size() <= from)
		return false;
	for (size_t i = from; i < text.size(); i++)
		if (text[i] < '0' || text[i] > '9')
			return false;
	return true;
}

bool
ParseDate(const std::string& text, int64_t& year, unsigned& month, unsigned& day)
{
	int y, m, d;
	char tail;
	if (sscanf(text.c_str(), "%4d-%2d-%2d%c", &y, &m, &d, &tail) != 3)
		return false;
	if (m < 1 || m > 12 || d < 1 || d > 31)
		return false;
	static const int kDays[] = {31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
	bool leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
	if (d > kDays[m - 1] || (m == 2 && d == 29 && !leap))
		return false;
	year = y;
	month = (unsigned)m;
	day = (unsigned)d;
	return true;
}

bool
ParseTime(const std::string& text, int& hour, int& minute, int& second)
{
	char tail;
	second = 0;
	int n = sscanf(text.c_str(), "%2d:%2d:%2d%c", &hour, &minute, &second, &tail);
	if (n != 2 && n != 3)
		return false;
	return hour >= 0 && hour < 24 && minute >= 0 && minute < 60 && second >= 0 && second < 60;
}

bool
ValidEmail(const std::string& text)
{
	size_t at = text.find('@');
	if (at == std::string::npos || at == 0 || text.find('@', at + 1) != std::string::npos)
		return false;
	size_t dot = text.find('.', at);
	return dot != std::string::npos && dot > at + 1 && dot + 1 < text.size() && text.find(' ') == std::string::npos;
}

bool
ValidIsbn(const std::string& text)
{
	std::string digits;
	for (char c : text)
		if ((c >= '0' && c <= '9') || c == 'X' || c == 'x')
			digits += (char)(c == 'x' ? 'X' : c);
	if (digits.size() == 10) {
		int sum = 0;
		for (int i = 0; i < 10; i++) {
			int value = digits[i] == 'X' ? (i == 9 ? 10 : -100) : digits[i] - '0';
			sum += value * (10 - i);
		}
		return sum >= 0 && sum % 11 == 0;
	}
	if (digits.size() == 13 && digits.find('X') == std::string::npos) {
		int sum = 0;
		for (int i = 0; i < 13; i++)
			sum += (digits[i] - '0') * (i % 2 == 0 ? 1 : 3);
		return sum % 10 == 0;
	}
	return false;
}

} // namespace

bool
IsHiddenDatatype(const std::string& datatype)
{
	return datatype == "ezuser" || datatype == "ezpassword";
}

EditorKind
EditorFor(const std::string& datatype)
{
	if (IsHiddenDatatype(datatype))
		return EditorKind::Hidden;
	if (datatype == "ezstring" || datatype == "ezemail" || datatype == "ezisbn")
		return EditorKind::Line;
	if (datatype == "eztext")
		return EditorKind::Text;
	if (datatype == "ezinteger")
		return EditorKind::Integer;
	if (datatype == "ezfloat")
		return EditorKind::Decimal;
	if (datatype == "ezboolean")
		return EditorKind::Switch;
	if (datatype == "ezdate")
		return EditorKind::Date;
	if (datatype == "ezdatetime")
		return EditorKind::DateTime;
	if (datatype == "eztime")
		return EditorKind::Time;
	if (datatype == "ezurl")
		return EditorKind::Url;
	if (datatype == "ezkeyword")
		return EditorKind::Keywords;
	if (datatype == "ezselection")
		return EditorKind::Selection;
	if (datatype == "ezobjectrelation")
		return EditorKind::Relation;
	if (datatype == "ezobjectrelationlist")
		return EditorKind::RelationList;
	// Rich text (ezxmltext, ezrichtext), images, files, media and the extended datatypes are edited on the
	// website from the Haiku app: no native editor for them yet, and the app never pretends to have one.
	return EditorKind::Website;
}

int64_t
DaysFromCivil(int64_t y, unsigned m, unsigned d)
{
	y -= m <= 2;
	const int64_t era = (y >= 0 ? y : y - 399) / 400;
	const unsigned yoe = (unsigned)(y - era * 400);
	const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
	const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
	return era * 146097 + (int64_t)doe - 719468;
}

void
CivilFromDays(int64_t z, int64_t& year, unsigned& month, unsigned& day)
{
	z += 719468;
	const int64_t era = (z >= 0 ? z : z - 146096) / 146097;
	const unsigned doe = (unsigned)(z - era * 146097);
	const unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
	const int64_t y = (int64_t)yoe + era * 400;
	const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
	const unsigned mp = (5 * doy + 2) / 153;
	day = doy - (153 * mp + 2) / 5 + 1;
	month = mp < 10 ? mp + 3 : mp - 9;
	year = y + (month <= 2);
}

Encoded
EncodeField(const FieldValue& field, bool required, int tzOffsetSeconds)
{
	Encoded out;
	EditorKind kind = EditorFor(field.datatype);
	std::string text = kind == EditorKind::Text ? field.text : Trim(field.text);

	if (kind == EditorKind::Switch) {
		out.value = field.checked ? "1" : "0";
		return out;
	}
	if (text.empty()) {
		if (required) {
			out.ok = false;
			out.error = "This field is required.";
		}
		return out;
	}

	switch (kind) {
		case EditorKind::Line:
			if (field.datatype == "ezemail" && !ValidEmail(text)) {
				out.ok = false;
				out.error = "Enter a valid email address.";
			} else if (field.datatype == "ezisbn" && !ValidIsbn(text)) {
				out.ok = false;
				out.error = "Enter a valid ISBN.";
			}
			out.value = text;
			break;
		case EditorKind::Text:
		case EditorKind::Keywords:
			out.value = text;
			if (kind == EditorKind::Keywords) {
				std::string joined;
				size_t start = 0;
				while (start <= text.size()) {
					size_t end = text.find(',', start);
					if (end == std::string::npos)
						end = text.size();
					std::string word = Trim(text.substr(start, end - start));
					if (!word.empty())
						joined += (joined.empty() ? "" : ", ") + word;
					start = end + 1;
				}
				out.value = joined;
			}
			break;
		case EditorKind::Integer:
			if (!AllDigits(text, text[0] == '-' ? 1 : 0)) {
				out.ok = false;
				out.error = "Enter a whole number.";
			}
			out.value = text;
			break;
		case EditorKind::Decimal: {
			std::string normalized;
			int separators = 0;
			for (char c : text) {
				if (c == ',' || c == '.') {
					separators++;
					normalized += '.';
				} else if (c == ' ' || c == '\'') {
					continue;
				} else {
					normalized += c;
				}
			}
			char* end = nullptr;
			strtod(normalized.c_str(), &end);
			if (separators > 1 || end == nullptr || *end != '\0' || normalized == "." || normalized == "-") {
				out.ok = false;
				out.error = "Enter a number.";
			}
			out.value = normalized;
			break;
		}
		case EditorKind::Date: {
			int64_t y;
			unsigned m, d;
			if (!ParseDate(text, y, m, d)) {
				out.ok = false;
				out.error = "Enter a date as YYYY-MM-DD.";
				break;
			}
			out.value = std::to_string(DaysFromCivil(y, m, d) * 86400);
			break;
		}
		case EditorKind::DateTime: {
			int64_t y;
			unsigned m, d;
			int hour = 0, minute = 0, second = 0;
			std::string datePart = text.substr(0, text.find(' '));
			std::string timePart = text.find(' ') == std::string::npos ? "00:00" : Trim(text.substr(text.find(' ')));
			if (!ParseDate(datePart, y, m, d) || !ParseTime(timePart, hour, minute, second)) {
				out.ok = false;
				out.error = "Enter a date and time as YYYY-MM-DD HH:MM.";
				break;
			}
			int64_t local = DaysFromCivil(y, m, d) * 86400 + hour * 3600 + minute * 60 + second;
			out.value = std::to_string(local - tzOffsetSeconds);
			break;
		}
		case EditorKind::Time: {
			int hour, minute, second;
			if (!ParseTime(text, hour, minute, second)) {
				out.ok = false;
				out.error = "Enter a time as HH:MM.";
				break;
			}
			char buffer[16];
			if (text.size() > 5)
				snprintf(buffer, sizeof(buffer), "%02d:%02d:%02d", hour, minute, second);
			else
				snprintf(buffer, sizeof(buffer), "%02d:%02d", hour, minute);
			out.value = buffer;
			break;
		}
		case EditorKind::Url: {
			if (text.compare(0, 7, "http://") != 0 && text.compare(0, 8, "https://") != 0
				&& text.compare(0, 7, "mailto:") != 0 && text[0] != '/') {
				out.ok = false;
				out.error = "Enter an address starting with https://.";
			}
			std::string label = Trim(field.label);
			out.value = label.empty() ? text : text + "|" + label;
			break;
		}
		case EditorKind::Selection: {
			std::string joined;
			size_t start = 0;
			while (start <= text.size()) {
				size_t end = text.find('|', start);
				if (end == std::string::npos)
					end = text.size();
				std::string name = Trim(text.substr(start, end - start));
				if (!name.empty())
					joined += (joined.empty() ? "" : "|") + name;
				start = end + 1;
			}
			out.value = joined;
			break;
		}
		case EditorKind::Relation:
			if (!AllDigits(text)) {
				out.ok = false;
				out.error = "Enter an object id.";
			}
			out.value = text;
			break;
		case EditorKind::RelationList: {
			std::string joined;
			std::string current;
			for (size_t i = 0; i <= text.size(); i++) {
				char c = i < text.size() ? text[i] : ',';
				if (c >= '0' && c <= '9') {
					current += c;
				} else if (c == ',' || c == '-' || c == ' ') {
					if (!current.empty())
						joined += (joined.empty() ? "" : "-") + current;
					current.clear();
				} else {
					out.ok = false;
					out.error = "Enter object ids separated by commas.";
				}
			}
			out.value = joined;
			break;
		}
		case EditorKind::Switch:
		case EditorKind::Hidden:
		case EditorKind::Website:
			out.value = text;
			break;
	}
	return out;
}

FieldValue
DecodeField(const std::string& identifier, const std::string& datatype, const std::string& value, bool checked,
	int tzOffsetSeconds)
{
	FieldValue field;
	field.identifier = identifier;
	field.datatype = datatype;
	field.checked = checked || value == "1";
	EditorKind kind = EditorFor(datatype);
	if ((kind == EditorKind::Date || kind == EditorKind::DateTime) && AllDigits(value) && value != "0") {
		int64_t seconds = strtoll(value.c_str(), nullptr, 10);
		if (kind == EditorKind::DateTime)
			seconds += tzOffsetSeconds;
		int64_t days = seconds >= 0 ? seconds / 86400 : (seconds - 86399) / 86400;
		int64_t rest = seconds - days * 86400;
		int64_t y;
		unsigned m, d;
		CivilFromDays(days, y, m, d);
		char buffer[32];
		if (kind == EditorKind::Date)
			snprintf(buffer, sizeof(buffer), "%04lld-%02u-%02u", (long long)y, m, d);
		else
			snprintf(buffer, sizeof(buffer), "%04lld-%02u-%02u %02d:%02d", (long long)y, m, d, (int)(rest / 3600),
				(int)(rest % 3600 / 60));
		field.text = buffer;
	} else if (kind == EditorKind::Url) {
		size_t bar = value.find('|');
		field.text = value.substr(0, bar);
		if (bar != std::string::npos)
			field.label = value.substr(bar + 1);
	} else if (kind == EditorKind::RelationList) {
		std::string text;
		for (char c : value)
			text += c == '-' ? ',' : c;
		field.text = text;
	} else if ((kind == EditorKind::Date || kind == EditorKind::DateTime) && value == "0") {
		field.text.clear();
	} else {
		field.text = value;
	}
	return field;
}

Json
FieldInputs(const std::vector<std::pair<std::string, std::string>>& values)
{
	Json list = Json::MakeArray();
	for (const auto& value : values) {
		Json item = Json::MakeObject();
		item.Set("identifier", Json::MakeString(value.first));
		item.Set("value", Json::MakeString(value.second));
		list.Push(item);
	}
	return list;
}

} // namespace expapp
