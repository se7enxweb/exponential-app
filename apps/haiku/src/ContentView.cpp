// SPDX-License-Identifier: GPL-2.0-or-later
#include "ContentView.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>

#include <Catalog.h>
#include <ControlLook.h>
#include <Cursor.h>
#include <LayoutBuilder.h>
#include <LayoutUtils.h>
#include <ScrollView.h>
#include <Window.h>

#include "Backend.h"
#include "Defs.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "ContentView"

// #pragma mark - ImageView

ImageView::ImageView(const char* name)
	:
	BView(name, B_WILL_DRAW | B_FULL_UPDATE_ON_RESIZE),
	fBitmap(NULL),
	fMaxHeight(260),
	fIndex(0),
	fActualSize(false)
{
	SetViewUIColor(B_DOCUMENT_BACKGROUND_COLOR);
}

ImageView::~ImageView()
{
	delete fBitmap;
}

void
ImageView::SetBitmap(BBitmap* bitmap, const char* alt)
{
	delete fBitmap;
	fBitmap = bitmap;
	// The alternative text of the image is what a reader without the picture gets (spec 12).
	SetToolTip(alt != NULL && alt[0] != '\0' ? alt : NULL);
	InvalidateLayout();
	Invalidate();
}

void
ImageView::SetZoom(bool actualSize)
{
	fActualSize = actualSize;
	InvalidateLayout();
	Invalidate();
}

BSize
ImageView::MinSize()
{
	return BLayoutUtils::ComposeSize(ExplicitMinSize(), BSize(0, fBitmap != NULL ? 60 : 0));
}

BSize
ImageView::MaxSize()
{
	if (fBitmap == NULL)
		return BLayoutUtils::ComposeSize(ExplicitMaxSize(), BSize(B_SIZE_UNLIMITED, 0));
	if (fActualSize)
		return BLayoutUtils::ComposeSize(ExplicitMaxSize(), BSize(B_SIZE_UNLIMITED, B_SIZE_UNLIMITED));
	return BLayoutUtils::ComposeSize(ExplicitMaxSize(), BSize(B_SIZE_UNLIMITED, fMaxHeight));
}

BSize
ImageView::PreferredSize()
{
	if (fBitmap == NULL)
		return BSize(0, 0);
	BRect bounds = fBitmap->Bounds();
	if (fActualSize)
		return BSize(bounds.Width(), bounds.Height());
	return BSize(bounds.Width(), std::min(fMaxHeight, bounds.Height()));
}

void
ImageView::Draw(BRect updateRect)
{
	BRect bounds = Bounds();
	SetLowColor(ViewColor());
	FillRect(bounds, B_SOLID_LOW);
	if (fBitmap == NULL)
		return;
	BRect source = fBitmap->Bounds();
	float scale = fActualSize ? 1.0f : std::min(bounds.Width() / (source.Width() + 1),
		bounds.Height() / (source.Height() + 1));
	if (!fActualSize && scale > 1.0f && bounds.Height() <= fMaxHeight)
		scale = std::min(scale, 1.0f);
	float width = (source.Width() + 1) * scale;
	float height = (source.Height() + 1) * scale;
	BRect target(0, 0, width - 1, height - 1);
	target.OffsetTo(floorf((bounds.Width() - width) / 2), floorf((bounds.Height() - height) / 2));
	SetDrawingMode(B_OP_ALPHA);
	DrawBitmap(fBitmap, source, target, B_FILTER_BITMAP_BILINEAR);
	SetDrawingMode(B_OP_COPY);
}

void
ImageView::MouseDown(BPoint where)
{
	if (fBitmap == NULL || Window() == NULL)
		return;
	BMessage message(kMsgShowImages);
	message.AddInt32("index", fIndex);
	Window()->PostMessage(&message);
}

// #pragma mark - ContentTextView

ContentTextView::ContentTextView(const char* name)
	:
	BTextView(name),
	fOverLink(false)
{
	MakeEditable(false);
	MakeSelectable(true);
	SetStylable(true);
	SetWordWrap(true);
	SetViewUIColor(B_DOCUMENT_BACKGROUND_COLOR);
}

const ContentTextView::LinkRange*
ContentTextView::LinkAt(BPoint where)
{
	int32 offset = OffsetAt(where);
	// OffsetAt answers the nearest character; only a point on the text itself counts.
	BPoint at = PointAt(offset);
	if (fabsf(at.y - where.y) > LineHeight(LineAt(offset)) * 1.5f)
		return NULL;
	for (const LinkRange& link : fLinks)
		if (offset >= link.start && offset < link.end)
			return &link;
	return NULL;
}

void
ContentTextView::MouseDown(BPoint where)
{
	fDownAt = where;
	BTextView::MouseDown(where);
}

void
ContentTextView::MouseUp(BPoint where)
{
	BTextView::MouseUp(where);
	int32 start, end;
	GetSelection(&start, &end);
	if (start != end || fabsf(where.x - fDownAt.x) > 3 || fabsf(where.y - fDownAt.y) > 3)
		return;
	const LinkRange* link = LinkAt(where);
	if (link == NULL || Window() == NULL)
		return;
	if (link->url.compare(0, 6, "image:") == 0) {
		BMessage message(kMsgShowImages);
		message.AddInt32("index", atoi(link->url.c_str() + 6));
		Window()->PostMessage(&message);
		return;
	}
	BMessage message(kMsgOpenUrl);
	message.AddString("url", link->url.c_str());
	Window()->PostMessage(&message);
}

void
ContentTextView::MouseMoved(BPoint where, uint32 transit, const BMessage* drag)
{
	bool over = transit != B_EXITED_VIEW && LinkAt(where) != NULL;
	if (over != fOverLink) {
		fOverLink = over;
		BCursor cursor(over ? B_CURSOR_ID_FOLLOW_LINK : B_CURSOR_ID_I_BEAM);
		SetViewCursor(&cursor);
	}
	if (!over)
		BTextView::MouseMoved(where, transit, drag);
}

// #pragma mark - ContentView

namespace {

bool
IsDark(rgb_color color)
{
	return color.red * 299 + color.green * 587 + color.blue * 114 < 128000;
}

struct RunBuilder {
	std::string text;
	std::vector<text_run> runs;
	std::vector<ContentTextView::LinkRange> links;

	void Add(const std::string& piece, const BFont& font, rgb_color color, const std::string& link = std::string())
	{
		if (piece.empty())
			return;
		text_run run;
		run.offset = (int32)text.size();
		run.font = font;
		run.color = color;
		runs.push_back(run);
		if (!link.empty())
			links.push_back({(int32)text.size(), (int32)(text.size() + piece.size()), link});
		text += piece;
	}
};

BFont
FontFor(uint32 style, float size)
{
	BFont font((style & expapp::kCode) != 0 ? be_fixed_font : be_plain_font);
	font.SetSize(size);
	uint16 face = 0;
	if ((style & expapp::kBold) != 0)
		face |= B_BOLD_FACE;
	if ((style & expapp::kItalic) != 0)
		face |= B_ITALIC_FACE;
	if ((style & expapp::kUnderline) != 0)
		face |= B_UNDERSCORE_FACE;
	if ((style & expapp::kStrike) != 0)
		face |= B_STRIKEOUT_FACE;
	if (face != 0)
		font.SetFace(face);
	return font;
}

} // namespace

ContentView::ContentView(const char* name)
	:
	BView(name, 0),
	fMore(false),
	fHasDoc(false)
{
	SetViewUIColor(B_PANEL_BACKGROUND_COLOR);
	fTitle = new BStringView("title", "");
	fMeta = new BStringView("meta", "");
	fBookmark = new BButton("bookmark", B_TRANSLATE("Bookmark"), new BMessage(kMsgBookmark));
	fOffline = new BButton("offline", B_TRANSLATE("Save offline"), new BMessage(kMsgSaveOffline));
	fCopy = new BButton("copy", B_TRANSLATE("Copy link"), new BMessage(kMsgCopyLink));
	fBrowser = new BButton("browser", B_TRANSLATE("Open in browser"), new BMessage(kMsgOpenInBrowser));
	fEdit = new BButton("edit", B_TRANSLATE("Edit"), new BMessage(kMsgEdit));
	BMessage* images = new BMessage(kMsgShowImages);
	images->AddInt32("index", 0);
	fImages = new BButton("images", B_TRANSLATE("Images"), images);
	fHero = new ImageView("hero");
	fText = new ContentTextView("text");
	fText->SetInsets(be_control_look->DefaultItemSpacing(), be_control_look->DefaultItemSpacing(),
		be_control_look->DefaultItemSpacing(), be_control_look->DefaultItemSpacing());
	BScrollView* scroll = new BScrollView("scroll", fText, 0, false, true, B_NO_BORDER);

	BLayoutBuilder::Group<>(this, B_VERTICAL, 0)
		.AddGroup(B_VERTICAL, B_USE_HALF_ITEM_SPACING)
			.SetInsets(B_USE_WINDOW_SPACING, B_USE_WINDOW_SPACING, B_USE_WINDOW_SPACING, B_USE_HALF_ITEM_SPACING)
			.Add(fTitle)
			.Add(fMeta)
			.AddGroup(B_HORIZONTAL, B_USE_HALF_ITEM_SPACING)
				.Add(fBookmark)
				.Add(fOffline)
				.Add(fCopy)
				.Add(fBrowser)
				.Add(fEdit)
				.Add(fImages)
				.AddGlue()
			.End()
		.End()
		.Add(fHero)
		.Add(scroll, 10)
	.End();
	ApplyTextScale();
	ShowMessage("", "");
}

void
ContentView::ApplyTextScale()
{
	BFont title(be_bold_font);
	title.SetSize(ScaledSize(be_plain_font->Size()) * 1.8f);
	fTitle->SetFont(&title);
	BFont meta(be_plain_font);
	meta.SetSize(ScaledSize(be_plain_font->Size()));
	fMeta->SetFont(&meta);
	if (fHasDoc)
		Render();
}

void
ContentView::ShowMessage(const char* title, const char* text)
{
	fHasDoc = false;
	fMessageTitle = title;
	fMessageText = text;
	fTitle->SetText(title);
	fMeta->SetText("");
	for (BButton* button : {fBookmark, fOffline, fCopy, fBrowser, fEdit, fImages})
		button->Hide();
	if (!fHero->IsHidden())
		fHero->Hide();
	fHero->SetBitmap(NULL, NULL);
	fText->SetText(text);
	fText->SetLinks({});
}

void
ContentView::ShowContent(const expapp::ContentDoc& doc, bool bookmarked, bool pinned, bool canEdit)
{
	bool wasShowing = fHasDoc;
	fDoc = doc;
	fHasDoc = true;
	fChildren.clear();
	fMore = false;
	fTitle->SetText(doc.title.c_str());
	BString meta(doc.className.c_str());
	if (!doc.published.empty()) {
		meta << "  \xC2\xB7  " << Format(B_TRANSLATE("Published {date}"), "date", FormatDate(doc.published));
	}
	if (doc.languages.size() > 1) {
		meta << "  \xC2\xB7  ";
		for (size_t i = 0; i < doc.languages.size(); i++)
			meta << (i > 0 ? ", " : "") << doc.languages[i].c_str();
	}
	fMeta->SetText(meta.String());
	if (!wasShowing) {
		for (BButton* button : {fBookmark, fOffline, fCopy, fBrowser})
			button->Show();
	}
	SetBookmarked(bookmarked);
	SetPinned(pinned);
	bool canShare = TheBackend().Config().share && !doc.url.empty();
	if (canShare == fCopy->IsHidden())
		canShare ? fCopy->Show() : fCopy->Hide();
	if (TheBackend().Config().bookmarks == fBookmark->IsHidden())
		TheBackend().Config().bookmarks ? fBookmark->Show() : fBookmark->Hide();
	if (TheBackend().Config().offline == fOffline->IsHidden())
		TheBackend().Config().offline ? fOffline->Show() : fOffline->Hide();
	if (canEdit == fEdit->IsHidden())
		canEdit ? fEdit->Show() : fEdit->Hide();
	bool images = !doc.images.empty();
	if (images) {
		BString label;
		label.SetToFormat("%s (%d)", B_TRANSLATE("Images"), (int)doc.images.size());
		fImages->SetLabel(label.String());
	}
	if (images == fImages->IsHidden())
		images ? fImages->Show() : fImages->Hide();
	fHero->SetBitmap(NULL, NULL);
	if (!fHero->IsHidden())
		fHero->Hide();
	Render();
	fText->ScrollToOffset(0);
}

void
ContentView::SetHero(BBitmap* bitmap, const char* alt)
{
	fHero->SetIndex(0);
	fHero->SetBitmap(bitmap, alt);
	if (bitmap != NULL && fHero->IsHidden())
		fHero->Show();
}

void
ContentView::SetBookmarked(bool bookmarked)
{
	fBookmark->SetLabel(bookmarked ? B_TRANSLATE("Remove bookmark") : B_TRANSLATE("Bookmark"));
}

void
ContentView::SetPinned(bool pinned)
{
	fOffline->SetLabel(pinned ? B_TRANSLATE("Remove from offline") : B_TRANSLATE("Save offline"));
}

void
ContentView::SetChildren(const std::vector<ChildRow>& children, bool more, bool append)
{
	if (!append)
		fChildren.clear();
	fChildren.insert(fChildren.end(), children.begin(), children.end());
	fMore = more;
	if (fHasDoc) {
		float scrollY = fText->Bounds().top;
		Render();
		if (append)
			fText->ScrollTo(0, scrollY);
	}
}

void
ContentView::Render()
{
	rgb_color background = ui_color(B_DOCUMENT_BACKGROUND_COLOR);
	rgb_color text = ui_color(B_DOCUMENT_TEXT_COLOR);
	rgb_color secondary = tint_color(text, IsDark(background) ? B_DARKEN_2_TINT : B_LIGHTEN_1_TINT);
	if (TheBackend().HighContrast())
		secondary = text;
	rgb_color link = Accent(background);
	float size = ScaledSize(be_plain_font->Size()) * 1.1f;

	RunBuilder out;
	auto paragraphBreak = [&]() {
		if (!out.text.empty())
			out.Add("\n", FontFor(0, size), text);
	};

	int32 imageIndex = 0;
	for (const expapp::Block& block : fDoc.blocks) {
		switch (block.kind) {
			case expapp::Block::Heading: {
				paragraphBreak();
				float factor = block.level <= 1 ? 1.6f : block.level == 2 ? 1.4f : block.level == 3 ? 1.25f : 1.1f;
				for (const expapp::Run& run : block.runs)
					out.Add(run.text, FontFor(run.style | expapp::kBold, size * factor), run.link.empty() ? text : link,
						run.link);
				out.Add("\n", FontFor(0, size), text);
				continue;
			}
			case expapp::Block::ListItem: {
				std::string prefix(4 * (block.depth + 1), ' ');
				if (block.ordered)
					prefix += std::to_string(block.number) + ". ";
				else
					prefix += "\xE2\x80\xA2 ";
				out.Add(prefix, FontFor(0, size), secondary);
				break;
			}
			case expapp::Block::Quote:
				paragraphBreak();
				out.Add(std::string(2 * block.depth, ' ') + "\xE2\x94\x82 ", FontFor(0, size), link);
				break;
			case expapp::Block::Rule:
				paragraphBreak();
				out.Add("\xE2\x94\x80\xE2\x94\x80\xE2\x94\x80\xE2\x94\x80\xE2\x94\x80\xE2\x94\x80\xE2\x94\x80"
					"\xE2\x94\x80\xE2\x94\x80\xE2\x94\x80\n", FontFor(0, size), secondary);
				continue;
			case expapp::Block::Image: {
				int32 index = 0;
				for (size_t i = 0; i < fDoc.images.size(); i++) {
					if (fDoc.images[i].url == block.src || fDoc.images[i].original == block.src) {
						index = (int32)i;
						break;
					}
				}
				imageIndex++;
				paragraphBreak();
				BString label;
				if (block.alt.empty())
					label = Format(B_TRANSLATE("Image {index} of {count}"), "index", BString() << (index + 1));
				else
					label = Format(B_TRANSLATE("Image: {alt}"), "alt", block.alt.c_str());
				label = Format(label.String(), "count", BString() << (int32)fDoc.images.size());
				out.Add(std::string("\xF0\x9F\x96\xBC ") + label.String(), FontFor(expapp::kItalic, size), link,
					"image:" + std::to_string(index));
				out.Add("\n", FontFor(0, size), text);
				continue;
			}
			case expapp::Block::Field: {
				paragraphBreak();
				if (!block.label.empty())
					out.Add(block.label + ": ", FontFor(expapp::kBold, size), secondary);
				if (block.boolValue >= 0)
					out.Add(block.boolValue ? B_TRANSLATE("Yes") : B_TRANSLATE("No"), FontFor(0, size), text);
				break;
			}
			case expapp::Block::Paragraph:
			case expapp::Block::Pre:
			case expapp::Block::TableRow:
			case expapp::Block::Caption:
				if (block.kind != expapp::Block::TableRow || out.text.empty() || out.text.back() != '\n')
					paragraphBreak();
				break;
		}
		uint32 extra = block.kind == expapp::Block::Pre || block.kind == expapp::Block::TableRow ? expapp::kCode
			: block.kind == expapp::Block::Caption || block.kind == expapp::Block::Quote ? expapp::kItalic : 0;
		float runSize = block.kind == expapp::Block::Caption ? size * 0.9f : size;
		for (const expapp::Run& run : block.runs) {
			bool isLink = !run.link.empty();
			uint32 style = run.style | extra | (isLink ? expapp::kUnderline : 0);
			out.Add(run.text, FontFor(style, runSize), isLink ? link : (block.kind == expapp::Block::Caption
				|| block.kind == expapp::Block::Quote ? secondary : text), run.link);
		}
		out.Add("\n", FontFor(0, size), text);
	}

	if (!fChildren.empty()) {
		paragraphBreak();
		out.Add(B_TRANSLATE("In this section"), FontFor(expapp::kBold, size * 1.25f), text);
		out.Add("\n", FontFor(0, size), text);
		for (const ChildRow& child : fChildren) {
			out.Add(child.name, FontFor(expapp::kUnderline, size), link,
				"route:/location/" + std::to_string(child.locationId));
			std::string meta = "  " + child.className;
			if (child.hidden)
				meta += std::string("  (") + B_TRANSLATE("Hidden") + ")";
			out.Add(meta + "\n", FontFor(0, size * 0.9f), secondary);
		}
		if (fMore)
			out.Add(B_TRANSLATE("Show more"), FontFor(expapp::kUnderline, size), link, "more:");
	} else if (fDoc.blocks.empty()) {
		out.Add(B_TRANSLATE("Nothing published here yet."), FontFor(expapp::kItalic, size), secondary);
	}

	text_run_array* runs = BTextView::AllocRunArray((int32)out.runs.size());
	if (runs == NULL)
		return;
	runs->count = (int32)out.runs.size();
	for (size_t i = 0; i < out.runs.size(); i++)
		runs->runs[i] = out.runs[i];
	fText->SetText(out.text.c_str(), (int32)out.text.size(), runs);
	BTextView::FreeRunArray(runs);
	fText->SetLinks(out.links);
}
