// SPDX-License-Identifier: GPL-2.0-or-later
#include "AdminView.h"

#include <Alert.h>
#include <Catalog.h>
#include <Clipboard.h>
#include <LayoutBuilder.h>
#include <ScrollView.h>
#include <Window.h>

#include "Backend.h"
#include "Defs.h"
#include "Lists.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "AdminView"

using expapp::Json;

namespace {

enum {
	kMsgLoaded = 'aLod',
	kMsgMarkRead = 'aMrk',
	kMsgMarkAllRead = 'aMar',
	kMsgPurgeAll = 'aPal',
	kMsgPurgeTags = 'aPtg',
	kMsgPurged = 'aPgd',
	kMsgCopyDiagnostics = 'aCpd',
	kMsgActionDone = 'aAct'
};

BTextView*
ReadOnlyText(const char* name)
{
	BTextView* view = new BTextView(name);
	view->MakeEditable(false);
	view->SetWordWrap(true);
	view->SetStylable(false);
	return view;
}

BString
Disabled(const char* set)
{
	BString text(B_TRANSLATE("Not available on this site"));
	text << "\n\n" << Format(B_TRANSLATE("The site administrator can switch it on: {setting}"), "setting",
		BString("rest.ini [ApiOperationSettings] EnabledSetList[]=") << set);
	return text;
}

} // namespace

AdminView::AdminView(const char* name)
	:
	BView(name, 0),
	fRunner(NULL),
	fGeneration(0)
{
	SetViewUIColor(B_PANEL_BACKGROUND_COLOR);
	fTabs = new BTabView("tabs", B_WIDTH_FROM_LABEL);
	fDashboard = ReadOnlyText("dashboard");
	fNotifications = new BListView("notifications");
	fNotificationStatus = new BStringView("notificationStatus", "");
	fCache = ReadOnlyText("cache");
	fTags = new BTextControl("tags", B_TRANSLATE("Tags, comma separated (c57, l89)"), "", NULL);
	fSystem = ReadOnlyText("system");

	BView* dashboard = new BView(B_TRANSLATE("Dashboard"), 0);
	BLayoutBuilder::Group<>(dashboard, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(new BScrollView("scroll", fDashboard, 0, false, true))
	.End();

	BView* notifications = new BView(B_TRANSLATE("Notifications"), 0);
	BLayoutBuilder::Group<>(notifications, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(fNotificationStatus)
		.Add(new BScrollView("scroll", fNotifications, 0, false, true))
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("markRead", B_TRANSLATE("Mark read"), new BMessage(kMsgMarkRead)))
			.Add(new BButton("markAll", B_TRANSLATE("Mark all read"), new BMessage(kMsgMarkAllRead)))
			.AddGlue()
		.End()
	.End();

	BView* cache = new BView(B_TRANSLATE("Cache"), 0);
	BLayoutBuilder::Group<>(cache, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(new BScrollView("scroll", fCache, 0, false, true))
		.Add(fTags)
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("purgeTags", B_TRANSLATE("Purge these tags"), new BMessage(kMsgPurgeTags)))
			.Add(new BButton("purgeAll", B_TRANSLATE("Purge the whole site cache"), new BMessage(kMsgPurgeAll)))
			.AddGlue()
		.End()
	.End();

	BView* system = new BView(B_TRANSLATE("System"), 0);
	BLayoutBuilder::Group<>(system, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(new BScrollView("scroll", fSystem, 0, false, true))
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("copy", B_TRANSLATE("Copy diagnostic summary"), new BMessage(kMsgCopyDiagnostics)))
			.AddGlue()
		.End()
	.End();

	BView* website = new BView(B_TRANSLATE("Approvals and users"), 0);
	BTextView* websiteText = ReadOnlyText("website");
	websiteText->SetText(B_TRANSLATE("Approvals (A2) and the user directory (A4) are not built into the Haiku app "
		"yet. Use the site's administration in the browser for them."));
	BLayoutBuilder::Group<>(website, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(websiteText)
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("openAdmin", B_TRANSLATE("Open on the website"), new BMessage(kMsgEditOnWebsite)))
			.AddGlue()
		.End()
	.End();

	fTabs->AddTab(dashboard);
	fTabs->AddTab(notifications);
	fTabs->AddTab(cache);
	fTabs->AddTab(system);
	fTabs->AddTab(website);
	BLayoutBuilder::Group<>(this, B_VERTICAL)
		.SetInsets(B_USE_WINDOW_SPACING)
		.Add(fTabs)
	.End();
}

AdminView::~AdminView()
{
	delete fRunner;
}

void
AdminView::AttachedToWindow()
{
	BView::AttachedToWindow();
	for (const char* name : {"markRead", "markAll", "purgeTags", "purgeAll", "copy", "openAdmin"}) {
		BButton* button = dynamic_cast<BButton*>(FindView(name));
		if (button != NULL)
			button->SetTarget(this);
	}
}

void
AdminView::ShowTab(int32 index)
{
	fTabs->Select(index);
}

void
AdminView::StartAutoRefresh(bool on)
{
	delete fRunner;
	fRunner = NULL;
	if (on) {
		BMessage refresh(kMsgAdminRefresh);
		fRunner = new BMessageRunner(BMessenger(this), &refresh, 60000000);
	}
}

void
AdminView::SetText(BTextView* view, const BString& text)
{
	view->SetText(text.String());
}

void
AdminView::Refresh()
{
	int32 generation = ++fGeneration;
	std::string siteId = TheBackend().CurrentSite().id;
	BMessenger target(this);
	SetText(fDashboard, B_TRANSLATE("Loading" B_UTF8_ELLIPSIS));
	Async("admin", [=]() {
		Backend& backend = TheBackend();
		SiteState state = backend.Discover(siteId);
		BMessage reply(kMsgLoaded);
		reply.AddInt32("generation", generation);
		auto has = [&](const char* set) { return state.featureSets.count(set) > 0; };

		// A1 Dashboard: one line per tile whose set is on.
		BString dashboard;
		Answer health, inbox, unread, cache;
		if (has("health")) {
			health = backend.FeatureGet(siteId, "/health/status");
			Json json = Json::Parse(health.body);
			std::string status = json.Str("status");
			dashboard << B_TRANSLATE("System health") << ": "
				<< (health.Ok() && (status == "ok" || status.empty()) ? B_TRANSLATE("All systems normal")
					: B_TRANSLATE("Needs attention")) << "\n";
		}
		if (has("editorial")) {
			inbox = backend.FeatureGet(siteId, "/editorial/inbox?role=approver&limit=1");
			Json json = Json::Parse(inbox.body);
			dashboard << B_TRANSLATE("Waiting for you") << ": " << (int64)json.Int("waitingForMe", 0) << "\n";
		}
		if (has("notifications")) {
			unread = backend.FeatureGet(siteId, "/notifications/unread-count");
			Json json = Json::Parse(unread.body);
			dashboard << B_TRANSLATE("Unread notifications") << ": "
				<< (int64)json.Int("unread", json.Int("count", 0)) << "\n";
		}
		if (has("cache")) {
			cache = backend.FeatureGet(siteId, "/cache/status");
			dashboard << B_TRANSLATE("Cache") << ": " << (cache.Ok() ? B_TRANSLATE("available")
				: ErrorText(cache.apiError).String()) << "\n";
		}
		if (dashboard.IsEmpty()) {
			dashboard = B_TRANSLATE("No admin feature sets are switched on for this site.");
			dashboard << "\n\n" << Format(B_TRANSLATE("The site administrator can switch it on: {setting}"),
				"setting", "rest.ini [ApiOperationSettings] EnabledSetList[]=health");
		}
		reply.AddString("dashboard", dashboard.String());

		// A3 Notifications
		if (has("notifications")) {
			Answer list = backend.FeatureGet(siteId, "/notifications/notifications?limit=50");
			if (list.Ok()) {
				Json json = Json::Parse(list.body);
				const Json& items = json["items"].IsArray() ? json["items"] : json["notifications"];
				for (const Json& item : items.Items()) {
					reply.AddInt64("notificationId", item.Int("id", 0));
					std::string title = item.Str("title", item.Str("label"));
					if (!item.Flag("read", false))
						title = "\xE2\x97\x8F " + title;
					reply.AddString("notificationTitle", title.c_str());
					reply.AddString("notificationText", item.Str("text", item.Str("created")).c_str());
				}
				reply.AddString("notificationStatus", "");
			} else {
				reply.AddString("notificationStatus", ErrorText(list.apiError).String());
			}
		} else {
			reply.AddString("notificationStatus", Disabled("notifications").String());
		}

		// A5 Cache
		reply.AddString("cache", has("cache") ? (cache.Ok() ? cache.body.c_str()
			: ErrorText(cache.apiError).String()) : Disabled("cache").String());

		// A6 System: versions, schema, feature sets, languages, health checks. No secrets, no personal data.
		BString system;
		system << B_TRANSLATE("Kernel") << ": " << state.kernel.c_str() << "\n";
		system << B_TRANSLATE("Schema hash") << ": " << state.schemaHash.c_str();
		if (!state.servedSchemaHash.empty() && state.servedSchemaHash != state.schemaHash)
			system << " (" << state.servedSchemaHash.c_str() << ")";
		system << "\n" << B_TRANSLATE("Feature sets") << ": ";
		bool first = true;
		for (const std::string& set : state.featureSets) {
			system << (first ? "" : ", ") << set.c_str();
			first = false;
		}
		if (first)
			system << B_TRANSLATE("none");
		system << "\n" << B_TRANSLATE("Languages") << ": ";
		for (size_t i = 0; i < state.languages.size(); i++)
			system << (i > 0 ? ", " : "") << state.languages[i].c_str();
		system << "\n";
		if (has("health")) {
			Json json = Json::Parse(health.body);
			for (const Json& check : json["checks"].Items()) {
				system << "\xE2\x80\xA2 " << check.Str("name").c_str() << ": " << check.Str("status").c_str();
				if (!check.Str("message").empty())
					system << " \xE2\x80\x94 " << check.Str("message").c_str();
				system << "\n";
			}
		}
		reply.AddString("system", system.String());
		target.SendMessage(&reply);
	});
}

void
AdminView::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgAdminRefresh:
			Refresh();
			break;
		case kMsgLoaded: {
			if (message->GetInt32("generation", 0) != fGeneration)
				break;
			SetText(fDashboard, message->GetString("dashboard", ""));
			while (fNotifications->CountItems() > 0)
				delete fNotifications->RemoveItem((int32)0);
			int64 id;
			for (int32 i = 0; message->FindInt64("notificationId", i, &id) == B_OK; i++) {
				fNotifications->AddItem(new LocationItem(message->GetString("notificationTitle", i, ""),
					message->GetString("notificationText", i, ""), 0, id));
			}
			fNotificationStatus->SetText(message->GetString("notificationStatus", ""));
			if (fNotifications->CountItems() == 0 && fNotificationStatus->Text()[0] == '\0')
				fNotificationStatus->SetText(B_TRANSLATE("You're all caught up."));
			SetText(fCache, message->GetString("cache", ""));
			fDiagnostics = message->GetString("system", "");
			SetText(fSystem, fDiagnostics);
			break;
		}
		case kMsgMarkRead:
		case kMsgMarkAllRead:
		case kMsgPurgeAll:
		case kMsgPurgeTags: {
			std::string siteId = TheBackend().CurrentSite().id;
			std::string path;
			Json body = Json::MakeObject();
			if (message->what == kMsgMarkRead) {
				LocationItem* item = dynamic_cast<LocationItem*>(
					fNotifications->ItemAt(fNotifications->CurrentSelection()));
				if (item == NULL)
					break;
				path = "/notifications/notifications/" + std::to_string(item->ContentId()) + "/read";
			} else if (message->what == kMsgMarkAllRead) {
				path = "/notifications/read-all";
			} else {
				BString what;
				Json tags = Json::MakeArray();
				if (message->what == kMsgPurgeAll) {
					what = B_TRANSLATE("the whole site cache");
					body.Set("all", Json::MakeBool(true));
				} else {
					what = fTags->Text();
					std::string text = fTags->Text();
					size_t start = 0;
					while (start <= text.size()) {
						size_t end = text.find(',', start);
						if (end == std::string::npos)
							end = text.size();
						std::string tag = text.substr(start, end - start);
						tag.erase(0, tag.find_first_not_of(' '));
						tag.erase(tag.find_last_not_of(' ') + 1);
						if (!tag.empty())
							tags.Push(Json::MakeString(tag));
						start = end + 1;
					}
					if (tags.Size() == 0)
						break;
					body.Set("all", Json::MakeBool(false));
				}
				body.Set("tags", tags);
				// The confirmation names exactly what is purged (spec A5).
				BAlert* alert = new BAlert(B_TRANSLATE("Cache"), Format(B_TRANSLATE("Purge: {what}?"), "what",
					what).String(), B_TRANSLATE("Cancel"), B_TRANSLATE("Purge"), NULL, B_WIDTH_AS_USUAL,
					B_WARNING_ALERT);
				alert->SetShortcut(0, B_ESCAPE);
				if (alert->Go() != 1)
					break;
				path = "/cache/purge";
			}
			BMessenger target(this);
			uint32 what = message->what;
			Async("admin action", [=]() {
				Answer answer = TheBackend().FeaturePost(siteId, path, body);
				BMessage reply(kMsgActionDone);
				reply.AddInt32("action", (int32)what);
				reply.AddBool("ok", answer.Ok());
				reply.AddString("error", ErrorText(answer.apiError).String());
				target.SendMessage(&reply);
			});
			break;
		}
		case kMsgActionDone:
			if (!message->GetBool("ok", false)) {
				Notify(B_TRANSLATE("Admin"), message->GetString("error", ""), true);
			} else if (message->GetInt32("action", 0) == (int32)kMsgPurgeAll
				|| message->GetInt32("action", 0) == (int32)kMsgPurgeTags) {
				Notify(B_TRANSLATE("Cache"), B_TRANSLATE("Cache purged"));
			}
			Refresh();
			break;
		case kMsgCopyDiagnostics:
			if (be_clipboard->Lock()) {
				be_clipboard->Clear();
				BMessage* clip = be_clipboard->Data();
				clip->AddData("text/plain", B_MIME_TYPE, fDiagnostics.String(), fDiagnostics.Length());
				be_clipboard->Commit();
				be_clipboard->Unlock();
			}
			break;
		case kMsgEditOnWebsite:
			OpenExternal(TheBackend().CurrentSite().baseUrl.c_str());
			break;
		default:
			BView::MessageReceived(message);
	}
}
