// SPDX-License-Identifier: GPL-2.0-or-later
#include "MainWindow.h"

#include <time.h>

#include <Application.h>
#include <Bitmap.h>
#include <Catalog.h>
#include <Clipboard.h>
#include <DataIO.h>
#include <GroupView.h>
#include <LayoutBuilder.h>
#include <MenuItem.h>
#include <SpaceLayoutItem.h>
#include <SplitView.h>
#include <TextView.h>
#include <TranslationUtils.h>

#include <ExpModels.h>
#include <Json.h>

#include "AdminView.h"
#include "AppModel.h"
#include "Auth.h"
#include "Backend.h"
#include "ContentView.h"
#include "Defs.h"
#include "EditorView.h"
#include "ImageWindow.h"
#include "Lists.h"
#include "RichText.h"
#include "SettingsWindow.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "MainWindow"

using expapp::Json;

namespace {

enum {
	kReqLoaded = 'qLod',
	kReqChildren = 'qChl',
	kReqTree = 'qTre',
	kReqHero = 'qHer',
	kReqDiscovered = 'qDis',
	kReqClasses = 'qCls',
	kReqPinned = 'qPin'
};

std::string
Aliases()
{
	const expapp::AppConfig& config = TheBackend().Config();
	return "imageAliases=" + config.thumbnailAlias + "," + config.imageAlias;
}

// The rows of a children answer, read through the generated client's models.
std::vector<ChildRow>
ChildRows(const std::string& body, bool* more)
{
	std::vector<ChildRow> rows;
	BMessage message;
	if (BJson::Parse(body.c_str(), message) != B_OK)
		return rows;
	Exponential::ContentPage page = Exponential::ContentPage::FromMessage(message);
	for (const auto& item : page.items) {
		ChildRow row;
		row.name = item->name ? item->name->String() : "";
		row.className = item->className ? item->className->String() : "";
		Exponential::Location location = Exponential::Location::FromMessage(item->location);
		row.locationId = location.id.value_or(item->mainLocationId.value_or(0));
		row.hidden = location.hidden.value_or(false) || location.invisible.value_or(false);
		if (row.locationId > 0)
			rows.push_back(row);
	}
	if (more != NULL) {
		int64 offset = page.offset.value_or(0);
		*more = page.nextCursor.has_value() || (page.total && offset + (int64)page.items.size() < *page.total);
	}
	return rows;
}

} // namespace


MainWindow::MainWindow()
	:
	BWindow(BRect(80, 60, 1180, 820), "", B_DOCUMENT_WINDOW, B_AUTO_UPDATE_SIZE_LIMITS | B_QUIT_ON_WINDOW_CLOSE),
	fMode(0),
	fGeneration(0),
	fLocation(0),
	fCanEdit(false)
{
	const expapp::AppConfig& config = TheBackend().Config();
	SetTitle(config.name.c_str());
	BuildMenus();

	const char* modeNames[] = {B_TRANSLATE("Reader"), B_TRANSLATE("Editor"), B_TRANSLATE("Admin")};
	BGroupView* toolbar = new BGroupView(B_HORIZONTAL, B_USE_HALF_ITEM_SPACING);
	toolbar->GroupLayout()->SetInsets(B_USE_HALF_ITEM_INSETS);
	for (int i = 0; i < 3; i++) {
		BMessage* message = new BMessage(kMsgSelectMode);
		message->AddInt32("mode", i);
		fModeButtons[i] = new BButton(modeNames[i], modeNames[i], message);
		fModeButtons[i]->SetBehavior(BButton::B_TOGGLE_BEHAVIOR);
		toolbar->AddChild(fModeButtons[i]);
	}
	fReaderTools = new BGroupView(B_HORIZONTAL, B_USE_HALF_ITEM_SPACING);
	fHomeButton = new BButton("home", B_TRANSLATE("Home"), new BMessage(kMsgGoHome));
	fSearchButton = new BButton("search", B_TRANSLATE("Search"), new BMessage(kMsgGoSearch));
	fSavedButton = new BButton("saved", B_TRANSLATE("Saved"), new BMessage(kMsgGoSaved));
	fReaderTools->AddChild(fHomeButton);
	fReaderTools->AddChild(fSearchButton);
	fReaderTools->AddChild(fSavedButton);
	toolbar->AddChild(fReaderTools);
	toolbar->GroupLayout()->AddItem(BSpaceLayoutItem::CreateGlue());

	fTree = new TreeView("tree");
	fTree->SetSelectionMessage(new BMessage(kMsgTreeSelected));
	fTreeScroll = new BScrollView("treeScroll", fTree, 0, false, true);
	fContent = new ContentView("content");
	fSearch = new SearchView("search");
	fSaved = new SavedView("saved");
	fEditor = new EditorView("editor");
	fAdmin = new AdminView("admin");
	BView* cards = new BView("cards", 0);
	fCards = new BCardLayout();
	cards->SetLayout(fCards);
	fCards->AddView(fContent);
	fCards->AddView(fSearch);
	fCards->AddView(fSaved);
	fCards->AddView(fEditor);
	fCards->AddView(fAdmin);
	fStatus = new BStringView("status", "");

	BLayoutBuilder::Group<>(this, B_VERTICAL, 0)
		.Add(fMenuBar)
		.Add(toolbar)
		.AddSplit(B_HORIZONTAL, B_USE_HALF_ITEM_SPACING, 10)
			.Add(fTreeScroll, 1)
			.Add(cards, 3)
		.End()
		.AddGroup(B_HORIZONTAL)
			.SetInsets(B_USE_HALF_ITEM_INSETS)
			.Add(fStatus)
			.AddGlue()
		.End()
	.End();

	// Editor shortcuts (spec 12): Alt+S saves the draft, Alt+Enter publishes.
	AddShortcut('S', B_COMMAND_KEY, new BMessage(kMsgEditorSave), fEditor);
	AddShortcut(B_ENTER, B_COMMAND_KEY, new BMessage(kMsgEditorPublish), fEditor);

	fSiteId = TheBackend().CurrentSite().id;
	RebuildSiteMenu();
	fMode = 0;
	UpdateModes();
	GoHome();
	Discover();
}

bool
MainWindow::QuitRequested()
{
	TheBackend().SaveCache();
	return true;
}

void
MainWindow::BuildMenus()
{
	const expapp::AppConfig& config = TheBackend().Config();
	fMenuBar = new BMenuBar("menubar");

	BMenu* app = new BMenu(config.name.c_str());
	app->AddItem(new BMenuItem(Format(B_TRANSLATE("About {app}"), "app", config.name.c_str()).Append(
		B_UTF8_ELLIPSIS).String(), new BMessage(B_ABOUT_REQUESTED)));
	app->AddItem(new BMenuItem(B_TRANSLATE("Settings" B_UTF8_ELLIPSIS), new BMessage(kMsgOpenSettings), ','));
	app->AddSeparatorItem();
	app->AddItem(new BMenuItem(B_TRANSLATE("Quit"), new BMessage(B_QUIT_REQUESTED), 'Q'));
	app->ItemAt(0)->SetTarget(be_app);
	fMenuBar->AddItem(app);

	fSiteMenu = new BMenu(B_TRANSLATE("Site"));
	fMenuBar->AddItem(fSiteMenu);

	BMenu* go = new BMenu(B_TRANSLATE("Go"));
	go->AddItem(new BMenuItem(B_TRANSLATE("Home"), new BMessage(kMsgGoHome), 'H'));
	go->AddItem(new BMenuItem(B_TRANSLATE("Search"), new BMessage(kMsgGoSearch), 'F'));
	go->AddItem(new BMenuItem(B_TRANSLATE("Saved"), new BMessage(kMsgGoSaved), 'D'));
	go->AddSeparatorItem();
	go->AddItem(new BMenuItem(B_TRANSLATE("Back"), new BMessage('back'), B_LEFT_ARROW));
	go->AddItem(new BMenuItem(B_TRANSLATE("Refresh"), new BMessage(kMsgRefresh), 'R'));
	fMenuBar->AddItem(go);

	fModeMenu = new BMenu(B_TRANSLATE("Mode"));
	const char* names[] = {B_TRANSLATE("Reader"), B_TRANSLATE("Editor"), B_TRANSLATE("Admin")};
	for (int i = 0; i < 3; i++) {
		BMessage* message = new BMessage(kMsgSelectMode);
		message->AddInt32("mode", i);
		fModeMenu->AddItem(new BMenuItem(names[i], message, '1' + i));
	}
	fModeMenu->SetRadioMode(true);
	fMenuBar->AddItem(fModeMenu);

	// Help: the documentation first (F1), the guides, reporting an issue (spec S2, the third place of the link).
	BMenu* help = new BMenu(B_TRANSLATE("Help"));
	std::vector<expapp::LinkItem> items = expapp::HelpMenu(config);
	for (size_t i = 0; i < items.size(); i++) {
		BMessage* message = new BMessage(kMsgOpenUrl);
		message->AddString("url", items[i].url.c_str());
		BString label;
		if (i == 0) {
			label = Format(B_TRANSLATE("{app} Documentation"), "app", config.name.c_str());
			label << "  (F1)";
		} else {
			const char* translated = TranslateCore(items[i].label);
			label = translated != NULL ? translated : items[i].label.c_str();
		}
		help->AddItem(new BMenuItem(label.String(), message));
	}
	help->AddSeparatorItem();
	help->AddItem(new BMenuItem(Format(B_TRANSLATE("About {app}"), "app", config.name.c_str()).Append(
		B_UTF8_ELLIPSIS).String(), new BMessage(B_ABOUT_REQUESTED)));
	help->ItemAt(help->CountItems() - 1)->SetTarget(be_app);
	fMenuBar->AddItem(help);
}

void
MainWindow::RebuildSiteMenu()
{
	while (fSiteMenu->CountItems() > 0)
		delete fSiteMenu->RemoveItem((int32)0);
	for (const expapp::Site& site : TheBackend().Sites()) {
		BMessage* message = new BMessage(kMsgSelectSite);
		message->AddString("site", site.id.c_str());
		BMenuItem* item = new BMenuItem(site.name.c_str(), message);
		item->SetMarked(site.id == fSiteId);
		fSiteMenu->AddItem(item);
	}
	fSiteMenu->AddSeparatorItem();
	if (TheBackend().Config().allowUserSites)
		fSiteMenu->AddItem(new BMenuItem(B_TRANSLATE("Add site" B_UTF8_ELLIPSIS), new BMessage(kMsgAddSite)));
	bool signedIn = TheBackend().SignedIn(fSiteId);
	fSiteMenu->AddItem(new BMenuItem(signedIn ? B_TRANSLATE("Sign out") : B_TRANSLATE("Sign in" B_UTF8_ELLIPSIS),
		new BMessage(signedIn ? kMsgSignOut : kMsgSignInBrowser)));
}

void
MainWindow::UpdateModes()
{
	SiteState state = TheBackend().State(fSiteId);
	const expapp::AppConfig& config = TheBackend().Config();
	bool available[3] = {config.reader, state.modes.editor, state.modes.admin};
	if (!available[fMode])
		fMode = 0;
	int count = 0;
	for (int i = 0; i < 3; i++)
		count += available[i] ? 1 : 0;
	for (int i = 0; i < 3; i++) {
		// Only the modes the user has are shown (spec 2); with one mode there is nothing to switch.
		bool show = available[i] && count > 1;
		if (show == fModeButtons[i]->IsHidden())
			show ? fModeButtons[i]->Show() : fModeButtons[i]->Hide();
		fModeButtons[i]->SetValue(i == fMode ? B_CONTROL_ON : B_CONTROL_OFF);
		BMenuItem* item = fModeMenu->ItemAt(i);
		item->SetEnabled(available[i]);
		item->SetMarked(i == fMode);
	}
	fCanEdit = state.modes.editor;
}

void
MainWindow::SetMode(int mode)
{
	fMode = mode;
	UpdateModes();
	TheBackend().SetLastMode(fSiteId, fMode);
	bool reader = fMode == 0;
	if (reader == fReaderTools->IsHidden())
		reader ? fReaderTools->Show() : fReaderTools->Hide();
	if (reader == fTreeScroll->IsHidden())
		reader ? fTreeScroll->Show() : fTreeScroll->Hide();
	fAdmin->StartAutoRefresh(fMode == 2);
	if (fMode == 0) {
		ShowCard(kContentCard);
	} else if (fMode == 1) {
		ShowCard(kEditorCard);
		if (!fEditor->IsEditing())
			fEditor->ShowDrafts();
	} else {
		ShowCard(kAdminCard);
		fAdmin->Refresh();
	}
}

void
MainWindow::ShowCard(Card card)
{
	fCards->SetVisibleItem((int32)card);
	if (card == kSavedCard)
		fSaved->Reload();
	if (card == kSearchCard)
		fSearch->Focus();
}

void
MainWindow::SetStatus(const BString& text, bool error)
{
	fStatus->SetText(text.String());
	fStatus->SetHighUIColor(error ? B_FAILURE_COLOR : B_PANEL_TEXT_COLOR);
}

void
MainWindow::Discover()
{
	std::string siteId = fSiteId;
	BMessenger target(this);
	Async("discover", [=]() {
		TheBackend().Discover(siteId, true);
		BMessage reply(kMsgResult);
		reply.AddInt32("request", kReqDiscovered);
		reply.AddString("site", siteId.c_str());
		target.SendMessage(&reply);
		// The class filter of R4 (the class contract is closed to anonymous readers, gap G14).
		Answer classes = TheBackend().ApiGet(siteId, "/classes", std::string());
		BMessage list(kMsgResult);
		list.AddInt32("request", kReqClasses);
		list.AddString("site", siteId.c_str());
		if (classes.Ok()) {
			Json json = Json::Parse(classes.body);
			const Json& items = json.IsArray() ? json : json["items"].IsArray() ? json["items"] : json["classes"];
			for (const Json& item : items.Items()) {
				list.AddString("identifier", item.Str("identifier").c_str());
				list.AddString("name", item.Str("name", item.Str("identifier")).c_str());
			}
		}
		target.SendMessage(&list);
	});
}

void
MainWindow::SwitchSite(const std::string& id)
{
	if (id.empty())
		return;
	fSiteId = id;
	TheBackend().SetCurrentSite(id);
	fTreeItems.clear();
	std::vector<BListItem*> items;
	for (int32 i = 0; i < fTree->FullListCountItems(); i++)
		items.push_back(fTree->FullListItemAt(i));
	fTree->MakeEmpty();
	for (BListItem* item : items)
		delete item;
	fHistory.clear();
	RebuildSiteMenu();
	fSearch->Reset();
	fSearch->SetClasses({});
	fMode = TheBackend().LastMode(id);
	UpdateModes();
	SetMode(fMode);
	GoHome();
	Discover();
}

void
MainWindow::GoHome()
{
	ShowCard(kContentCard);
	Load("/resolve", "path=%2F&" + Aliases(), true);
}

void
MainWindow::OpenLocation(int64 id, bool history)
{
	if (id <= 0)
		return;
	if (fMode != 0)
		SetMode(0);
	ShowCard(kContentCard);
	Load("/locations/" + std::to_string(id), Aliases(), history);
}

void
MainWindow::OpenContentId(int64 id)
{
	ShowCard(kContentCard);
	Load("/content/" + std::to_string(id), Aliases(), true);
}

void
MainWindow::ResolvePath(const std::string& path)
{
	ShowCard(kContentCard);
	Load("/resolve", "path=" + expapp::UrlEncode(path.empty() ? std::string("/") : path) + "&" + Aliases(), true);
}

void
MainWindow::Load(const std::string& path, const std::string& query, bool history)
{
	if (history && !fPath.empty())
		fHistory.push_back(fPath + "?" + fQuery);
	if (fHistory.size() > 50)
		fHistory.erase(fHistory.begin());
	fPath = path;
	fQuery = query;
	int32 generation = ++fGeneration;
	std::string siteId = fSiteId;

	// Stale-while-revalidate (spec 8): what is stored shows at once, the answer of the site follows.
	Answer cached;
	if (TheBackend().CachedApi(siteId, path, query, cached)) {
		BMessage message(kMsgResult);
		message.AddInt32("request", kReqLoaded);
		message.AddInt32("generation", generation);
		message.AddString("body", cached.body.c_str());
		message.AddBool("fromCache", true);
		message.AddBool("stored", true);
		message.AddInt64("fetchedAt", cached.fetchedAt);
		ShowLoaded(&message);
	} else {
		fLoadedBody.clear();
		fContent->ShowMessage(B_TRANSLATE("Loading" B_UTF8_ELLIPSIS), "");
	}

	BMessenger target(this);
	Async("load", [=]() {
		Answer answer = TheBackend().ApiGet(siteId, path, query);
		BMessage reply(kMsgResult);
		reply.AddInt32("request", kReqLoaded);
		reply.AddInt32("generation", generation);
		if (answer.Ok()) {
			reply.AddString("body", answer.body.c_str());
			reply.AddBool("fromCache", answer.fromCache);
			reply.AddInt64("fetchedAt", answer.fetchedAt);
		} else {
			reply.AddString("error", ErrorText(answer.apiError).String());
			reply.AddInt32("kind", (int32)answer.apiError.kind);
		}
		target.SendMessage(&reply);
	});
}

void
MainWindow::ShowLoaded(BMessage* message)
{
	if (message->GetInt32("generation", 0) != fGeneration)
		return;
	const char* error = NULL;
	if (message->FindString("error", &error) == B_OK) {
		if (fLoadedBody.empty())
			fContent->ShowMessage(B_TRANSLATE("Not available"), error);
		SetStatus(error, true);
		if ((expapp::ErrorKind)message->GetInt32("kind", 0) == expapp::ErrorKind::SignInAgain)
			RebuildSiteMenu();
		return;
	}
	std::string body = message->GetString("body", "");
	bool fromCache = message->GetBool("fromCache", false);
	bool stored = message->GetBool("stored", false);
	int64 fetchedAt = message->GetInt64("fetchedAt", 0);

	if (fromCache && !stored)
		SetStatus(B_TRANSLATE("Offline \xE2\x80\x93 showing saved content"));
	else if (stored && Backend::Now() - fetchedAt > expapp::HttpCache::kStaleAfter) {
		char when[64];
		time_t stamp = (time_t)fetchedAt;
		strftime(when, sizeof(when), "%Y-%m-%d %H:%M", localtime(&stamp));
		SetStatus(Format(B_TRANSLATE("Updated {time}"), "time", when));
	} else if (!stored)
		SetStatus("");

	if (body == fLoadedBody)
		return;
	fLoadedBody = body;
	Json content = Json::Parse(body);
	expapp::ContentDoc doc = expapp::BuildContentDoc(content, TheBackend().Config().imageAlias);
	bool newItem = doc.locationId != fLocation;
	fLocation = doc.locationId;
	TheBackend().Describe(fSiteId, fPath, fQuery, doc.title, doc.text);
	if (fPath != "/locations/" + std::to_string(fLocation)) {
		// Stored under its location as well, so "Save offline" and the tree find it.
		TheBackend().Describe(fSiteId, "/locations/" + std::to_string(fLocation), Aliases(), doc.title, doc.text);
	}
	bool bookmarked = TheBackend().IsBookmarked(fSiteId, doc.contentId);
	bool pinned = TheBackend().IsPinned(fSiteId, "/locations/" + std::to_string(fLocation), Aliases());
	fContent->ShowContent(doc, bookmarked, pinned, fCanEdit);

	// The tree starts at the site's root location, which is what Home shows.
	if (fTree->FullListCountItems() == 0 && fPath == "/resolve" && fQuery.compare(0, 9, "path=%2F&") == 0) {
		LocationItem* root = new LocationItem(doc.title, std::string(), fLocation, doc.contentId, 0, true);
		fTree->AddItem(root);
		fTreeItems[fLocation] = root;
	}
	if (newItem || !stored)
		LoadChildren(fLocation, 0, false);

	if (!doc.images.empty()) {
		int32 generation = fGeneration;
		std::string siteId = fSiteId;
		std::string url = doc.images[0].url;
		std::string alt = doc.images[0].alt;
		BMessenger target(this);
		Async("hero", [=]() {
			std::string bytes = TheBackend().ImageBytes(siteId, url);
			BMessage reply(kMsgResult);
			reply.AddInt32("request", kReqHero);
			reply.AddInt32("generation", generation);
			reply.AddString("alt", alt.c_str());
			if (!bytes.empty()) {
				BMemoryIO io(bytes.data(), bytes.size());
				BBitmap* bitmap = BTranslationUtils::GetBitmap(&io);
				if (bitmap != NULL)
					reply.AddPointer("bitmap", bitmap);
			}
			if (target.SendMessage(&reply) != B_OK) {
				void* pointer = NULL;
				if (reply.FindPointer("bitmap", &pointer) == B_OK)
					delete static_cast<BBitmap*>(pointer);
			}
		});
	}
}

void
MainWindow::LoadChildren(int64 location, int64 offset, bool append)
{
	if (location <= 0)
		return;
	int32 generation = fGeneration;
	std::string siteId = fSiteId;
	std::string path = "/locations/" + std::to_string(location) + "/children";
	std::string query = "limit=25&offset=" + std::to_string(offset);
	BMessenger target(this);
	Async("children", [=]() {
		Answer answer = TheBackend().ApiGet(siteId, path, query);
		BMessage reply(kMsgResult);
		reply.AddInt32("request", kReqChildren);
		reply.AddInt32("generation", generation);
		reply.AddInt64("location", location);
		reply.AddBool("append", append);
		if (answer.Ok())
			reply.AddString("body", answer.body.c_str());
		target.SendMessage(&reply);
	});
}

void
MainWindow::PopulateTree(int64 location, const std::string& body)
{
	auto found = fTreeItems.find(location);
	if (found == fTreeItems.end())
		return;
	LocationItem* parent = found->second;
	if (parent->Loaded())
		return;
	parent->SetLoaded(true);
	parent->SetLoading(false);
	while (fTree->CountItemsUnder(parent, true) > 0) {
		BListItem* child = fTree->ItemUnderAt(parent, true, 0);
		fTree->RemoveItem(child);
		delete child;
	}
	bool more = false;
	for (const ChildRow& row : ChildRows(body, &more)) {
		LocationItem* item = new LocationItem(row.name, row.className, row.locationId, 0,
			parent->OutlineLevel() + 1, false);
		fTree->AddUnder(item, parent);
		fTreeItems[row.locationId] = item;
		// A placeholder gives every node a latch; its children load when it is opened.
		fTree->AddUnder(new LocationItem(B_TRANSLATE("Loading" B_UTF8_ELLIPSIS), std::string(), 0, 0,
			item->OutlineLevel() + 1), item);
	}
	if (!parent->IsExpanded())
		fTree->Expand(parent);
}

void
MainWindow::HandleUrl(const std::string& url)
{
	if (url.compare(0, 6, "route:") == 0) {
		OpenRoute(url.substr(6));
		return;
	}
	if (url == "more:") {
		LoadChildren(fLocation, fContent->LoadedChildren(), true);
		return;
	}
	expapp::Site site = TheBackend().CurrentSite();
	if (!site.baseUrl.empty() && url.compare(0, site.baseUrl.size(), site.baseUrl) == 0
		&& (url.size() == site.baseUrl.size() || url[site.baseUrl.size()] == '/')) {
		// A link to the same site opens in the app (spec 10).
		std::string path = url.substr(site.baseUrl.size());
		size_t cut = path.find_first_of("?#");
		if (cut != std::string::npos)
			path = path.substr(0, cut);
		if (path.compare(0, 5, "/var/") != 0 && path.find('.') == std::string::npos) {
			ResolvePath(path.empty() ? "/" : path);
			return;
		}
	}
	OpenExternal(url.c_str());
}

void
MainWindow::OpenRoute(const std::string& link)
{
	expapp::Route route = expapp::ParseRoute(link, TheBackend().Config().urlScheme + ".haiku");
	if (route.kind == expapp::Route::Unknown)
		route = expapp::ParseRoute(link, TheBackend().Config().urlScheme);
	using expapp::Route;
	switch (route.kind) {
		case Route::Home:
			GoHome();
			break;
		case Route::Site:
			SwitchSite(route.text);
			break;
		case Route::Browse:
			if (route.id > 0)
				OpenLocation(route.id);
			else
				GoHome();
			break;
		case Route::Location:
			OpenLocation(route.id);
			break;
		case Route::Content:
			OpenContentId(route.id);
			break;
		case Route::Path:
			ResolvePath(route.text);
			break;
		case Route::Search:
			SetMode(0);
			ShowCard(kSearchCard);
			if (!route.text.empty())
				fSearch->SetQuery(route.text.c_str());
			break;
		case Route::Saved:
			SetMode(0);
			ShowCard(kSavedCard);
			break;
		case Route::Drafts:
			SetMode(1);
			break;
		case Route::EditNew:
			SetMode(1);
			fEditor->CreateBelow(route.id > 0 ? route.id : fLocation);
			break;
		case Route::EditMedia:
			SetMode(1);
			fEditor->UploadMedia(fLocation);
			break;
		case Route::Edit:
			SetMode(1);
			fEditor->EditContent(route.id, route.query["language"]);
			break;
		case Route::Versions:
		case Route::Locations:
		case Route::Translations: {
			// E5-E7 are not built into the Haiku app: they open in the site's administration.
			BString url;
			url << TheBackend().CurrentSite().baseUrl.c_str() << "/content/view/full/" << (int64)route.id;
			OpenExternal(url.String());
			break;
		}
		case Route::Admin:
		case Route::Approvals:
		case Route::Users:
			SetMode(2);
			fAdmin->ShowTab(route.kind == Route::Admin ? 0 : 4);
			break;
		case Route::Notifications:
			SetMode(2);
			fAdmin->ShowTab(1);
			break;
		case Route::Cache:
			SetMode(2);
			fAdmin->ShowTab(2);
			break;
		case Route::System:
			SetMode(2);
			fAdmin->ShowTab(3);
			break;
		case Route::Settings:
		case Route::SignIn:
			OpenSettings();
			break;
		case Route::About:
			be_app->PostMessage(B_ABOUT_REQUESTED);
			break;
		case Route::AddSite: {
			OpenSettings();
			BMessage add(kMsgAddSite);
			add.AddString("url", route.text.c_str());
			add.AddBool("focus", true);
			fSettings.SendMessage(&add);
			break;
		}
		case Route::OAuthCallback:
		case Route::Unknown:
			break;
	}
}

void
MainWindow::OpenSettings()
{
	if (fSettings.IsValid()) {
		BLooper* looper = NULL;
		fSettings.Target(&looper);
		BWindow* window = dynamic_cast<BWindow*>(looper);
		if (window != NULL && window->Lock()) {
			window->Activate();
			window->Unlock();
		}
		return;
	}
	SettingsWindow* window = new SettingsWindow(BMessenger(this));
	fSettings = BMessenger(window);
	window->Show();
}

void
MainWindow::OpenDocs()
{
	OpenExternal(TheBackend().Config().docsUrl.c_str());
}

void
MainWindow::ToggleBookmark()
{
	const expapp::ContentDoc& doc = fContent->Doc();
	if (doc.contentId <= 0)
		return;
	if (TheBackend().IsBookmarked(fSiteId, doc.contentId)) {
		TheBackend().RemoveBookmark(fSiteId, doc.contentId);
		fContent->SetBookmarked(false);
		return;
	}
	Bookmark bookmark;
	bookmark.siteId = fSiteId;
	bookmark.contentId = doc.contentId;
	bookmark.locationId = doc.locationId;
	bookmark.name = doc.title;
	bookmark.url = doc.url;
	bookmark.addedAt = Backend::Now();
	fContent->SetBookmarked(TheBackend().AddBookmark(bookmark));
}

void
MainWindow::ToggleOffline()
{
	const expapp::ContentDoc doc = fContent->Doc();
	if (doc.locationId <= 0)
		return;
	std::string siteId = fSiteId;
	std::string path = "/locations/" + std::to_string(doc.locationId);
	std::string query = Aliases();
	bool pin = !TheBackend().IsPinned(siteId, path, query);
	fContent->SetPinned(pin);
	BMessenger target(this);
	Async("offline", [=]() {
		// The page, its images (the configured alias) and its first 50 children (spec 8).
		Backend& backend = TheBackend();
		if (pin) {
			backend.ApiGet(siteId, path, query);
			backend.Describe(siteId, path, query, doc.title, doc.text);
		}
		bool ok = backend.Pin(siteId, path, query, pin);
		if (pin)
			backend.ApiGet(siteId, path + "/children", "limit=50");
		backend.Pin(siteId, path + "/children", "limit=50", pin);
		for (const expapp::ImageRef& image : doc.images) {
			if (pin)
				backend.ImageBytes(siteId, image.url);
			backend.PinImage(siteId, image.url, pin);
		}
		backend.SaveCache();
		BMessage reply(kMsgResult);
		reply.AddInt32("request", kReqPinned);
		reply.AddBool("pinned", pin && ok);
		reply.AddString("name", doc.title.c_str());
		target.SendMessage(&reply);
	});
}

void
MainWindow::Back()
{
	if (fMode != 0 || fCards->VisibleIndex() != kContentCard) {
		SetMode(0);
		ShowCard(kContentCard);
		return;
	}
	if (fHistory.empty())
		return;
	std::string last = fHistory.back();
	fHistory.pop_back();
	size_t question = last.find('?');
	Load(last.substr(0, question), question == std::string::npos ? std::string() : last.substr(question + 1),
		false);
}

void
MainWindow::DispatchMessage(BMessage* message, BHandler* handler)
{
	if (message->what == B_KEY_DOWN) {
		const char* bytes = NULL;
		int32 key = 0;
		int32 modifiers = message->GetInt32("modifiers", 0);
		message->FindString("bytes", &bytes);
		message->FindInt32("key", &key);
		if (bytes != NULL && bytes[0] == B_FUNCTION_KEY) {
			if (key == B_F1_KEY) {
				OpenDocs();
				return;
			}
			if (key == B_F5_KEY) {
				PostMessage(kMsgRefresh);
				return;
			}
		}
		BTextView* text = dynamic_cast<BTextView*>(CurrentFocus());
		bool typing = text != NULL && text->IsEditable();
		if (bytes != NULL && !typing && (modifiers & (B_COMMAND_KEY | B_CONTROL_KEY)) == 0) {
			if (bytes[0] == '/' && fMode == 0) {
				ShowCard(kSearchCard);
				return;
			}
			if (bytes[0] == B_ESCAPE) {
				Back();
				return;
			}
		}
	}
	BWindow::DispatchMessage(message, handler);
}

void
MainWindow::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgGoHome:
			SetMode(0);
			GoHome();
			break;
		case kMsgGoSearch:
			SetMode(0);
			ShowCard(kSearchCard);
			break;
		case kMsgGoSaved:
			SetMode(0);
			ShowCard(kSavedCard);
			break;
		case 'back':
			Back();
			break;
		case kMsgRefresh:
			if (fMode == 2) {
				fAdmin->Refresh();
			} else if (fMode == 1) {
				fEditor->ShowDrafts();
			} else {
				fLoadedBody.clear();
				Load(fPath, fQuery, false);
			}
			break;
		case kMsgSelectMode:
			SetMode(message->GetInt32("mode", 0));
			break;
		case kMsgSelectSite:
			SwitchSite(message->GetString("site", ""));
			break;
		case kMsgSitesChanged:
			RebuildSiteMenu();
			break;
		case kMsgSessionChanged:
			RebuildSiteMenu();
			if (message->GetString("site", "") == fSiteId) {
				UpdateModes();
				Discover();
				fLoadedBody.clear();
				Load(fPath, fQuery, false);
			}
			break;
		case kMsgPrefsChanged:
			fContent->ApplyTextScale();
			fContent->Invalidate();
			break;
		case kMsgOpenSettings:
		case kMsgAddSite:
		case kMsgSignInBrowser:
			OpenSettings();
			break;
		case kMsgSignOut:
			TheBackend().SignOut(fSiteId);
			RebuildSiteMenu();
			Discover();
			break;
		case kMsgOpenDocs:
			OpenDocs();
			break;
		case kMsgOpenUrl:
			HandleUrl(message->GetString("url", ""));
			break;
		case kMsgOpenRoute:
			OpenRoute(message->GetString("route", "/"));
			break;
		case kMsgOpenLocation:
			OpenLocation(message->GetInt64("location", 0));
			break;
		case kMsgTreeSelected: {
			LocationItem* item = dynamic_cast<LocationItem*>(fTree->ItemAt(fTree->CurrentSelection()));
			if (item != NULL && !item->IsPlaceholder() && item->LocationId() != fLocation)
				OpenLocation(item->LocationId());
			break;
		}
		case kMsgTreeExpand: {
			void* pointer = NULL;
			message->FindPointer("item", &pointer);
			LocationItem* item = static_cast<LocationItem*>(static_cast<BListItem*>(pointer));
			if (item == NULL || !fTree->FullListHasItem(item) || item->Loaded() || item->Loading())
				break;
			item->SetLoading(true);
			int64 location = item->LocationId();
			std::string siteId = fSiteId;
			BMessenger target(this);
			Async("tree", [=]() {
				Answer answer = TheBackend().ApiGet(siteId, "/locations/" + std::to_string(location) + "/children",
					"limit=25&offset=0");
				BMessage reply(kMsgResult);
				reply.AddInt32("request", kReqTree);
				reply.AddInt64("location", location);
				reply.AddString("site", siteId.c_str());
				reply.AddString("body", answer.Ok() ? answer.body.c_str() : "{}");
				target.SendMessage(&reply);
			});
			break;
		}
		case kMsgBookmark:
			ToggleBookmark();
			break;
		case kMsgSaveOffline:
			ToggleOffline();
			break;
		case kMsgCopyLink: {
			const std::string& url = fContent->Doc().url;
			if (url.empty() || !be_clipboard->Lock())
				break;
			be_clipboard->Clear();
			be_clipboard->Data()->AddData("text/plain", B_MIME_TYPE, url.c_str(), url.size());
			be_clipboard->Commit();
			be_clipboard->Unlock();
			SetStatus(B_TRANSLATE("Link copied"));
			break;
		}
		case kMsgOpenInBrowser:
			OpenExternal(fContent->Doc().url.c_str());
			break;
		case kMsgShowImages: {
			const expapp::ContentDoc& doc = fContent->Doc();
			if (doc.images.empty())
				break;
			ImageWindow* window = new ImageWindow(fSiteId, doc.images, message->GetInt32("index", 0));
			window->Show();
			break;
		}
		case kMsgEdit:
			if (fContent->Doc().contentId > 0) {
				SetMode(1);
				fEditor->EditContent(fContent->Doc().contentId, std::string());
			}
			break;
		case kMsgEditorCreate:
			fEditor->CreateBelow(fLocation > 0 ? fLocation : TheBackend().State(fSiteId).rootNodeId);
			break;
		case kMsgEditorUpload:
			fEditor->UploadMedia(fLocation);
			break;
		case kMsgResult: {
			int32 request = message->GetInt32("request", 0);
			if (request == kReqLoaded) {
				ShowLoaded(message);
			} else if (request == kReqChildren) {
				if (message->GetInt32("generation", 0) != fGeneration)
					break;
				std::string body = message->GetString("body", "");
				if (body.empty())
					break;
				bool more = false;
				std::vector<ChildRow> rows = ChildRows(body, &more);
				fContent->SetChildren(rows, more, message->GetBool("append", false));
				if (!message->GetBool("append", false))
					PopulateTree(message->GetInt64("location", 0), body);
			} else if (request == kReqTree) {
				if (message->GetString("site", "") == fSiteId)
					PopulateTree(message->GetInt64("location", 0), message->GetString("body", "{}"));
			} else if (request == kReqHero) {
				void* pointer = NULL;
				message->FindPointer("bitmap", &pointer);
				BBitmap* bitmap = static_cast<BBitmap*>(pointer);
				if (message->GetInt32("generation", 0) != fGeneration) {
					delete bitmap;
					break;
				}
				if (bitmap != NULL)
					fContent->SetHero(bitmap, message->GetString("alt", ""));
			} else if (request == kReqDiscovered) {
				if (message->GetString("site", "") != fSiteId)
					break;
				UpdateModes();
				int last = TheBackend().LastMode(fSiteId);
				if (last != fMode && last > 0)
					SetMode(last);
				RebuildSiteMenu();
				const expapp::ContentDoc& doc = fContent->Doc();
				if (doc.contentId > 0) {
					fContent->ShowContent(doc, TheBackend().IsBookmarked(fSiteId, doc.contentId),
						TheBackend().IsPinned(fSiteId, "/locations/" + std::to_string(doc.locationId), Aliases()),
						fCanEdit);
					fLoadedBody.clear();
					Load(fPath, fQuery, false);
				}
			} else if (request == kReqClasses) {
				if (message->GetString("site", "") != fSiteId)
					break;
				std::vector<std::pair<std::string, std::string>> classes;
				const char* identifier = NULL;
				for (int32 i = 0; message->FindString("identifier", i, &identifier) == B_OK; i++)
					classes.emplace_back(identifier, message->GetString("name", i, identifier));
				fSearch->SetClasses(classes);
			} else if (request == kReqPinned) {
				bool pinned = message->GetBool("pinned", false);
				fContent->SetPinned(pinned);
				if (pinned)
					Notify(B_TRANSLATE("Saved for offline reading"), message->GetString("name", ""));
			}
			break;
		}
		default:
			BWindow::MessageReceived(message);
	}
}
