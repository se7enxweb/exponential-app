// SPDX-License-Identifier: GPL-2.0-or-later
#include "ExpAboutWindow.h"

#include <Alert.h>
#include <Application.h>
#include <Bitmap.h>
#include <Button.h>
#include <Catalog.h>
#include <Clipboard.h>
#include <GroupView.h>
#include <LayoutBuilder.h>
#include <NodeInfo.h>
#include <Roster.h>
#include <ScrollView.h>
#include <SeparatorView.h>
#include <SpaceLayoutItem.h>
#include <StringView.h>
#include <TextView.h>

#include "AppModel.h"
#include "Backend.h"
#include "Generated.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "AboutWindow"

namespace {

enum {
	kMsgCopyVersion = 'bCpy',
	kMsgShowLicense = 'bLic',
	kMsgShowComponents = 'bCmp'
};

class IconView : public BView {
public:
	IconView()
		:
		BView("icon", B_WILL_DRAW),
		fIcon(new BBitmap(BRect(0, 0, 63, 63), B_RGBA32))
	{
		app_info info;
		if (be_app->GetAppInfo(&info) != B_OK
			|| BNodeInfo::GetTrackerIcon(&info.ref, fIcon, (icon_size)64) != B_OK) {
			delete fIcon;
			fIcon = NULL;
		}
		SetExplicitSize(BSize(64, 64));
	}

	~IconView()
	{
		delete fIcon;
	}

	void AttachedToWindow()
	{
		BView::AttachedToWindow();
		AdoptParentColors();
	}

	void Draw(BRect)
	{
		if (fIcon == NULL)
			return;
		SetDrawingMode(B_OP_ALPHA);
		DrawBitmap(fIcon, BPoint(0, 0));
	}

private:
	BBitmap* fIcon;
};

const char*
Text(const std::string& text)
{
	const char* translated = TranslateCore(text);
	return translated != NULL ? translated : text.c_str();
}

} // namespace

AboutWindow::AboutWindow()
	:
	BWindow(BRect(140, 80, 720, 760), "", B_TITLED_WINDOW, B_AUTO_UPDATE_SIZE_LIMITS | B_CLOSE_ON_ESCAPE)
{
	const expapp::AppConfig& config = TheBackend().Config();
	SetTitle(Format(B_TRANSLATE("About {app}"), "app", config.name.c_str()).String());
	expapp::BuildInfo build = GeneratedBuildInfo();
	std::vector<expapp::AboutSection> sections = expapp::BuildAbout(config, build);

	BGroupView* content = new BGroupView(B_VERTICAL, B_USE_HALF_ITEM_SPACING);
	content->GroupLayout()->SetInsets(B_USE_WINDOW_SPACING);
	BFont headingFont(be_bold_font);
	headingFont.SetSize(ScaledSize(be_plain_font->Size()) * 1.2f);
	BFont titleFont(be_bold_font);
	titleFont.SetSize(ScaledSize(be_plain_font->Size()) * 1.8f);
	BFont bodyFont(be_plain_font);
	bodyFont.SetSize(ScaledSize(be_plain_font->Size()));

	for (const expapp::AboutSection& section : sections) {
		if (section.id == "program") {
			BStringView* name = new BStringView("name", section.lines[0].c_str());
			name->SetFont(&titleFont);
			BStringView* credit = new BStringView("credit", Text(section.lines[1]));
			credit->SetFont(&bodyFont);
			BLayoutBuilder::Group<>(content)
				.AddGroup(B_HORIZONTAL)
					.Add(new IconView())
					.AddGroup(B_VERTICAL, 0)
						.Add(name)
						.Add(credit)
					.End()
					.AddGlue()
				.End();
			continue;
		}
		content->AddChild(new BSeparatorView(B_HORIZONTAL));
		BStringView* heading = new BStringView(section.id.c_str(), Text(section.heading));
		heading->SetFont(&headingFont);
		content->AddChild(heading);
		if (section.id == "version") {
			// Version number, branch version, release version, release date: one block, copied as one.
			const char* labels[] = {B_TRANSLATE("Version number"), B_TRANSLATE("Branch version"),
				B_TRANSLATE("Release version"), B_TRANSLATE("Release date")};
			fVersionText = "";
			for (size_t i = 0; i < section.lines.size() && i < 4; i++) {
				BString line;
				line << labels[i] << ": " << Text(section.lines[i]);
				fVersionText << line << "\n";
				BStringView* view = new BStringView(NULL, line.String());
				view->SetFont(&bodyFont);
				content->AddChild(view);
			}
			BLayoutBuilder::Group<>(content)
				.AddGroup(B_HORIZONTAL)
					.Add(new BButton("copy", B_TRANSLATE("Copy version details"), new BMessage(kMsgCopyVersion)))
					.AddGlue()
				.End();
			continue;
		}
		for (const std::string& line : section.lines) {
			BStringView* view = new BStringView(NULL, Text(line));
			view->SetFont(&bodyFont);
			content->AddChild(view);
		}
		for (const expapp::LinkItem& link : section.links) {
			LinkView* view = new LinkView(NULL, Text(link.label), link.url.c_str(), link.primary);
			if (link.url == "app:license")
				view->SetMessage(new BMessage(kMsgShowLicense));
			else if (link.url == "app:components")
				view->SetMessage(new BMessage(kMsgShowComponents));
			else
				view->SetToolTip(link.url.c_str());
			content->AddChild(view);
		}
	}
	content->AddChild(BSpaceLayoutItem::CreateGlue());

	BScrollView* scroll = new BScrollView("scroll", content, 0, false, true, B_NO_BORDER);
	BLayoutBuilder::Group<>(this, B_VERTICAL, 0)
		.Add(scroll)
	.End();
	for (int32 i = 0; i < content->CountChildren(); i++) {
		LinkView* link = dynamic_cast<LinkView*>(content->ChildAt(i));
		if (link != NULL && link->Message() != NULL)
			link->SetTarget(this);
	}
}

void
AboutWindow::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgCopyVersion:
			if (be_clipboard->Lock()) {
				be_clipboard->Clear();
				be_clipboard->Data()->AddData("text/plain", B_MIME_TYPE, fVersionText.String(),
					fVersionText.Length());
				be_clipboard->Commit();
				be_clipboard->Unlock();
			}
			break;
		case kMsgShowLicense: {
			BWindow* window = new BWindow(BRect(180, 120, 780, 700), B_TRANSLATE("License"), B_TITLED_WINDOW,
				B_AUTO_UPDATE_SIZE_LIMITS | B_CLOSE_ON_ESCAPE);
			BTextView* text = new BTextView("license");
			text->SetText(kLicenseText);
			text->MakeEditable(false);
			text->SetWordWrap(true);
			BFont fixed(be_fixed_font);
			text->SetFontAndColor(&fixed);
			BLayoutBuilder::Group<>(window, B_VERTICAL, 0)
				.Add(new BScrollView("scroll", text, 0, false, true, B_NO_BORDER))
			.End();
			window->Show();
			break;
		}
		case kMsgShowComponents: {
			BAlert* alert = new BAlert(B_TRANSLATE("Open-source components"),
				"exponentialcms-client-haiku 0.0.1 \xE2\x80\x94 MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later\n"
				"https://github.com/se7enxweb/exponentialcms-client-haiku\n\n"
				"Haiku API (Application, Interface, Locale, Network, Storage, Support, Translation Kits) "
				"\xE2\x80\x94 MIT\nhttps://www.haiku-os.org",
				B_TRANSLATE("Close"));
			alert->SetFlags(alert->Flags() | B_CLOSE_ON_ESCAPE);
			alert->Go(NULL);
			break;
		}
		default:
			BWindow::MessageReceived(message);
	}
}
