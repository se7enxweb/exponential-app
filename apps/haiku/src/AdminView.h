// SPDX-License-Identifier: GPL-2.0-or-later
// Admin mode: A1 Dashboard, A3 Notifications, A5 Cache, A6 System, each only with its feature set switched on
// (otherwise a card names the setting). A2 Approvals and A4 Users open on the website from this app.
#ifndef EXP_ADMINVIEW_H
#define EXP_ADMINVIEW_H

#include <string>

#include <Button.h>
#include <ListView.h>
#include <MessageRunner.h>
#include <StringView.h>
#include <TabView.h>
#include <TextControl.h>
#include <TextView.h>
#include <View.h>

class AdminView : public BView {
public:
							AdminView(const char* name);
	virtual					~AdminView();
	virtual	void			AttachedToWindow();
	virtual	void			MessageReceived(BMessage* message);

			void			Refresh();
			void			StartAutoRefresh(bool on);
			void			ShowTab(int32 index);

private:
			void			SetText(BTextView* view, const BString& text);

			BTabView*		fTabs;
			BTextView*		fDashboard;
			BListView*		fNotifications;
			BStringView*	fNotificationStatus;
			BTextView*		fCache;
			BTextControl*	fTags;
			BTextView*		fSystem;
			BString			fDiagnostics;
			BMessageRunner*	fRunner;
			int32			fGeneration;
};

#endif
