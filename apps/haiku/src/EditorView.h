// SPDX-License-Identifier: GPL-2.0-or-later
// Editor mode: E1 My drafts, E2 Create, E3 Edit (the Core editors of spec 9 as native controls; every other
// datatype is shown read-only with "Edit on the website"), E4 image upload. E5-E7 open on the website.
#ifndef EXP_EDITORVIEW_H
#define EXP_EDITORVIEW_H

#include <string>
#include <vector>

#include <Button.h>
#include <CheckBox.h>
#include <FilePanel.h>
#include <GroupView.h>
#include <ListView.h>
#include <MenuField.h>
#include <MessageRunner.h>
#include <PopUpMenu.h>
#include <StringView.h>
#include <TextControl.h>
#include <TextView.h>
#include <View.h>

#include "Backend.h"
#include "FieldCodec.h"

struct FormField {
	std::string identifier;
	std::string name;
	std::string datatype;
	bool required = false;
	std::string value;		// the stored value (read-only fields)
	expapp::EditorKind kind = expapp::EditorKind::Website;
	BTextControl* line = NULL;
	BTextControl* label = NULL;	// ezurl: the link text
	BTextView* text = NULL;
	BCheckBox* check = NULL;
	BStringView* error = NULL;
};

class EditorView : public BView {
public:
							EditorView(const char* name);
	virtual					~EditorView();
	virtual	void			AttachedToWindow();
	virtual	void			MessageReceived(BMessage* message);

			void			ShowDrafts();
			void			EditContent(int64 contentId, const std::string& language);
			void			CreateBelow(int64 parentLocationId);
			void			UploadMedia(int64 parentLocationId);
			bool			IsEditing() const { return fEditing; }
			void			Save(bool publish);

private:
			void			ClearForm();
			void			BuildForm(const expapp::Json& fields, bool fromClass);
			expapp::Json	FormState();
			void			RestoreForm(const expapp::Json& form);
			bool			CollectValues(std::vector<std::pair<std::string, std::string>>& values);
			void			SetStatus(const char* text, bool error = false);
			void			Autosave();
			void			Discard();
			void			SendPending();

			BListView*		fDrafts;
			BGroupView*		fForm;
			BStringView*	fHeading;
			BStringView*	fStatus;
			BButton*		fSave;
			BButton*		fPublish;
			BButton*		fDiscard;
			BButton*		fWebsite;
			BPopUpMenu*		fClassMenu;
			BMenuField*		fClassField;
			BMessageRunner*	fAutosave;
			BFilePanel*		fFilePanel;
			std::vector<FormField> fFields;
			DraftRef		fDraft;
			int64			fCurrentVersion;
			int64			fUploadParent;
			std::string		fRemoteId;
			bool			fEditing;
			bool			fBusy;
			int32			fGeneration;
};

#endif
