// SPDX-License-Identifier: GPL-2.0-or-later
// exp_core_tests [suite]: runs every test case, or those of one suite; exit status 1 when one fails.
#include "Check.h"

#include <cstdlib>
#include <cstring>
#include <unistd.h>

namespace check {

std::vector<Case>&
Registry()
{
	static std::vector<Case> cases;
	return cases;
}

int&
Failures()
{
	static int failures = 0;
	return failures;
}

std::string
ReadFixture(const std::string& relativePath)
{
	std::string path = std::string(EXP_REPO_DIR) + "/" + relativePath;
	FILE* file = fopen(path.c_str(), "rb");
	if (file == nullptr) {
		fprintf(stderr, "    FAIL cannot read %s\n", path.c_str());
		Failures()++;
		return std::string();
	}
	std::string out;
	char buffer[8192];
	size_t read;
	while ((read = fread(buffer, 1, sizeof(buffer), file)) > 0)
		out.append(buffer, read);
	fclose(file);
	return out;
}

std::string
TemporaryDirectory()
{
	char pattern[] = "/tmp/exp-haiku-test-XXXXXX";
	const char* tmp = getenv("TMPDIR");
	std::string base = tmp != nullptr && tmp[0] != '\0' ? std::string(tmp) + "/exp-haiku-test-XXXXXX" : pattern;
	std::vector<char> buffer(base.begin(), base.end());
	buffer.push_back('\0');
	char* made = mkdtemp(buffer.data());
	return made != nullptr ? std::string(made) : std::string(".");
}

} // namespace check

int
main(int argc, char** argv)
{
	const char* only = argc > 1 ? argv[1] : nullptr;
	int run = 0;
	for (const check::Case& test : check::Registry()) {
		if (only != nullptr && strcmp(only, test.suite) != 0)
			continue;
		int before = check::Failures();
		test.body();
		run++;
		printf("%s %s.%s\n", check::Failures() == before ? "PASS" : "FAIL", test.suite, test.name);
	}
	if (run == 0) {
		fprintf(stderr, "no test case ran\n");
		return 1;
	}
	printf("%d test cases, %d failed checks\n", run, check::Failures());
	return check::Failures() == 0 ? 0 : 1;
}
