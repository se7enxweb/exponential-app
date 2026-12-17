// SPDX-License-Identifier: GPL-2.0-or-later
// R1 and R3: a content item read natively. The blocks of the core's rich text model become one stylable BTextView
// (headings, lists, quotes, code, tables, links); images are a hero image above it and a gallery window, and each
// image of the text is a link into that gallery. No web view.
#ifndef EXP_CONTENTVIEW_H
#define EXP_CONTENTVIEW_H

#include <string>
#include <vector>

#include <Bitmap.h>
#include <Button.h>
#include <StringView.h>
#include <TextView.h>
#include <View.h>

#include "RichText.h"

struct ChildRow {
	std::string name;
	std::string className;
	int64 locationId = 0;
	bool hidden = false;
	bool container = false;
};

class ImageView : public BView {
public:
							ImageView(const char* name);
	virtual					~ImageView();
	virtual	void			Draw(BRect updateRect);
	virtual	void			MouseDown(BPoint where);
	virtual	BSize			MinSize();
	virtual	BSize			MaxSize();
	virtual	BSize			PreferredSize();
			void			SetBitmap(BBitmap* bitmap, const char* alt);
			void			SetMaxHeight(float height) { fMaxHeight = height; }
			void			SetIndex(int32 index) { fIndex = index; }
			void			SetZoom(bool actualSize);

private:
			BBitmap*		fBitmap;
			float			fMaxHeight;
			int32			fIndex;
			bool			fActualSize;
};

class ContentTextView : public BTextView {
public:
							ContentTextView(const char* name);
	virtual	void			MouseDown(BPoint where);
	virtual	void			MouseUp(BPoint where);
	virtual	void			MouseMoved(BPoint where, uint32 transit, const BMessage* drag);

			struct LinkRange {
				int32 start;
				int32 end;
				std::string url;
			};
			void			SetLinks(const std::vector<LinkRange>& links) { fLinks = links; }

private:
			const LinkRange* LinkAt(BPoint where);

			std::vector<LinkRange> fLinks;
			BPoint			fDownAt;
			bool			fOverLink;
};

class ContentView : public BView {
public:
							ContentView(const char* name);

			void			ShowContent(const expapp::ContentDoc& doc, bool bookmarked, bool pinned,
								bool canEdit);
			void			SetChildren(const std::vector<ChildRow>& children, bool more, bool append);
			void			ShowMessage(const char* title, const char* text);
			void			SetHero(BBitmap* bitmap, const char* alt);
			void			SetBookmarked(bool bookmarked);
			void			SetPinned(bool pinned);
			void			ApplyTextScale();

			const expapp::ContentDoc& Doc() const { return fDoc; }
			int64			LoadedChildren() const { return (int64)fChildren.size(); }

private:
			void			Render();

			expapp::ContentDoc fDoc;
			std::vector<ChildRow> fChildren;
			bool			fMore;
			bool			fHasDoc;
			BStringView*	fTitle;
			BStringView*	fMeta;
			BButton*		fBookmark;
			BButton*		fOffline;
			BButton*		fCopy;
			BButton*		fBrowser;
			BButton*		fEdit;
			BButton*		fImages;
			ImageView*		fHero;
			ContentTextView* fText;
			BString			fMessageTitle;
			BString			fMessageText;
};

#endif
