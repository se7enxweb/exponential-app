// SPDX-License-Identifier: GPL-2.0-or-later
#include "Strings.h"

#include <Catalog.h>

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "Core"

// The texts of apps/haiku/core, marked so collectcatkeys puts them in the catalog.
static const char* kCoreTexts[] = {
	B_TRANSLATE_MARK("This field is required."),
	B_TRANSLATE_MARK("Enter a valid email address."),
	B_TRANSLATE_MARK("Enter a valid ISBN."),
	B_TRANSLATE_MARK("Enter a whole number."),
	B_TRANSLATE_MARK("Enter a number."),
	B_TRANSLATE_MARK("Enter a date as YYYY-MM-DD."),
	B_TRANSLATE_MARK("Enter a date and time as YYYY-MM-DD HH:MM."),
	B_TRANSLATE_MARK("Enter a time as HH:MM."),
	B_TRANSLATE_MARK("Enter an address starting with https://."),
	B_TRANSLATE_MARK("Enter an object id."),
	B_TRANSLATE_MARK("Enter object ids separated by commas."),
	B_TRANSLATE_MARK("Built on the Exponential App"),
	B_TRANSLATE_MARK("Version"),
	B_TRANSLATE_MARK("Development build"),
	B_TRANSLATE_MARK("Documentation"),
	B_TRANSLATE_MARK("doc.exponential.earth \xE2\x80\x94 Documentation"),
	B_TRANSLATE_MARK("Headless contract guide"),
	B_TRANSLATE_MARK("OAuth for apps guide"),
	B_TRANSLATE_MARK("eZpedia"),
	B_TRANSLATE_MARK("exponential.earth"),
	B_TRANSLATE_MARK("doc.exponential.earth"),
	B_TRANSLATE_MARK("Try it online"),
	B_TRANSLATE_MARK("Flutter web app"),
	B_TRANSLATE_MARK("Web app"),
	B_TRANSLATE_MARK("About the web app"),
	B_TRANSLATE_MARK("Copyright"),
	B_TRANSLATE_MARK("License"),
	B_TRANSLATE_MARK("GNU General Public License v2.0 or later (GPL-2.0-or-later)"),
	B_TRANSLATE_MARK("Show the license"),
	B_TRANSLATE_MARK("Credits"),
	B_TRANSLATE_MARK("The Exponential community"),
	B_TRANSLATE_MARK("Open-source components"),
	B_TRANSLATE_MARK("Support"),
	B_TRANSLATE_MARK("Forum"),
	B_TRANSLATE_MARK("Issues"),
	B_TRANSLATE_MARK("Commercial support by 7x"),
	B_TRANSLATE_MARK("Extending"),
	B_TRANSLATE_MARK("White-label configuration: config/app.config.json"),
	B_TRANSLATE_MARK("Field editors: apps/haiku/core/FieldCodec.cpp (spec 9)"),
	B_TRANSLATE_MARK("Client library: exponentialcms-client-haiku"),
	B_TRANSLATE_MARK("Source code"),
	B_TRANSLATE_MARK("Build your own"),
	B_TRANSLATE_MARK("Clone the repository, edit config/app.config.json, then build apps/haiku as its README says."),
	B_TRANSLATE_MARK("Store checklist"),
	B_TRANSLATE_MARK("Links"),
	B_TRANSLATE_MARK("Privacy"),
	B_TRANSLATE_MARK("Help & documentation"),
	B_TRANSLATE_MARK("Report an issue"),
	B_TRANSLATE_MARK("7x"),
};

const char*
TranslateCore(const std::string& text)
{
	// Only texts of the list above are translated (their pointers live as long as the app); anything else is a
	// value from the site or the configuration and is shown as it is by the caller.
	for (const char* known : kCoreTexts) {
		if (text == known)
			return B_TRANSLATE_NOCOLLECT(known);
	}
	return nullptr;
}

BString
Format(const char* text, const char* name, const BString& value)
{
	BString out(text);
	BString placeholder;
	placeholder << "{" << name << "}";
	out.ReplaceAll(placeholder.String(), value.String());
	return out;
}

BString
ErrorText(const expapp::ApiError& error)
{
	using expapp::ErrorKind;
	switch (error.kind) {
		case ErrorKind::None:
			return BString();
		case ErrorKind::Network:
			return B_TRANSLATE("No connection. Check your network and try again.");
		case ErrorKind::SignInAgain:
			return B_TRANSLATE("Your sign-in has expired. Please sign in again.");
		case ErrorKind::Forbidden:
			return B_TRANSLATE("You don't have permission to do this.");
		case ErrorKind::NotFound:
			return B_TRANSLATE("Not found, or not visible to you.");
		case ErrorKind::RateLimited: {
			BString seconds;
			seconds << error.retryAfter;
			return Format(B_TRANSLATE("Too many requests. Please wait {seconds} seconds."), "seconds", seconds);
		}
		case ErrorKind::BadInput:
			return error.message.empty() ? BString(B_TRANSLATE("Please check your input."))
				: BString(error.message.c_str());
		case ErrorKind::Conflict:
			return B_TRANSLATE("Someone published a newer version.");
		case ErrorKind::Disabled:
			return B_TRANSLATE("This feature is switched off on this site.");
		case ErrorKind::Server:
			return Format(B_TRANSLATE("The site had a problem. Request ID: {id}"), "id",
				error.requestId.empty() ? BString("-") : BString(error.requestId.c_str()));
		case ErrorKind::Unknown:
			break;
	}
	return B_TRANSLATE("Something went wrong.");
}

BString
SiteCheckText(expapp::SiteCheck check)
{
	using expapp::SiteCheck;
	switch (check) {
		case SiteCheck::Ok:
			return BString();
		case SiteCheck::NotReachable:
			return B_TRANSLATE("The site cannot be reached.");
		case SiteCheck::NotExponential:
			return B_TRANSLATE("This is not an Exponential site.");
		case SiteCheck::ApiDisabled:
			return B_TRANSLATE("The site has its content API switched off.");
		case SiteCheck::TooOld:
			return B_TRANSLATE("The site runs an Exponential version older than 6.0.15.");
		case SiteCheck::NotHttps:
			return B_TRANSLATE("Only https:// addresses can be added.");
	}
	return BString();
}
