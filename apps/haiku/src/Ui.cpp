// SPDX-License-Identifier: GPL-2.0-or-later
#include "Ui.h"

#include <math.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#include <Application.h>
#include <Catalog.h>
#include <Cursor.h>
#include <DateFormat.h>
#include <LayoutUtils.h>
#include <Notification.h>
#include <Roster.h>
#include <Url.h>
#include <Window.h>

#include "AppModel.h"
#include "Backend.h"
#include "Brand.h"
#include "Defs.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "Ui"

rgb_color
Accent(rgb_color background)
{
	expapp::Rgb base{background.red, background.green, background.blue};
	expapp::Rgb accent = expapp::AccentFor(TheBackend().Config().primary, base, TheBackend().HighContrast());
	return make_color(accent.r, accent.g, accent.b);
}

float
ScaledSize(float size)
{
	return size * TheBackend().TextScale() / 100.0f;
}

void
OpenExternal(const char* url)
{
	if (url == NULL || url[0] == '\0')
		return;
	if (strncmp(url, "route:", 6) == 0) {
		BMessage message(kMsgOpenRoute);
		message.AddString("route", url + 6);
		be_app->PostMessage(&message);
		return;
	}
	if (strncmp(url, "https://", 8) == 0 || strncmp(url, "http://", 7) == 0) {
		const char* argv[] = {url, NULL};
		status_t status = be_roster->Launch("application/x-vnd.Haiku-WebPositive", 1, argv);
		if (status == B_OK || status == B_ALREADY_RUNNING)
			return;
	}
	BUrl(url).OpenWithPreferredApplication(true);
}

void
Notify(const char* title, const char* text, bool error)
{
	BNotification notification(error ? B_ERROR_NOTIFICATION : B_INFORMATION_NOTIFICATION);
	notification.SetGroup(TheBackend().Config().name.c_str());
	notification.SetTitle(title);
	notification.SetContent(text);
	notification.Send();
}

BString
FormatBytes(int64 bytes)
{
	return BString(expapp::FormatBytes(bytes).c_str());
}

BString
FormatDate(const std::string& isoDate)
{
	// "2018-08-13T04:20:40-07:00" in the user's date format.
	int year, month, day;
	if (sscanf(isoDate.c_str(), "%4d-%2d-%2d", &year, &month, &day) != 3)
		return BString(isoDate.c_str());
	struct tm when = {};
	when.tm_year = year - 1900;
	when.tm_mon = month - 1;
	when.tm_mday = day;
	when.tm_hour = 12;
	time_t stamp = mktime(&when);
	BString out;
	BDateFormat format;
	if (format.Format(out, stamp, B_MEDIUM_DATE_FORMAT) != B_OK)
		out.SetToFormat("%04d-%02d-%02d", year, month, day);
	return out;
}

// #pragma mark - LinkView

LinkView::LinkView(const char* name, const char* label, const char* url, bool primary)
	:
	BView(name, B_WILL_DRAW | B_NAVIGABLE | B_FULL_UPDATE_ON_RESIZE),
	fLabel(label),
	fUrl(url),
	fPrimary(primary)
{
	if (fPrimary) {
		BFont font(be_bold_font);
		font.SetSize(ScaledSize(be_plain_font->Size()) * 1.15f);
		SetFont(&font);
	} else {
		BFont font(be_plain_font);
		font.SetSize(ScaledSize(be_plain_font->Size()));
		SetFont(&font);
	}
}

void
LinkView::AttachedToWindow()
{
	BView::AttachedToWindow();
	AdoptParentColors();
}

BSize
LinkView::MinSize()
{
	return BLayoutUtils::ComposeSize(ExplicitMinSize(), PreferredSize());
}

BSize
LinkView::MaxSize()
{
	return BLayoutUtils::ComposeSize(ExplicitMaxSize(), PreferredSize());
}

BSize
LinkView::PreferredSize()
{
	font_height height;
	GetFontHeight(&height);
	// 48 px is the touch target minimum of the tokens; a link row is at least that tall at 200 %.
	float rowHeight = ceilf(height.ascent + height.descent + height.leading) + 8;
	return BSize(StringWidth(fLabel.String()) + 8, rowHeight);
}

void
LinkView::Draw(BRect updateRect)
{
	BRect bounds = Bounds();
	rgb_color background = ViewColor();
	SetLowColor(background);
	FillRect(bounds, B_SOLID_LOW);
	font_height height;
	GetFontHeight(&height);
	float baseline = floorf((bounds.Height() + height.ascent - height.descent) / 2);
	rgb_color color = Accent(background);
	SetHighColor(color);
	DrawString(fLabel.String(), BPoint(4, baseline));
	float width = StringWidth(fLabel.String());
	StrokeLine(BPoint(4, baseline + 2), BPoint(4 + width, baseline + 2));
	if (IsFocus() && Window() != NULL && Window()->IsActive()) {
		SetHighColor(ui_color(B_KEYBOARD_NAVIGATION_COLOR));
		StrokeRect(bounds);
	}
}

void
LinkView::Open()
{
	if (Message() != NULL) {
		Invoke();
		return;
	}
	OpenExternal(fUrl.String());
}

void
LinkView::MouseDown(BPoint where)
{
	Open();
}

void
LinkView::MouseMoved(BPoint where, uint32 transit, const BMessage* drag)
{
	if (transit == B_ENTERED_VIEW) {
		BCursor cursor(B_CURSOR_ID_FOLLOW_LINK);
		SetViewCursor(&cursor);
	} else if (transit == B_EXITED_VIEW) {
		BCursor cursor(B_CURSOR_ID_SYSTEM_DEFAULT);
		SetViewCursor(&cursor);
	}
}

void
LinkView::KeyDown(const char* bytes, int32 numBytes)
{
	if (numBytes == 1 && (bytes[0] == B_ENTER || bytes[0] == B_SPACE)) {
		Open();
		return;
	}
	BView::KeyDown(bytes, numBytes);
}

void
LinkView::MakeFocus(bool focus)
{
	BView::MakeFocus(focus);
	Invalidate();
}
