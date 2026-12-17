// SPDX-License-Identifier: GPL-2.0-or-later
// A small JSON value with ordered objects. The app needs the order of an answer's keys (spec gap G14: without the
// class contract the fields are shown in the order the server sent them), which BMessage does not promise.
#ifndef EXP_CORE_JSON_H
#define EXP_CORE_JSON_H

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace expapp {

class Json {
public:
	enum Type { Null, Bool, Number, String, Array, Object };

	Json() = default;
	static Json MakeBool(bool value);
	static Json MakeNumber(double value);
	static Json MakeString(const std::string& value);
	static Json MakeArray();
	static Json MakeObject();

	static Json Parse(const std::string& text, std::string* error = nullptr);
	std::string Dump() const;

	Type GetType() const { return fType; }
	bool IsNull() const { return fType == Null; }
	bool IsBool() const { return fType == Bool; }
	bool IsNumber() const { return fType == Number; }
	bool IsString() const { return fType == String; }
	bool IsArray() const { return fType == Array; }
	bool IsObject() const { return fType == Object; }

	bool AsBool(bool fallback = false) const { return fType == Bool ? fBool : fallback; }
	double AsNumber(double fallback = 0) const { return fType == Number ? fNumber : fallback; }
	int64_t AsInt(int64_t fallback = 0) const;
	const std::string& AsString() const { return fString; }
	// The value as text: a string as it is, a number without a trailing ".0", true/false; empty for the rest.
	std::string ToText() const;

	// Arrays.
	size_t Size() const { return fType == Array ? fItems.size() : fType == Object ? fMembers.size() : 0; }
	const Json& At(size_t index) const;
	void Push(const Json& value);
	const std::vector<Json>& Items() const { return fItems; }

	// Objects (insertion order is kept; Set replaces an existing key in place).
	bool Has(const std::string& key) const;
	const Json& Get(const std::string& key) const;
	const Json& operator[](const std::string& key) const { return Get(key); }
	void Set(const std::string& key, const Json& value);
	bool Remove(const std::string& key);
	const std::vector<std::pair<std::string, Json>>& Members() const { return fMembers; }

	// Shortcuts: the member as text/number, or the fallback when it is missing or of another type.
	std::string Str(const std::string& key, const std::string& fallback = "") const;
	int64_t Int(const std::string& key, int64_t fallback = 0) const;
	bool Flag(const std::string& key, bool fallback = false) const;

	static std::string Quote(const std::string& text);

private:
	void DumpTo(std::string& out) const;

	Type fType = Null;
	bool fBool = false;
	double fNumber = 0;
	std::string fString;
	std::vector<Json> fItems;
	std::vector<std::pair<std::string, Json>> fMembers;
};

} // namespace expapp

#endif
