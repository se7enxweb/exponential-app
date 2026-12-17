// SPDX-License-Identifier: GPL-2.0-or-later
// Small pieces every window uses: the backend, the brand accent on the system's colors, links and notifications.
#ifndef EXP_UI_H
#define EXP_UI_H

#include <string>

#include <InterfaceDefs.h>
#include <Invoker.h>
#include <String.h>
#include <View.h>

class Backend;

Backend& TheBackend();

// The brand accent made readable on the given system color (spec 11: system colors, brand as accent).
rgb_color Accent(rgb_color background);
// The system's document text size, scaled by the app's text size preference (85-200 %).
float ScaledSize(float size);

// Opens a URL: https in WebPositive (the preferred browser), "route:/..." in the app.
void OpenExternal(const char* url);
void Notify(const char* title, const char* text, bool error = false);
BString FormatBytes(int64 bytes);
BString FormatDate(const std::string& isoDate);

// A link: focusable, Enter or a click opens it, drawn in the accent color and underlined.
class LinkView : public BView, public BInvoker {
public:
							LinkView(const char* name, const char* label, const char* url,
								bool primary = false);

	virtual	void			Draw(BRect updateRect);
	virtual	void			MouseDown(BPoint where);
	virtual	void			MouseMoved(BPoint where, uint32 transit, const BMessage* drag);
	virtual	void			KeyDown(const char* bytes, int32 numBytes);
	virtual	void			MakeFocus(bool focus = true);
	virtual	BSize			MinSize();
	virtual	BSize			MaxSize();
	virtual	BSize			PreferredSize();
	virtual	void			AttachedToWindow();

			void			SetUrl(const char* url) { fUrl = url; }
			const BString&	Url() const { return fUrl; }

private:
			void			Open();

			BString			fLabel;
			BString			fUrl;
			bool			fPrimary;
};

#endif
