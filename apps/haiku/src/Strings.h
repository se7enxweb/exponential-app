// SPDX-License-Identifier: GPL-2.0-or-later
// The English texts the core decides (error messages, About, field validation) in the user's language.
#ifndef EXP_STRINGS_H
#define EXP_STRINGS_H

#include <String.h>

#include "AppModel.h"
#include "Routes.h"

const char* TranslateCore(const std::string& text);
BString ErrorText(const expapp::ApiError& error);
BString SiteCheckText(expapp::SiteCheck check);
// Replaces "{name}" in a translated text.
BString Format(const char* text, const char* name, const BString& value);

#endif
