// SPDX-License-Identifier: GPL-2.0-or-later
#include "SettingsWindow.h"

#include <Application.h>
#include <Catalog.h>
#include <LayoutBuilder.h>
#include <ListItem.h>
#include <Roster.h>
#include <ScrollView.h>
#include <SeparatorView.h>

#include "AppModel.h"
#include "Backend.h"
#include "Defs.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "SettingsWindow"

namespace {

enum {
	kMsgSiteChecked = 'sChk',
	kMsgSignInDone = 'sSid',
	kMsgOpenAppearance = 'sApp',
	kMsgOpenLocale = 'sLoc',
	kMsgClientId = 'sCid'
};

class SiteItem : public BStringItem {
public:
	SiteItem(const expapp::Site& site, bool isDefault)
		:
		BStringItem(""),
		fId(site.id)
	{
		BString text(site.name.c_str());
		text << "  \xE2\x80\x94  " << site.baseUrl.c_str();
		if (isDefault)
			text << "  (" << B_TRANSLATE("default") << ")";
		SetText(text.String());
	}

	const std::string& Id() const { return fId; }

private:
	std::string fId;
};

BView*
Heading(const char* text)
{
	BStringView* view = new BStringView(NULL, text);
	BFont font(be_bold_font);
	font.SetSize(ScaledSize(be_plain_font->Size()) * 1.15f);
	view->SetFont(&font);
	return view;
}

} // namespace

SettingsWindow::SettingsWindow(BMessenger mainWindow)
	:
	BWindow(BRect(160, 100, 820, 760), B_TRANSLATE("Settings"), B_TITLED_WINDOW,
		B_AUTO_UPDATE_SIZE_LIMITS | B_CLOSE_ON_ESCAPE),
	fMain(mainWindow)
{
	const expapp::AppConfig& config = TheBackend().Config();
	fSites = new BListView("sites");
	fSites->SetSelectionMessage(new BMessage(kMsgSiteSelected));
	fNewUrl = new BTextControl("url", B_TRANSLATE("Address:"), "", NULL);
	fAdd = new BButton("add", B_TRANSLATE("Add site"), new BMessage(kMsgAddSite));
	fAddStatus = new BStringView("addStatus", "");
	fAccount = new BStringView("account", "");
	fApiKey = new BTextControl("apiKey", B_TRANSLATE("Personal API key:"), "", new BMessage(kMsgSaveApiKey));
	fApiKey->TextView()->HideTyping(true);
	fClientId = new BTextControl("clientId", B_TRANSLATE("OAuth client ID:"), "", new BMessage(kMsgClientId));
	BString loopback = Format(B_TRANSLATE("This site has registered the redirect {redirect}"), "redirect",
		config.LoopbackRedirect().c_str());
	fLoopback = new BCheckBox("loopback", loopback.String(), new BMessage(kMsgLoopbackToggled));
	fBrowserSignIn = new BButton("browser", B_TRANSLATE("Sign in with the browser"),
		new BMessage(kMsgSignInBrowser));
	fSignOut = new BButton("signOut", B_TRANSLATE("Sign out"), new BMessage(kMsgSignOut));

	fTextScale = new BSlider("textScale", B_TRANSLATE("Text size"), new BMessage(kMsgTextScale), 85, 200,
		B_HORIZONTAL);
	fTextScale->SetModificationMessage(new BMessage(kMsgTextScale));
	fTextScale->SetLimitLabels("85 %", "200 %");
	fTextScale->SetHashMarks(B_HASH_MARKS_BOTTOM);
	fTextScale->SetHashMarkCount(5);
	fTextScale->SetValue(TheBackend().TextScale());
	fHighContrast = new BCheckBox("contrast", B_TRANSLATE("High contrast"), new BMessage(kMsgHighContrast));
	fHighContrast->SetValue(TheBackend().HighContrast() ? B_CONTROL_ON : B_CONTROL_OFF);

	fCacheLimit = new BSlider("cacheLimit", B_TRANSLATE("Offline storage limit"), new BMessage(kMsgCacheLimit),
		50, 2048, B_HORIZONTAL);
	fCacheLimit->SetLimitLabels("50 MB", "2 GB");
	fCacheLimit->SetValue((int32)(TheBackend().CacheLimit() / (1024 * 1024)));
	fStorage = new BStringView("storage", "");

	LinkView* docs = new LinkView("docs", B_TRANSLATE("Help & documentation"), config.docsUrl.c_str(), true);

	BLayoutBuilder::Group<>(this, B_VERTICAL)
		.SetInsets(B_USE_WINDOW_SPACING)
		.Add(Heading(B_TRANSLATE("Sites")))
		.Add(new BScrollView("sitesScroll", fSites, 0, false, true), 3)
		.AddGroup(B_HORIZONTAL)
			.Add(new BButton("up", B_TRANSLATE("Move up"), new BMessage(kMsgSiteUp)))
			.Add(new BButton("down", B_TRANSLATE("Move down"), new BMessage(kMsgSiteDown)))
			.Add(new BButton("default", B_TRANSLATE("Make default"), new BMessage(kMsgSiteDefault)))
			.Add(new BButton("remove", B_TRANSLATE("Remove"), new BMessage(kMsgRemoveSite)))
			.AddGlue()
		.End()
		.AddGroup(B_HORIZONTAL)
			.Add(fNewUrl, 3)
			.Add(fAdd)
		.End()
		.Add(fAddStatus)
		.Add(new BSeparatorView(B_HORIZONTAL))
		.Add(Heading(B_TRANSLATE("Account")))
		.Add(fAccount)
		.Add(fApiKey)
		.Add(fClientId)
		.Add(fLoopback)
		.AddGroup(B_HORIZONTAL)
			.Add(fBrowserSignIn)
			.Add(fSignOut)
			.AddGlue()
		.End()
		.Add(new BSeparatorView(B_HORIZONTAL))
		.Add(Heading(B_TRANSLATE("Appearance and language")))
		.Add(fTextScale)
		.Add(fHighContrast)
		.AddGroup(B_HORIZONTAL)
			.Add(new BStringView(NULL, B_TRANSLATE("Colors and language follow the system preferences.")))
			.AddGlue()
			.Add(new BButton("appearance", B_TRANSLATE("Appearance" B_UTF8_ELLIPSIS),
				new BMessage(kMsgOpenAppearance)))
			.Add(new BButton("locale", B_TRANSLATE("Locale" B_UTF8_ELLIPSIS), new BMessage(kMsgOpenLocale)))
		.End()
		.Add(new BSeparatorView(B_HORIZONTAL))
		.Add(Heading(B_TRANSLATE("Offline")))
		.Add(fCacheLimit)
		.AddGroup(B_HORIZONTAL)
			.Add(fStorage)
			.AddGlue()
			.Add(new BButton("clear", B_TRANSLATE("Clear offline storage"), new BMessage(kMsgClearCache)))
		.End()
		.Add(new BSeparatorView(B_HORIZONTAL))
		.AddGroup(B_HORIZONTAL)
			.Add(docs)
			.AddGlue()
			.Add(new BButton("about", B_TRANSLATE("About" B_UTF8_ELLIPSIS), new BMessage(B_ABOUT_REQUESTED)))
		.End()
	.End();

	if (!config.allowUserSites) {
		fNewUrl->SetEnabled(false);
		fAdd->SetEnabled(false);
		fAddStatus->SetText(B_TRANSLATE("This app is set up for its own sites only."));
	}
	ReloadSites();
	UpdateStorage();
}

bool
SettingsWindow::QuitRequested()
{
	return true;
}

void
SettingsWindow::FocusAddSite(const char* url)
{
	if (url != NULL)
		fNewUrl->SetText(url);
	fNewUrl->MakeFocus(true);
}

std::string
SettingsWindow::SelectedSiteId()
{
	SiteItem* item = dynamic_cast<SiteItem*>(fSites->ItemAt(fSites->CurrentSelection()));
	return item != NULL ? item->Id() : TheBackend().CurrentSite().id;
}

void
SettingsWindow::ReloadSites()
{
	std::string selected = fSites->CountItems() > 0 ? SelectedSiteId() : TheBackend().CurrentSite().id;
	while (fSites->CountItems() > 0)
		delete fSites->RemoveItem((int32)0);
	expapp::Site current = TheBackend().CurrentSite();
	std::vector<expapp::Site> sites = TheBackend().Sites();
	std::string defaultId = TheBackend().DefaultSiteId();
	for (const expapp::Site& site : sites) {
		fSites->AddItem(new SiteItem(site, site.id == defaultId));
		if (site.id == selected)
			fSites->Select(fSites->CountItems() - 1);
	}
	UpdateSiteDetails();
}

void
SettingsWindow::UpdateSiteDetails()
{
	std::string siteId = SelectedSiteId();
	expapp::Site site;
	if (!TheBackend().FindSite(siteId, site))
		return;
	SiteState state = TheBackend().State(siteId);
	BString account;
	if (!TheBackend().SignedIn(siteId)) {
		account = B_TRANSLATE("Not signed in. Reading works without an account.");
	} else if (!state.userName.empty()) {
		account = Format(B_TRANSLATE("Signed in as {name}"), "name", state.userName.c_str());
	} else {
		account = B_TRANSLATE("Signed in");
	}
	if (TheBackend().UsesApiKey(siteId))
		account << " (" << B_TRANSLATE("personal API key") << ")";
	fAccount->SetText(account.String());
	fClientId->SetText(site.clientId.c_str());
	fClientId->SetEnabled(!site.fromConfig);
	fLoopback->SetValue(site.loopbackSignIn ? B_CONTROL_ON : B_CONTROL_OFF);
	fBrowserSignIn->SetEnabled(site.loopbackSignIn);
	fSignOut->SetEnabled(TheBackend().SignedIn(siteId));
	fApiKey->SetText("");
}

void
SettingsWindow::UpdateStorage()
{
	fStorage->SetText(Format(B_TRANSLATE("Stored on this device: {size}"), "size",
		FormatBytes(TheBackend().CacheBytes())).String());
}

void
SettingsWindow::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgSiteSelected:
			UpdateSiteDetails();
			break;
		case kMsgSiteUp:
		case kMsgSiteDown:
			TheBackend().MoveSite(SelectedSiteId(), message->what == kMsgSiteUp ? -1 : 1);
			ReloadSites();
			fMain.SendMessage(kMsgSitesChanged);
			break;
		case kMsgSiteDefault:
			TheBackend().SetDefaultSite(SelectedSiteId());
			ReloadSites();
			break;
		case kMsgRemoveSite: {
			expapp::Site site;
			if (!TheBackend().FindSite(SelectedSiteId(), site))
				break;
			if (site.fromConfig) {
				fAddStatus->SetText(B_TRANSLATE("Sites of the app's configuration cannot be removed."));
				break;
			}
			TheBackend().RemoveSite(site.id);
			ReloadSites();
			fMain.SendMessage(kMsgSitesChanged);
			break;
		}
		case kMsgAddSite: {
			// From the /add-site?url= link (Setup > App Connect of a site): filled in, added after a click.
			const char* prefill = NULL;
			if (message->FindString("url", &prefill) == B_OK) {
				FocusAddSite(prefill);
				break;
			}
			std::string url = expapp::NormalizeSiteUrl(fNewUrl->Text());
			if (url.empty())
				break;
			fAdd->SetEnabled(false);
			fAddStatus->SetText(B_TRANSLATE("Checking the site" B_UTF8_ELLIPSIS));
			BMessenger target(this);
			Async("check site", [=]() {
				std::string name;
				expapp::SiteCheck check = TheBackend().CheckSite(url, name);
				BMessage reply(kMsgSiteChecked);
				reply.AddString("url", url.c_str());
				reply.AddString("name", name.c_str());
				reply.AddInt32("check", (int32)check);
				target.SendMessage(&reply);
			});
			break;
		}
		case kMsgSiteChecked: {
			fAdd->SetEnabled(true);
			expapp::SiteCheck check = (expapp::SiteCheck)message->GetInt32("check", 0);
			if (check != expapp::SiteCheck::Ok) {
				fAddStatus->SetText(SiteCheckText(check).String());
				break;
			}
			expapp::Site site;
			site.baseUrl = message->GetString("url", "");
			site.id = expapp::SiteIdFor(site.baseUrl, TheBackend().Sites());
			site.name = message->GetString("name", "");
			if (site.name.empty())
				site.name = site.baseUrl.substr(site.baseUrl.find("://") + 3);
			if (!TheBackend().AddSite(site)) {
				fAddStatus->SetText(B_TRANSLATE("This site is already in the list."));
				break;
			}
			fAddStatus->SetText(Format(B_TRANSLATE("Added {name}."), "name", site.name.c_str()).String());
			fNewUrl->SetText("");
			ReloadSites();
			fMain.SendMessage(kMsgSitesChanged);
			break;
		}
		case kMsgClientId: {
			expapp::Site site;
			if (TheBackend().FindSite(SelectedSiteId(), site) && !site.fromConfig && fClientId->TextLength() > 0) {
				site.clientId = fClientId->Text();
				TheBackend().UpdateSite(site);
			}
			break;
		}
		case kMsgLoopbackToggled: {
			expapp::Site site;
			if (TheBackend().FindSite(SelectedSiteId(), site)) {
				site.loopbackSignIn = fLoopback->Value() == B_CONTROL_ON;
				TheBackend().UpdateSite(site);
			}
			UpdateSiteDetails();
			break;
		}
		case kMsgSaveApiKey: {
			std::string key = fApiKey->Text();
			if (key.empty())
				break;
			std::string siteId = SelectedSiteId();
			TheBackend().SetApiKey(siteId, key);
			fApiKey->SetText("");
			fAccount->SetText(B_TRANSLATE("Checking the key" B_UTF8_ELLIPSIS));
			BMessenger target(this);
			BMessenger main = fMain;
			Async("discover", [=]() {
				TheBackend().Discover(siteId, true);
				target.SendMessage(kMsgSiteSelected);
				BMessage changed(kMsgSessionChanged);
				changed.AddString("site", siteId.c_str());
				main.SendMessage(&changed);
			});
			break;
		}
		case kMsgSignInBrowser: {
			std::string siteId = SelectedSiteId();
			fBrowserSignIn->SetEnabled(false);
			fAccount->SetText(B_TRANSLATE("Waiting for the sign-in in the browser" B_UTF8_ELLIPSIS));
			BMessenger target(this);
			Async("sign in", [=]() {
				BString error = TheBackend().SignInWithBrowser(siteId);
				if (error.IsEmpty())
					TheBackend().Discover(siteId, true);
				BMessage reply(kMsgSignInDone);
				reply.AddString("site", siteId.c_str());
				reply.AddString("error", error.String());
				target.SendMessage(&reply);
			});
			break;
		}
		case kMsgSignInDone: {
			BString error = message->GetString("error", "");
			UpdateSiteDetails();
			if (!error.IsEmpty()) {
				fAccount->SetText(error.String());
				Notify(B_TRANSLATE("Sign in"), error.String(), true);
			} else {
				Notify(B_TRANSLATE("Sign in"), fAccount->Text());
			}
			BMessage changed(kMsgSessionChanged);
			changed.AddString("site", message->GetString("site", ""));
			fMain.SendMessage(&changed);
			break;
		}
		case kMsgSignOut: {
			std::string siteId = SelectedSiteId();
			TheBackend().SignOut(siteId);
			UpdateSiteDetails();
			BMessage changed(kMsgSessionChanged);
			changed.AddString("site", siteId.c_str());
			fMain.SendMessage(&changed);
			break;
		}
		case kMsgTextScale:
			TheBackend().SetTextScale((int)fTextScale->Value());
			fMain.SendMessage(kMsgPrefsChanged);
			break;
		case kMsgHighContrast:
			TheBackend().SetHighContrast(fHighContrast->Value() == B_CONTROL_ON);
			fMain.SendMessage(kMsgPrefsChanged);
			break;
		case kMsgCacheLimit:
			TheBackend().SetCacheLimit((int64)fCacheLimit->Value() * 1024 * 1024);
			UpdateStorage();
			break;
		case kMsgClearCache:
			TheBackend().ClearCache();
			UpdateStorage();
			break;
		case kMsgOpenAppearance:
			be_roster->Launch("application/x-vnd.Haiku-Appearance");
			break;
		case kMsgOpenLocale:
			be_roster->Launch("application/x-vnd.Haiku-Locale");
			break;
		case B_ABOUT_REQUESTED:
			be_app->PostMessage(B_ABOUT_REQUESTED);
			break;
		default:
			BWindow::MessageReceived(message);
	}
}
