// SPDX-License-Identifier: GPL-2.0-or-later
// S2 About, built from the core's About model (the one the required test checks): program, version, the
// Documentation section led by doc.exponential.earth, Try it online, copyright, license (full text in the app),
// credits, support, extending, build your own, links.
#ifndef EXP_ABOUTWINDOW_H
#define EXP_ABOUTWINDOW_H

#include <String.h>
#include <Window.h>

class AboutWindow : public BWindow {
public:
							AboutWindow();
	virtual	void			MessageReceived(BMessage* message);

private:
			BString			fVersionText;
};

#endif
