// SPDX-License-Identifier: GPL-2.0-or-later
#include "Lists.h"

#include <math.h>
#include <stdlib.h>

#include <Button.h>
#include <Catalog.h>
#include <LayoutBuilder.h>
#include <MenuItem.h>
#include <ScrollView.h>
#include <Window.h>

#include "Auth.h"
#include "Defs.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "Lists"

namespace {

enum {
	kMsgSearchResult = 'sRes',
	kMsgBookmarkInvoked = 'bInv',
	kMsgOfflineInvoked = 'oInv',
	kMsgRecentInvoked = 'rInv',
	kMsgClearRecent = 'rClr',
	kMsgRefreshDone = 'rDon'
};

void
OpenLocation(BView* view, int64 locationId)
{
	if (view->Window() == NULL || locationId <= 0)
		return;
	BMessage message(kMsgOpenLocation);
	message.AddInt64("location", locationId);
	view->Window()->PostMessage(&message);
}

// "demo GET /locations/170?imageAliases=small,large signed-in" -> path and query.
bool
SplitKey(const std::string& key, std::string& path, std::string& query)
{
	size_t first = key.find(' ');
	size_t second = first == std::string::npos ? first : key.find(' ', first + 1);
	size_t third = second == std::string::npos ? second : key.find(' ', second + 1);
	if (third == std::string::npos)
		return false;
	std::string target = key.substr(second + 1, third - second - 1);
	size_t question = target.find('?');
	path = target.substr(0, question);
	query = question == std::string::npos ? std::string() : target.substr(question + 1);
	return true;
}

} // namespace

// #pragma mark - LocationItem

LocationItem::LocationItem(const std::string& name, const std::string& detail, int64 locationId, int64 contentId,
	uint32 level, bool expanded)
	:
	BListItem(level, expanded),
	fName(name),
	fDetail(detail),
	fLocationId(locationId),
	fContentId(contentId),
	fLoaded(false),
	fLoading(false),
	fBaseline(0)
{
}

void
LocationItem::Update(BView* owner, const BFont* font)
{
	font_height height;
	font->GetHeight(&height);
	float line = ceilf(height.ascent + height.descent + height.leading);
	fBaseline = ceilf(height.ascent) + 3;
	SetHeight(fDetail.empty() ? line + 6 : line * 2 + 6);
	SetWidth(font->StringWidth(fName.c_str()) + 16);
}

void
LocationItem::DrawItem(BView* owner, BRect frame, bool complete)
{
	rgb_color background = ui_color(IsSelected() ? B_LIST_SELECTED_BACKGROUND_COLOR : B_LIST_BACKGROUND_COLOR);
	rgb_color text = ui_color(IsSelected() ? B_LIST_SELECTED_ITEM_TEXT_COLOR : B_LIST_ITEM_TEXT_COLOR);
	owner->SetLowColor(background);
	if (IsSelected() || complete)
		owner->FillRect(frame, B_SOLID_LOW);
	owner->SetHighColor(text);
	owner->SetDrawingMode(B_OP_OVER);
	float x = frame.left + 4;
	owner->DrawString(fName.c_str(), BPoint(x, frame.top + fBaseline));
	if (!fDetail.empty()) {
		font_height height;
		owner->GetFontHeight(&height);
		float line = ceilf(height.ascent + height.descent + height.leading);
		owner->SetHighColor(tint_color(text, text.red + text.green + text.blue > 384 ? B_DARKEN_1_TINT
			: B_LIGHTEN_1_TINT));
		owner->DrawString(fDetail.c_str(), BPoint(x, frame.top + fBaseline + line));
	}
	owner->SetDrawingMode(B_OP_COPY);
}

// #pragma mark - TreeView

TreeView::TreeView(const char* name)
	:
	BOutlineListView(name, B_SINGLE_SELECTION_LIST)
{
}

void
TreeView::ExpandOrCollapse(BListItem* superItem, bool expand)
{
	BOutlineListView::ExpandOrCollapse(superItem, expand);
	if (expand && Window() != NULL) {
		BMessage message(kMsgTreeExpand);
		message.AddPointer("item", superItem);
		Window()->PostMessage(&message);
	}
}

// #pragma mark - SearchView

SearchView::SearchView(const char* name)
	:
	BView(name, 0),
	fDebounce(NULL),
	fGeneration(0)
{
	SetViewUIColor(B_PANEL_BACKGROUND_COLOR);
	fQuery = new BTextControl("query", B_TRANSLATE("Search:"), "", NULL);
	fQuery->SetModificationMessage(new BMessage(kMsgSearchModified));
	fClassMenu = new BPopUpMenu(B_TRANSLATE("All types"));
	fClassField = new BMenuField("class", B_TRANSLATE("Type:"), fClassMenu);
	fResults = new BListView("results");
	fResults->SetInvocationMessage(new BMessage(kMsgListInvoked));
	fStatus = new BStringView("status", "");
	BScrollView* scroll = new BScrollView("scroll", fResults, 0, false, true);
	BButton* clear = new BButton("clear", B_TRANSLATE("Clear recent searches"), new BMessage(kMsgClearRecent));

	BLayoutBuilder::Group<>(this, B_VERTICAL)
		.SetInsets(B_USE_WINDOW_SPACING)
		.AddGroup(B_HORIZONTAL)
			.Add(fQuery, 3)
			.Add(fClassField, 1)
		.End()
		.Add(fStatus)
		.Add(scroll, 10)
		.AddGroup(B_HORIZONTAL)
			.AddGlue()
			.Add(clear)
		.End()
	.End();
	SetClasses({});
}

void
SearchView::AttachedToWindow()
{
	BView::AttachedToWindow();
	fQuery->SetTarget(this);
	fResults->SetTarget(this);
	for (int32 i = 0; i < fClassMenu->CountItems(); i++)
		fClassMenu->ItemAt(i)->SetTarget(this);
	BButton* clear = dynamic_cast<BButton*>(FindView("clear"));
	if (clear != NULL)
		clear->SetTarget(this);
	ShowRecent();
}

void
SearchView::Focus()
{
	fQuery->MakeFocus(true);
}

void
SearchView::SetQuery(const char* query)
{
	fQuery->SetText(query);
	Run();
}

void
SearchView::Reset()
{
	fQuery->SetText("");
	fClass.clear();
	ShowRecent();
}

void
SearchView::SetClasses(const std::vector<std::pair<std::string, std::string>>& classes)
{
	while (fClassMenu->CountItems() > 0)
		delete fClassMenu->RemoveItem((int32)0);
	BMessage* all = new BMessage(kMsgSearchClass);
	all->AddString("class", "");
	BMenuItem* allItem = new BMenuItem(B_TRANSLATE("All types"), all);
	fClassMenu->AddItem(allItem);
	allItem->SetMarked(true);
	for (const auto& item : classes) {
		BMessage* message = new BMessage(kMsgSearchClass);
		message->AddString("class", item.first.c_str());
		fClassMenu->AddItem(new BMenuItem(item.second.c_str(), message));
	}
	if (Window() != NULL) {
		for (int32 i = 0; i < fClassMenu->CountItems(); i++)
			fClassMenu->ItemAt(i)->SetTarget(this);
	}
	// The class list needs a signed-in request on most sites (gap G14); without it there is no filter.
	fClassField->SetEnabled(!classes.empty());
}

void
SearchView::ShowRecent()
{
	while (fResults->CountItems() > 0)
		delete fResults->RemoveItem((int32)0);
	std::vector<std::string> recent = TheBackend().RecentSearches();
	for (const std::string& query : recent)
		fResults->AddItem(new LocationItem(query, std::string(), 0, 0));
	fStatus->SetText(recent.empty() ? B_TRANSLATE("Type at least two characters to search.")
		: B_TRANSLATE("Recent searches"));
}

void
SearchView::Run()
{
	std::string query = fQuery->Text();
	while (!query.empty() && query.back() == ' ')
		query.pop_back();
	if (query.size() < 2) {
		ShowRecent();
		return;
	}
	int32 generation = ++fGeneration;
	fStatus->SetText(B_TRANSLATE("Searching" B_UTF8_ELLIPSIS));
	std::string siteId = TheBackend().CurrentSite().id;
	std::string parameters = "q=" + expapp::UrlEncode(query) + "&limit=25";
	if (!fClass.empty())
		parameters += "&class=" + expapp::UrlEncode(fClass);
	BMessenger target(this);
	Async("search", [=]() {
		Answer answer = TheBackend().ApiGet(siteId, "/search", parameters);
		BMessage reply(kMsgSearchResult);
		reply.AddInt32("generation", generation);
		reply.AddString("query", query.c_str());
		if (answer.Ok()) {
			reply.AddString("body", answer.body.c_str());
			reply.AddBool("offline", answer.fromCache);
		} else if (answer.status == 0) {
			// Offline: the names and text of what is stored on this device (spec 8).
			expapp::Json items = expapp::Json::MakeArray();
			for (const expapp::CacheEntry& entry : TheBackend().SearchOffline(siteId, query)) {
				std::string path, entryQuery;
				if (!SplitKey(entry.key, path, entryQuery) || path.compare(0, 11, "/locations/") != 0)
					continue;
				expapp::Json item = expapp::Json::MakeObject();
				item.Set("name", expapp::Json::MakeString(entry.name));
				expapp::Json location = expapp::Json::MakeObject();
				location.Set("id", expapp::Json::MakeNumber((double)atoll(path.c_str() + 11)));
				item.Set("location", location);
				items.Push(item);
			}
			expapp::Json page = expapp::Json::MakeObject();
			page.Set("items", items);
			reply.AddString("body", page.Dump().c_str());
			reply.AddBool("offline", true);
		} else {
			reply.AddString("error", ErrorText(answer.apiError).String());
		}
		target.SendMessage(&reply);
	});
}

void
SearchView::ShowResults(const std::string& body, bool offline, int32 generation)
{
	if (generation != fGeneration)
		return;
	while (fResults->CountItems() > 0)
		delete fResults->RemoveItem((int32)0);
	expapp::Json page = expapp::Json::Parse(body);
	for (const expapp::Json& item : page["items"].Items()) {
		int64 location = item["location"].Int("id", item.Int("mainLocationId", 0));
		std::string detail = item.Str("className");
		fResults->AddItem(new LocationItem(item.Str("name"), detail, location, item.Int("id", 0)));
	}
	if (fResults->CountItems() == 0) {
		fStatus->SetText(Format(B_TRANSLATE("No results for \xE2\x80\x9C{query}\xE2\x80\x9D."), "query",
			fQuery->Text()).String());
	} else if (offline) {
		fStatus->SetText(B_TRANSLATE("Offline: searching saved content only."));
	} else {
		BString count;
		count << (int64)page.Int("total", fResults->CountItems());
		fStatus->SetText(Format(B_TRANSLATE("{count} results"), "count", count).String());
	}
}

void
SearchView::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgSearchModified: {
			delete fDebounce;
			BMessage run(kMsgSearchRun);
			fDebounce = new BMessageRunner(BMessenger(this), &run, 300000, 1);
			break;
		}
		case kMsgSearchRun:
			Run();
			break;
		case kMsgSearchClass:
			fClass = message->GetString("class", "");
			Run();
			break;
		case kMsgClearRecent:
			TheBackend().ClearRecentSearches();
			if (fQuery->TextLength() < 2)
				ShowRecent();
			break;
		case kMsgSearchResult: {
			const char* error = NULL;
			if (message->FindString("error", &error) == B_OK) {
				if (message->GetInt32("generation", 0) == fGeneration)
					fStatus->SetText(error);
				break;
			}
			TheBackend().AddRecentSearch(message->GetString("query", ""));
			ShowResults(message->GetString("body", "{}"), message->GetBool("offline", false),
				message->GetInt32("generation", 0));
			break;
		}
		case kMsgListInvoked: {
			LocationItem* item = dynamic_cast<LocationItem*>(fResults->ItemAt(fResults->CurrentSelection()));
			if (item == NULL)
				break;
			if (item->IsPlaceholder()) {
				SetQuery(item->Name().c_str());
				break;
			}
			OpenLocation(this, item->LocationId());
			break;
		}
		default:
			BView::MessageReceived(message);
	}
}

// #pragma mark - SavedView

SavedView::SavedView(const char* name)
	:
	BView(name, 0)
{
	SetViewUIColor(B_PANEL_BACKGROUND_COLOR);
	fTabs = new BTabView("tabs", B_WIDTH_FROM_LABEL);
	fBookmarks = new BListView("bookmarks");
	fBookmarks->SetInvocationMessage(new BMessage(kMsgBookmarkInvoked));
	fOffline = new BListView("offline");
	fOffline->SetInvocationMessage(new BMessage(kMsgOfflineInvoked));
	fOfflineInfo = new BStringView("info", "");

	BView* bookmarks = new BView(B_TRANSLATE("Bookmarks"), 0);
	BLayoutBuilder::Group<>(bookmarks, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(new BScrollView("scroll", fBookmarks, 0, false, true))
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("remove", B_TRANSLATE("Remove bookmark"), new BMessage(kMsgSavedRemove)))
			.AddGlue()
		.End()
	.End();

	BView* offline = new BView(B_TRANSLATE("Offline"), 0);
	BLayoutBuilder::Group<>(offline, B_VERTICAL)
		.SetInsets(B_USE_DEFAULT_SPACING)
		.Add(fOfflineInfo)
		.Add(new BScrollView("scroll", fOffline, 0, false, true))
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("unpin", B_TRANSLATE("Remove from offline"), new BMessage(kMsgSavedRemove)))
			.Add(new BButton("refresh", B_TRANSLATE("Refresh all"), new BMessage(kMsgSavedRefreshAll)))
			.AddGlue()
		.End()
	.End();

	fTabs->AddTab(bookmarks);
	fTabs->AddTab(offline);
	BLayoutBuilder::Group<>(this, B_VERTICAL)
		.SetInsets(B_USE_WINDOW_SPACING)
		.Add(fTabs)
	.End();
}

void
SavedView::AttachedToWindow()
{
	BView::AttachedToWindow();
	fBookmarks->SetTarget(this);
	fOffline->SetTarget(this);
	for (const char* name : {"remove", "unpin", "refresh"}) {
		BButton* button = dynamic_cast<BButton*>(FindView(name));
		if (button != NULL)
			button->SetTarget(this);
	}
}

void
SavedView::Reload()
{
	std::string siteId = TheBackend().CurrentSite().id;
	while (fBookmarks->CountItems() > 0)
		delete fBookmarks->RemoveItem((int32)0);
	for (const Bookmark& bookmark : TheBackend().Bookmarks(siteId))
		fBookmarks->AddItem(new LocationItem(bookmark.name, bookmark.url, bookmark.locationId, bookmark.contentId));
	if (fBookmarks->CountItems() == 0)
		fBookmarks->AddItem(new LocationItem(B_TRANSLATE("No bookmarks yet. Use Bookmark on any page to keep it "
			"here."), std::string(), 0));

	while (fOffline->CountItems() > 0)
		delete fOffline->RemoveItem((int32)0);
	int64 total = 0;
	for (const expapp::CacheEntry& entry : TheBackend().PinnedEntries(siteId)) {
		std::string path, query;
		SplitKey(entry.key, path, query);
		int64 location = path.compare(0, 11, "/locations/") == 0 && path.find('/', 11) == std::string::npos
			? atoll(path.c_str() + 11) : 0;
		if (location == 0)
			continue;
		total += entry.bytes;
		LocationItem* item = new LocationItem(entry.name.empty() ? path : entry.name,
			FormatBytes(entry.bytes).String(), location);
		item->SetKey(entry.key);
		fOffline->AddItem(item);
	}
	if (fOffline->CountItems() == 0)
		fOffline->AddItem(new LocationItem(B_TRANSLATE("Nothing saved for offline reading."), std::string(), 0));
	fOfflineInfo->SetText(Format(B_TRANSLATE("Stored on this device: {size} of {limit}"), "size",
		FormatBytes(TheBackend().CacheBytes())).ReplaceAll("{limit}",
			FormatBytes(TheBackend().CacheLimit()).String()).String());
}

void
SavedView::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgBookmarkInvoked:
		case kMsgOfflineInvoked: {
			BListView* list = message->what == kMsgBookmarkInvoked ? fBookmarks : fOffline;
			LocationItem* item = dynamic_cast<LocationItem*>(list->ItemAt(list->CurrentSelection()));
			if (item != NULL)
				OpenLocation(this, item->LocationId());
			break;
		}
		case kMsgSavedRemove: {
			std::string siteId = TheBackend().CurrentSite().id;
			bool bookmarks = fTabs->Selection() == 0;
			BListView* list = bookmarks ? fBookmarks : fOffline;
			LocationItem* item = dynamic_cast<LocationItem*>(list->ItemAt(list->CurrentSelection()));
			if (item == NULL || item->IsPlaceholder())
				break;
			if (bookmarks) {
				TheBackend().RemoveBookmark(siteId, item->ContentId());
			} else {
				std::string path, query;
				if (SplitKey(item->Key(), path, query)) {
					TheBackend().Pin(siteId, path, query, false);
					TheBackend().Pin(siteId, path + "/children", "limit=50", false);
				}
			}
			Reload();
			break;
		}
		case kMsgSavedRefreshAll: {
			std::string siteId = TheBackend().CurrentSite().id;
			BMessenger target(this);
			Async("refresh offline", [=]() {
				for (const expapp::CacheEntry& entry : TheBackend().PinnedEntries(siteId)) {
					std::string path, query;
					if (SplitKey(entry.key, path, query))
						TheBackend().ApiGet(siteId, path, query, false);
				}
				TheBackend().SaveCache();
				target.SendMessage(kMsgRefreshDone);
			});
			break;
		}
		case kMsgRefreshDone:
			Reload();
			Notify(B_TRANSLATE("Offline content"), B_TRANSLATE("Saved pages are up to date."));
			break;
		default:
			BView::MessageReceived(message);
	}
}
