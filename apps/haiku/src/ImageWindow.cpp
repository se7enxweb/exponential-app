// SPDX-License-Identifier: GPL-2.0-or-later
#include "ImageWindow.h"

#include <Bitmap.h>
#include <Catalog.h>
#include <DataIO.h>
#include <LayoutBuilder.h>
#include <Messenger.h>
#include <ScrollView.h>
#include <TranslationUtils.h>

#include "Backend.h"
#include "ContentView.h"
#include "Defs.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "ImageWindow"

namespace {

enum {
	kMsgPrevious = 'iPrv',
	kMsgNext = 'iNxt',
	kMsgZoom = 'iZom',
	kMsgImage = 'iImg'
};

} // namespace

ImageWindow::ImageWindow(const std::string& siteId, const std::vector<expapp::ImageRef>& images, int32 index)
	:
	BWindow(BRect(120, 120, 920, 760), B_TRANSLATE("Images"), B_DOCUMENT_WINDOW,
		B_AUTO_UPDATE_SIZE_LIMITS | B_CLOSE_ON_ESCAPE),
	fSiteId(siteId),
	fImages(images),
	fIndex(0),
	fGeneration(0),
	fActualSize(false)
{
	fView = new ImageView("image");
	fView->SetMaxHeight(4000);
	fCaption = new BStringView("caption", "");
	fPosition = new BStringView("position", "");
	fPrevious = new BButton("previous", B_TRANSLATE("Previous"), new BMessage(kMsgPrevious));
	fNext = new BButton("next", B_TRANSLATE("Next"), new BMessage(kMsgNext));
	fZoom = new BButton("zoom", B_TRANSLATE("Actual size"), new BMessage(kMsgZoom));
	BScrollView* scroll = new BScrollView("scroll", fView, 0, true, true, B_NO_BORDER);

	BLayoutBuilder::Group<>(this, B_VERTICAL, 0)
		.Add(scroll, 10)
		.AddGroup(B_HORIZONTAL)
			.SetInsets(B_USE_WINDOW_SPACING)
			.Add(fPrevious)
			.Add(fNext)
			.Add(fPosition)
			.Add(fCaption, 10)
			.Add(fZoom)
		.End()
	.End();
	ShowImage(index);
}

void
ImageWindow::ShowImage(int32 index)
{
	if (fImages.empty())
		return;
	if (index < 0)
		index = (int32)fImages.size() - 1;
	if (index >= (int32)fImages.size())
		index = 0;
	fIndex = index;
	const expapp::ImageRef& image = fImages[(size_t)index];
	fCaption->SetText(image.alt.c_str());
	BString position;
	position << (index + 1);
	fPosition->SetText(Format(Format(B_TRANSLATE("Image {index} of {count}"), "index", position).String(), "count",
		BString() << (int32)fImages.size()).String());
	fPrevious->SetEnabled(fImages.size() > 1);
	fNext->SetEnabled(fImages.size() > 1);
	fView->SetBitmap(NULL, NULL);

	int32 generation = ++fGeneration;
	BMessenger target(this);
	std::string siteId = fSiteId;
	// The original for the gallery: zoom needs the full resolution.
	std::string url = image.original.empty() ? image.url : image.original;
	std::string alt = image.alt;
	Async("image", [=]() {
		std::string bytes = TheBackend().ImageBytes(siteId, url);
		BMessage reply(kMsgImage);
		reply.AddInt32("generation", generation);
		if (!bytes.empty()) {
			BMemoryIO io(bytes.data(), bytes.size());
			BBitmap* bitmap = BTranslationUtils::GetBitmap(&io);
			if (bitmap != NULL)
				reply.AddPointer("bitmap", bitmap);
		}
		reply.AddString("alt", alt.c_str());
		if (target.SendMessage(&reply) != B_OK) {
			void* pointer = NULL;
			if (reply.FindPointer("bitmap", &pointer) == B_OK)
				delete static_cast<BBitmap*>(pointer);
		}
	});
}

void
ImageWindow::DispatchMessage(BMessage* message, BHandler* handler)
{
	if (message->what == B_KEY_DOWN) {
		const char* bytes = NULL;
		if (message->FindString("bytes", &bytes) == B_OK && bytes != NULL) {
			if (bytes[0] == B_LEFT_ARROW) {
				ShowImage(fIndex - 1);
				return;
			}
			if (bytes[0] == B_RIGHT_ARROW) {
				ShowImage(fIndex + 1);
				return;
			}
		}
	}
	BWindow::DispatchMessage(message, handler);
}

void
ImageWindow::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgPrevious:
			ShowImage(fIndex - 1);
			break;
		case kMsgNext:
			ShowImage(fIndex + 1);
			break;
		case kMsgZoom:
			fActualSize = !fActualSize;
			fView->SetZoom(fActualSize);
			fZoom->SetLabel(fActualSize ? B_TRANSLATE("Fit to window") : B_TRANSLATE("Actual size"));
			break;
		case kMsgImage: {
			void* pointer = NULL;
			message->FindPointer("bitmap", &pointer);
			BBitmap* bitmap = static_cast<BBitmap*>(pointer);
			if (message->GetInt32("generation", 0) != fGeneration) {
				delete bitmap;
				break;
			}
			if (bitmap == NULL) {
				fCaption->SetText(B_TRANSLATE("The image could not be loaded."));
				break;
			}
			fView->SetBitmap(bitmap, message->GetString("alt", ""));
			break;
		}
		default:
			BWindow::MessageReceived(message);
	}
}
