// SPDX-License-Identifier: GPL-2.0-or-later
// S1 Settings: sites (add, remove, order, default), sign-in per site (personal API key, or the browser through the
// loopback redirect), text size and high contrast, offline storage, Help & documentation, About.
#ifndef EXP_SETTINGSWINDOW_H
#define EXP_SETTINGSWINDOW_H

#include <string>

#include <Button.h>
#include <CheckBox.h>
#include <ListView.h>
#include <Messenger.h>
#include <Slider.h>
#include <StringView.h>
#include <TextControl.h>
#include <Window.h>

class SettingsWindow : public BWindow {
public:
							SettingsWindow(BMessenger mainWindow);
	virtual	void			MessageReceived(BMessage* message);
	virtual	bool			QuitRequested();

			void			FocusAddSite(const char* url);

private:
			void			ReloadSites();
			void			UpdateSiteDetails();
			std::string		SelectedSiteId();
			void			UpdateStorage();

			BMessenger		fMain;
			BListView*		fSites;
			BTextControl*	fNewUrl;
			BButton*		fAdd;
			BStringView*	fAddStatus;
			BStringView*	fAccount;
			BTextControl*	fApiKey;
			BTextControl*	fClientId;
			BCheckBox*		fLoopback;
			BButton*		fBrowserSignIn;
			BButton*		fSignOut;
			BSlider*		fTextScale;
			BCheckBox*		fHighContrast;
			BSlider*		fCacheLimit;
			BStringView*	fStorage;
};

#endif
