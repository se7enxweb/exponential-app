// SPDX-License-Identifier: GPL-2.0-or-later
// The application: the white-label configuration built into the app, the main window, deep links (argv, the
// {urlScheme}.haiku scheme) and bookmark files opened from Tracker.
#include <stdio.h>

#include <string>
#include <vector>

#include <Application.h>
#include <Catalog.h>

#include "ExpAboutWindow.h"
#include "Backend.h"
#include "Config.h"
#include "Defs.h"
#include "Generated.h"
#include "MainWindow.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "App"

namespace {

expapp::AppConfig
LoadConfig()
{
	std::vector<std::string> warnings;
	expapp::AppConfig config = expapp::AppConfig::FromJson(kAppConfigJson, &warnings);
	for (const std::string& warning : warnings)
		fprintf(stderr, "app.config.json: %s\n", warning.c_str());
	return config;
}

class ExpApp : public BApplication {
public:
	ExpApp(const expapp::AppConfig& config)
		:
		BApplication(config.Signature().c_str()),
		fBackend(config),
		fWindow(NULL)
	{
	}

	Backend& TheBackendInstance() { return fBackend; }

	virtual void ReadyToRun()
	{
		fBackend.InstallBookmarkType();
		fWindow = new MainWindow();
		fWindow->Show();
		for (const std::string& route : fPending)
			Open(route);
		fPending.clear();
	}

	virtual void ArgvReceived(int32 argc, char** argv)
	{
		for (int32 i = 1; i < argc; i++) {
			if (fWindow == NULL)
				fPending.push_back(argv[i]);
			else
				Open(argv[i]);
		}
	}

	virtual void RefsReceived(BMessage* message)
	{
		entry_ref ref;
		for (int32 i = 0; message->FindRef("refs", i, &ref) == B_OK; i++) {
			Bookmark bookmark;
			if (!Backend::ReadBookmarkFile(ref, bookmark))
				continue;
			std::string route = "/s/" + bookmark.siteId;
			std::string location = bookmark.locationId > 0
				? "/location/" + std::to_string(bookmark.locationId)
				: "/content/" + std::to_string(bookmark.contentId);
			if (fWindow == NULL) {
				fPending.push_back(route);
				fPending.push_back(location);
			} else {
				Open(route);
				Open(location);
			}
		}
	}

	virtual void AboutRequested()
	{
		(new AboutWindow())->Show();
	}

	virtual void MessageReceived(BMessage* message)
	{
		switch (message->what) {
			case kMsgOpenRoute:
				Open(message->GetString("route", "/"));
				break;
			default:
				BApplication::MessageReceived(message);
		}
	}

private:
	void Open(const std::string& route)
	{
		if (fWindow == NULL)
			return;
		BMessage message(kMsgOpenRoute);
		message.AddString("route", route.c_str());
		fWindow->PostMessage(&message);
	}

	Backend fBackend;
	MainWindow* fWindow;
	std::vector<std::string> fPending;
};

} // namespace

Backend&
TheBackend()
{
	return static_cast<ExpApp*>(be_app)->TheBackendInstance();
}

int
main()
{
	ExpApp app(LoadConfig());
	app.Run();
	return 0;
}
