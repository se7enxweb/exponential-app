// SPDX-License-Identifier: GPL-2.0-or-later
// Field editors per datatype (spec 9): which editor a datatype gets on Haiku, how the form's text becomes the
// FieldInput value the server expects, and the local validation before a save.
#ifndef EXP_CORE_FIELDCODEC_H
#define EXP_CORE_FIELDCODEC_H

#include <cstdint>
#include <string>
#include <vector>

#include "JsonValue.h"

namespace expapp {

enum class EditorKind {
	Line,		// BTextControl: ezstring, ezemail, ezisbn
	Text,		// multi-line BTextView: eztext
	Integer,	// ezinteger
	Decimal,	// ezfloat (the user's decimal separator accepted, "." written)
	Switch,		// BCheckBox: ezboolean
	Date,		// YYYY-MM-DD, written as a Unix timestamp (UTC midnight)
	DateTime,	// YYYY-MM-DD HH:MM in the device time zone, written as a Unix timestamp
	Time,		// HH:MM or HH:MM:SS
	Url,		// address + label, "url|label"
	Keywords,	// "a, b, c"
	Selection,	// option names, "|" separated
	Relation,	// one object id
	RelationList,	// object ids, "57-58-59"
	Hidden,		// ezuser, ezpassword: never shown
	Website		// everything else: shown read-only with "Edit on the website"
};

EditorKind EditorFor(const std::string& datatype);
bool IsHiddenDatatype(const std::string& datatype);

struct FieldValue {
	std::string identifier;
	std::string datatype;
	std::string text;		// what the form holds
	std::string label;		// ezurl: the link text
	bool checked = false;	// ezboolean
};

struct Encoded {
	bool ok = true;
	std::string value;
	std::string error;		// English message key when !ok
};

// tzOffsetSeconds is the device's offset from UTC (east positive), used for ezdatetime.
Encoded EncodeField(const FieldValue& field, bool required, int tzOffsetSeconds = 0);
// The form text of a stored value (GraphQL formFields.value), the inverse of EncodeField.
FieldValue DecodeField(const std::string& identifier, const std::string& datatype, const std::string& value,
	bool checked, int tzOffsetSeconds = 0);

// The FieldInput list of a mutation: [{"identifier":..,"value":..}].
Json FieldInputs(const std::vector<std::pair<std::string, std::string>>& values);

// Days since 1970-01-01 of a civil date (no time zone), for the date editors.
int64_t DaysFromCivil(int64_t year, unsigned month, unsigned day);
void CivilFromDays(int64_t days, int64_t& year, unsigned& month, unsigned& day);

} // namespace expapp

#endif
