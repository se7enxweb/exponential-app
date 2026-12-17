// SPDX-License-Identifier: GPL-2.0-or-later
// The app shell: menus (the application, Site, Go, Mode and Help menus; F1 opens the documentation), a toolbar
// with the modes the user has and the destinations of the mode, the content tree (R2) beside the cards of the
// screens, and a status line for the offline banner and errors.
#ifndef EXP_MAINWINDOW_H
#define EXP_MAINWINDOW_H

#include <map>
#include <string>
#include <vector>

#include <Button.h>
#include <CardLayout.h>
#include <Menu.h>
#include <MenuBar.h>
#include <ScrollView.h>
#include <StringView.h>
#include <Window.h>

#include "Routes.h"

class AdminView;
class ContentView;
class EditorView;
class LocationItem;
class SavedView;
class SearchView;
class SettingsWindow;
class TreeView;

class MainWindow : public BWindow {
public:
							MainWindow();
	virtual	bool			QuitRequested();
	virtual	void			MessageReceived(BMessage* message);
	virtual	void			DispatchMessage(BMessage* message, BHandler* handler);

			void			OpenRoute(const std::string& link);

private:
	enum Card { kContentCard = 0, kSearchCard, kSavedCard, kEditorCard, kAdminCard };

			void			BuildMenus();
			void			RebuildSiteMenu();
			void			UpdateModes();
			void			SwitchSite(const std::string& id);
			void			SetMode(int mode);
			void			ShowCard(Card card);
			void			GoHome();
			void			OpenLocation(int64 id, bool history = true);
			void			OpenContentId(int64 id);
			void			ResolvePath(const std::string& path);
			void			Load(const std::string& path, const std::string& query, bool history);
			void			LoadChildren(int64 location, int64 offset, bool append);
			void			ShowLoaded(BMessage* message);
			void			PopulateTree(int64 location, const std::string& body);
			void			HandleUrl(const std::string& url);
			void			SetStatus(const BString& text, bool error = false);
			void			Discover();
			void			OpenSettings();
			void			OpenDocs();
			void			ToggleBookmark();
			void			ToggleOffline();
			void			Back();

			BMenuBar*		fMenuBar;
			BMenu*			fSiteMenu;
			BMenu*			fModeMenu;
			BButton*		fModeButtons[3];
			BButton*		fHomeButton;
			BButton*		fSearchButton;
			BButton*		fSavedButton;
			BView*			fReaderTools;
			TreeView*		fTree;
			BScrollView*	fTreeScroll;
			BCardLayout*	fCards;
			ContentView*	fContent;
			SearchView*		fSearch;
			SavedView*		fSaved;
			EditorView*		fEditor;
			AdminView*		fAdmin;
			BStringView*	fStatus;
			BMessenger		fSettings;

			std::string		fSiteId;
			int				fMode;
			int32			fGeneration;
			int64			fLocation;
			std::string		fPath;
			std::string		fQuery;
			std::string		fLoadedBody;
			std::vector<std::string> fHistory;
			std::map<int64, LocationItem*> fTreeItems;
			bool			fCanEdit;
};

#endif
