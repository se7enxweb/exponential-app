// SPDX-License-Identifier: GPL-2.0-or-later
// R4 Search and R5 Saved, and the list rows they share with the content tree.
#ifndef EXP_LISTS_H
#define EXP_LISTS_H

#include <string>
#include <vector>

#include <ListItem.h>
#include <ListView.h>
#include <MenuField.h>
#include <MessageRunner.h>
#include <OutlineListView.h>
#include <PopUpMenu.h>
#include <StringView.h>
#include <TabView.h>
#include <TextControl.h>
#include <View.h>

#include "Backend.h"

// A row that opens a location: name, class and state, with a second line in a lighter tone.
class LocationItem : public BListItem {
public:
							LocationItem(const std::string& name, const std::string& detail, int64 locationId,
								int64 contentId = 0, uint32 level = 0, bool expanded = false);
	virtual	void			DrawItem(BView* owner, BRect frame, bool complete = false);
	virtual	void			Update(BView* owner, const BFont* font);

			int64			LocationId() const { return fLocationId; }
			int64			ContentId() const { return fContentId; }
			const std::string& Name() const { return fName; }
			const std::string& Detail() const { return fDetail; }
			bool			Loaded() const { return fLoaded; }
			void			SetLoaded(bool loaded) { fLoaded = loaded; }
			bool			Loading() const { return fLoading; }
			void			SetLoading(bool loading) { fLoading = loading; }
			bool			IsPlaceholder() const { return fLocationId == 0 && fContentId == 0; }
			std::string		Key() const { return fKey; }
			void			SetKey(const std::string& key) { fKey = key; }

private:
			std::string		fName;
			std::string		fDetail;
			std::string		fKey;
			int64			fLocationId;
			int64			fContentId;
			bool			fLoaded;
			bool			fLoading;
			float			fBaseline;
};

// R2: the content tree. Children load when a node is expanded.
class TreeView : public BOutlineListView {
public:
							TreeView(const char* name);
protected:
	virtual	void			ExpandOrCollapse(BListItem* superItem, bool expand);
};

class SearchView : public BView {
public:
							SearchView(const char* name);
	virtual	void			AttachedToWindow();
	virtual	void			MessageReceived(BMessage* message);

			void			Focus();
			void			SetQuery(const char* query);
			void			Reset();
			void			SetClasses(const std::vector<std::pair<std::string, std::string>>& classes);

private:
			void			Run();
			void			ShowRecent();
			void			ShowResults(const std::string& body, bool offline, int32 generation);

			BTextControl*	fQuery;
			BPopUpMenu*		fClassMenu;
			BMenuField*		fClassField;
			BListView*		fResults;
			BStringView*	fStatus;
			BMessageRunner*	fDebounce;
			std::string		fClass;
			int32			fGeneration;
};

class SavedView : public BView {
public:
							SavedView(const char* name);
	virtual	void			AttachedToWindow();
	virtual	void			MessageReceived(BMessage* message);

			void			Reload();

private:
			BTabView*		fTabs;
			BListView*		fBookmarks;
			BListView*		fOffline;
			BStringView*	fOfflineInfo;
};

#endif
