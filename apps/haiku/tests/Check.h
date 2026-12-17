// SPDX-License-Identifier: GPL-2.0-or-later
// A very small test harness: the core is tested on a Linux host without Haiku, gtest or any other package.
#ifndef EXP_TESTS_CHECK_H
#define EXP_TESTS_CHECK_H

#include <cstdio>
#include <functional>
#include <sstream>
#include <string>
#include <vector>

namespace check {

struct Case {
	const char* suite;
	const char* name;
	std::function<void()> body;
};

std::vector<Case>& Registry();
int& Failures();
std::string ReadFixture(const std::string& relativePath);	// below the repository root
std::string TemporaryDirectory();

struct Register {
	Register(const char* suite, const char* name, std::function<void()> body)
	{
		Registry().push_back({suite, name, body});
	}
};

template<typename A, typename B>
void
Equal(const A& actual, const B& expected, const char* expression, const char* file, int line)
{
	if (actual == expected)
		return;
	std::ostringstream message;
	message << file << ":" << line << ": " << expression << "\n      actual:   " << actual
		<< "\n      expected: " << expected;
	fprintf(stderr, "    FAIL %s\n", message.str().c_str());
	Failures()++;
}

} // namespace check

#define EXP_CONCAT2(a, b) a##b
#define EXP_CONCAT(a, b) EXP_CONCAT2(a, b)
#define TEST(suite, name) \
	static void suite##_##name(); \
	static check::Register EXP_CONCAT(register_, __LINE__)(#suite, #name, suite##_##name); \
	static void suite##_##name()
#define CHECK(condition) \
	do { \
		if (!(condition)) { \
			fprintf(stderr, "    FAIL %s:%d: %s\n", __FILE__, __LINE__, #condition); \
			check::Failures()++; \
		} \
	} while (0)
#define CHECK_EQ(actual, expected) check::Equal((actual), (expected), #actual " == " #expected, __FILE__, __LINE__)

#endif
