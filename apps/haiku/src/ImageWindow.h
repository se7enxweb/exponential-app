// SPDX-License-Identifier: GPL-2.0-or-later
// The images of one content item (R3 gallery): previous/next with the buttons or the arrow keys, fit or actual
// size, the alternative text under the picture.
#ifndef EXP_IMAGEWINDOW_H
#define EXP_IMAGEWINDOW_H

#include <string>
#include <vector>

#include <Button.h>
#include <StringView.h>
#include <Window.h>

#include "RichText.h"

class ImageView;

class ImageWindow : public BWindow {
public:
							ImageWindow(const std::string& siteId, const std::vector<expapp::ImageRef>& images,
								int32 index);
	virtual	void			MessageReceived(BMessage* message);
	virtual	void			DispatchMessage(BMessage* message, BHandler* handler);

private:
			void			ShowImage(int32 index);

			std::string		fSiteId;
			std::vector<expapp::ImageRef> fImages;
			int32			fIndex;
			int32			fGeneration;
			bool			fActualSize;
			ImageView*		fView;
			BStringView*	fCaption;
			BStringView*	fPosition;
			BButton*		fPrevious;
			BButton*		fNext;
			BButton*		fZoom;
};

#endif
