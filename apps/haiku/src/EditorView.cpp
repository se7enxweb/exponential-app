// SPDX-License-Identifier: GPL-2.0-or-later
#include "EditorView.h"

#include <stdlib.h>
#include <time.h>

#include <set>

#include <Alert.h>
#include <Catalog.h>
#include <LayoutBuilder.h>
#include <MenuItem.h>
#include <Path.h>
#include <ScrollView.h>
#include <Window.h>

#include "Auth.h"
#include "Defs.h"
#include "Lists.h"
#include "Strings.h"
#include "Ui.h"

#undef B_TRANSLATION_CONTEXT
#define B_TRANSLATION_CONTEXT "EditorView"

using expapp::Json;

namespace {

enum {
	kMsgFormLoaded = 'fLod',
	kMsgClassesLoaded = 'cLod',
	kMsgClassFieldsLoaded = 'cFld',
	kMsgSaveDone = 'sDon',
	kMsgUploadDone = 'uDon',
	kMsgDraftInvoked = 'dInv',
	kMsgNewDraft = 'dNew',
	kMsgMediaButton = 'dMed',
	kMsgDiscardDone = 'dDis',
	kMsgPendingDone = 'pDon'
};

int
TimeZoneOffset()
{
	time_t now = time(NULL);
	struct tm local;
	localtime_r(&now, &local);
	return (int)local.tm_gmtoff;
}

// The result of a mutation: {"data":{"<field>":{"status","contentId","nodeId","version"}}}.
Json
MutationResult(const Answer& answer, const char* field)
{
	return Json::Parse(answer.body)["data"][field];
}

struct SaveOutcome {
	Answer answer;
	int64 contentId = 0;
	int64 version = 0;
	int64 nodeId = 0;
	std::string status;
};

// Sends the form to the site: creates the object, or a new draft, or updates the draft in place (gap G4: without
// DraftEditing every save makes a new version), then publishes when asked.
SaveOutcome
SaveToServer(DraftRef& draft, const std::vector<std::pair<std::string, std::string>>& values,
	const std::string& remoteId, int64 expectedVersion, bool publish, bool force)
{
	Backend& backend = TheBackend();
	SaveOutcome outcome;
	Json fields = expapp::FieldInputs(values);
	Json variables = Json::MakeObject();
	if (draft.contentId == 0) {
		variables.Set("parentId", Json::MakeNumber((double)draft.parentId));
		variables.Set("classIdentifier", Json::MakeString(draft.classIdentifier));
		variables.Set("fields", fields);
		if (!draft.language.empty())
			variables.Set("language", Json::MakeString(draft.language));
		variables.Set("remoteId", Json::MakeString(remoteId));
		variables.Set("publish", Json::MakeBool(false));
		outcome.answer = backend.GraphQL(draft.siteId, "CreateContent", variables);
		Json result = MutationResult(outcome.answer, "createContent");
		draft.contentId = result.Int("contentId", 0);
		draft.version = result.Int("version", 0);
	} else if (draft.version == 0) {
		variables.Set("id", Json::MakeNumber((double)draft.contentId));
		variables.Set("fields", fields);
		if (!draft.language.empty())
			variables.Set("language", Json::MakeString(draft.language));
		variables.Set("publish", Json::MakeBool(false));
		outcome.answer = backend.GraphQL(draft.siteId, "UpdateContent", variables);
		draft.version = MutationResult(outcome.answer, "updateContent").Int("version", 0);
	} else {
		variables.Set("id", Json::MakeNumber((double)draft.contentId));
		variables.Set("version", Json::MakeNumber((double)draft.version));
		variables.Set("fields", fields);
		if (!draft.language.empty())
			variables.Set("language", Json::MakeString(draft.language));
		outcome.answer = backend.GraphQL(draft.siteId, "UpdateDraft", variables);
		if (!outcome.answer.Ok() && outcome.answer.status != 0) {
			Json again = Json::MakeObject();
			again.Set("id", Json::MakeNumber((double)draft.contentId));
			again.Set("fields", fields);
			if (!draft.language.empty())
				again.Set("language", Json::MakeString(draft.language));
			again.Set("publish", Json::MakeBool(false));
			outcome.answer = backend.GraphQL(draft.siteId, "UpdateContent", again);
			int64 version = MutationResult(outcome.answer, "updateContent").Int("version", 0);
			if (version > 0)
				draft.version = version;
		}
	}
	outcome.contentId = draft.contentId;
	outcome.version = draft.version;
	outcome.status = "DRAFT";
	if (!outcome.answer.Ok() || !publish || draft.version == 0)
		return outcome;

	Json publishVariables = Json::MakeObject();
	publishVariables.Set("id", Json::MakeNumber((double)draft.contentId));
	publishVariables.Set("version", Json::MakeNumber((double)draft.version));
	if (expectedVersion > 0 && !force)
		publishVariables.Set("expectedVersion", Json::MakeNumber((double)expectedVersion));
	outcome.answer = backend.GraphQL(draft.siteId, "PublishDraft", publishVariables);
	Json result = MutationResult(outcome.answer, "publishDraft");
	outcome.status = result.Str("status", "DRAFT");
	outcome.nodeId = result.Int("nodeId", 0);
	return outcome;
}

} // namespace


EditorView::EditorView(const char* name)
	:
	BView(name, 0),
	fAutosave(NULL),
	fFilePanel(NULL),
	fCurrentVersion(0),
	fUploadParent(0),
	fEditing(false),
	fBusy(false),
	fGeneration(0)
{
	SetViewUIColor(B_PANEL_BACKGROUND_COLOR);
	fDrafts = new BListView("drafts");
	fDrafts->SetInvocationMessage(new BMessage(kMsgDraftInvoked));
	fHeading = new BStringView("heading", "");
	BFont heading(be_bold_font);
	heading.SetSize(ScaledSize(be_plain_font->Size()) * 1.4f);
	fHeading->SetFont(&heading);
	fStatus = new BStringView("status", "");
	fForm = new BGroupView(B_VERTICAL, B_USE_HALF_ITEM_SPACING);
	fForm->GroupLayout()->SetInsets(B_USE_DEFAULT_SPACING);
	BScrollView* formScroll = new BScrollView("formScroll", fForm, 0, false, true, B_NO_BORDER);
	fSave = new BButton("save", B_TRANSLATE("Save draft"), new BMessage(kMsgEditorSave));
	fPublish = new BButton("publish", B_TRANSLATE("Publish"), new BMessage(kMsgEditorPublish));
	fDiscard = new BButton("discard", B_TRANSLATE("Discard draft"), new BMessage(kMsgEditorDiscard));
	fWebsite = new BButton("website", B_TRANSLATE("Edit on the website"), new BMessage(kMsgEditOnWebsite));
	fClassMenu = new BPopUpMenu(B_TRANSLATE("Choose a type"));
	fClassField = new BMenuField("class", B_TRANSLATE("What do you want to create?"), fClassMenu);

	BLayoutBuilder::Group<>(this, B_HORIZONTAL, 0)
		.AddGroup(B_VERTICAL)
			.SetInsets(B_USE_WINDOW_SPACING)
			.Add(new BStringView("draftsLabel", B_TRANSLATE("My drafts")))
			.Add(new BScrollView("draftsScroll", fDrafts, 0, false, true), 10)
			.Add(new BButton("new", B_TRANSLATE("Create" B_UTF8_ELLIPSIS), new BMessage(kMsgNewDraft)))
			.Add(new BButton("media", B_TRANSLATE("Upload image" B_UTF8_ELLIPSIS), new BMessage(kMsgMediaButton)))
		.End()
		.AddGroup(B_VERTICAL, B_USE_HALF_ITEM_SPACING, 3)
			.SetInsets(B_USE_WINDOW_SPACING)
			.Add(fHeading)
			.Add(fClassField)
			.Add(formScroll, 10)
			.Add(fStatus)
			.AddGroup(B_HORIZONTAL)
				.Add(fSave)
				.Add(fPublish)
				.Add(fDiscard)
				.AddGlue()
				.Add(fWebsite)
			.End()
		.End()
	.End();
	ClearForm();
}

EditorView::~EditorView()
{
	delete fAutosave;
	delete fFilePanel;
}

void
EditorView::AttachedToWindow()
{
	BView::AttachedToWindow();
	fDrafts->SetTarget(this);
	for (BButton* button : {fSave, fPublish, fDiscard, fWebsite})
		button->SetTarget(this);
	for (const char* name : {"new", "media"}) {
		BButton* button = dynamic_cast<BButton*>(FindView(name));
		if (button != NULL)
			button->SetTarget(this);
	}
}

void
EditorView::SetStatus(const char* text, bool error)
{
	fStatus->SetText(text);
	fStatus->SetHighUIColor(error ? B_FAILURE_COLOR : B_PANEL_TEXT_COLOR);
}

void
EditorView::ClearForm()
{
	delete fAutosave;
	fAutosave = NULL;
	fGeneration++;
	fFields.clear();
	while (BView* child = fForm->ChildAt(0)) {
		child->RemoveSelf();
		delete child;
	}
	fEditing = false;
	fDraft = DraftRef();
	fCurrentVersion = 0;
	fRemoteId.clear();
	fHeading->SetText(B_TRANSLATE("My drafts"));
	for (BButton* button : {fSave, fPublish, fDiscard, fWebsite})
		button->SetEnabled(false);
	if (!fClassField->IsHidden())
		fClassField->Hide();
	SetStatus("");
}

void
EditorView::ShowDrafts()
{
	std::string siteId = TheBackend().CurrentSite().id;
	while (fDrafts->CountItems() > 0)
		delete fDrafts->RemoveItem((int32)0);
	for (const DraftRef& draft : TheBackend().Drafts(siteId)) {
		std::string detail = draft.classIdentifier;
		if (!draft.language.empty())
			detail += " \xC2\xB7 " + draft.language;
		if (draft.pendingSave)
			detail += std::string(" \xC2\xB7 ") + B_TRANSLATE("Waiting to be sent");
		else if (draft.contentId == 0)
			detail += std::string(" \xC2\xB7 ") + B_TRANSLATE("Not yet on the site");
		LocationItem* item = new LocationItem(draft.name.empty() ? B_TRANSLATE("(untitled)") : draft.name, detail,
			0, draft.contentId);
		item->SetKey(draft.key);
		fDrafts->AddItem(item);
	}
	if (!fEditing && fDrafts->CountItems() == 0)
		SetStatus(B_TRANSLATE("No drafts. Start with Create."));
	SendPending();
}

void
EditorView::SendPending()
{
	std::string siteId = TheBackend().CurrentSite().id;
	std::vector<DraftRef> pending;
	for (const DraftRef& draft : TheBackend().Drafts(siteId))
		if (draft.pendingSave)
			pending.push_back(draft);
	if (pending.empty())
		return;
	BMessenger target(this);
	// Offline saves are sent in order when the site answers again; publishing is never queued (spec 8).
	Async("pending saves", [=]() {
		for (DraftRef draft : pending) {
			Json form;
			if (!TheBackend().LoadDraftForm(draft.key, form))
				continue;
			std::vector<std::pair<std::string, std::string>> values;
			for (const Json& field : form["values"].Items())
				values.emplace_back(field.Str("identifier"), field.Str("value"));
			SaveOutcome outcome = SaveToServer(draft, values, form.Str("remoteId"), 0, false, false);
			if (outcome.answer.status == 0)
				break;
			if (outcome.answer.Ok()) {
				draft.pendingSave = false;
				form.Set("contentId", Json::MakeNumber((double)draft.contentId));
				form.Set("version", Json::MakeNumber((double)draft.version));
				TheBackend().SaveDraft(draft, form);
			}
		}
		target.SendMessage(kMsgPendingDone);
	});
}

void
EditorView::BuildForm(const Json& fields, bool fromClass)
{
	for (const Json& item : fields.Items()) {
		FormField field;
		field.identifier = item.Str("identifier");
		field.name = item.Str("name", field.identifier);
		field.datatype = item.Str("datatype");
		field.required = item.Flag("required", false);
		field.value = fromClass ? std::string() : item.Str("value");
		field.kind = expapp::EditorFor(field.datatype);
		if (field.kind == expapp::EditorKind::Hidden || field.identifier.empty())
			continue;
		BString label(field.name.c_str());
		if (field.required)
			label << " *";
		BStringView* caption = new BStringView(NULL, label.String());
		BFont bold(be_bold_font);
		caption->SetFont(&bold);
		fForm->AddChild(caption);

		expapp::FieldValue value = expapp::DecodeField(field.identifier, field.datatype, field.value,
			item.Flag("checked", false), TimeZoneOffset());
		BString hint;
		switch (field.kind) {
			case expapp::EditorKind::Switch:
				field.check = new BCheckBox(NULL, field.name.c_str(), NULL);
				field.check->SetValue(value.checked ? B_CONTROL_ON : B_CONTROL_OFF);
				fForm->AddChild(field.check);
				break;
			case expapp::EditorKind::Text: {
				field.text = new BTextView("text");
				field.text->SetText(value.text.c_str());
				field.text->SetWordWrap(true);
				BScrollView* scroll = new BScrollView(NULL, field.text, 0, false, true);
				scroll->SetExplicitMinSize(BSize(B_SIZE_UNSET, ScaledSize(be_plain_font->Size()) * 8));
				fForm->AddChild(scroll);
				break;
			}
			case expapp::EditorKind::Website: {
				std::string shown = value.text.size() > 300 ? value.text.substr(0, 300) + "\xE2\x80\xA6" : value.text;
				fForm->AddChild(new BStringView(NULL, shown.empty() ? "\xE2\x80\x94" : shown.c_str()));
				fForm->AddChild(new BStringView(NULL, B_TRANSLATE("This field can be edited on the website.")));
				break;
			}
			default:
				if (field.kind == expapp::EditorKind::Date)
					hint = "YYYY-MM-DD";
				else if (field.kind == expapp::EditorKind::DateTime)
					hint = "YYYY-MM-DD HH:MM";
				else if (field.kind == expapp::EditorKind::Time)
					hint = "HH:MM";
				else if (field.kind == expapp::EditorKind::RelationList)
					hint = B_TRANSLATE("Object ids, separated by commas");
				else if (field.kind == expapp::EditorKind::Selection)
					hint = B_TRANSLATE("Option names, separated by |");
				else if (field.kind == expapp::EditorKind::Keywords)
					hint = B_TRANSLATE("Keywords, separated by commas");
				field.line = new BTextControl(NULL, hint.String(), value.text.c_str(), NULL);
				fForm->AddChild(field.line);
				if (field.kind == expapp::EditorKind::Url) {
					field.label = new BTextControl(NULL, B_TRANSLATE("Link text"), value.label.c_str(), NULL);
					fForm->AddChild(field.label);
				}
				break;
		}
		field.error = new BStringView(NULL, "");
		field.error->SetHighUIColor(B_FAILURE_COLOR);
		field.error->Hide();
		fForm->AddChild(field.error);
		fFields.push_back(field);
	}
	fForm->AddChild(new BView(NULL, 0));
	fEditing = true;
	for (BButton* button : {fSave, fPublish, fDiscard})
		button->SetEnabled(true);
	fWebsite->SetEnabled(fDraft.contentId > 0);
	delete fAutosave;
	BMessage autosave(kMsgEditorAutosave);
	fAutosave = new BMessageRunner(BMessenger(this), &autosave, 5000000);
}

bool
EditorView::CollectValues(std::vector<std::pair<std::string, std::string>>& values)
{
	bool ok = true;
	int offset = TimeZoneOffset();
	for (FormField& field : fFields) {
		if (field.kind == expapp::EditorKind::Website)
			continue;
		expapp::FieldValue value;
		value.identifier = field.identifier;
		value.datatype = field.datatype;
		if (field.line != NULL)
			value.text = field.line->Text();
		if (field.text != NULL)
			value.text = field.text->Text();
		if (field.label != NULL)
			value.label = field.label->Text();
		if (field.check != NULL)
			value.checked = field.check->Value() == B_CONTROL_ON;
		expapp::Encoded encoded = expapp::EncodeField(value, field.required, offset);
		if (!encoded.ok) {
			ok = false;
			const char* translated = TranslateCore(encoded.error);
			field.error->SetText(translated != NULL ? translated : encoded.error.c_str());
			if (field.error->IsHidden())
				field.error->Show();
		} else {
			if (!field.error->IsHidden())
				field.error->Hide();
			values.emplace_back(field.identifier, encoded.value);
		}
	}
	return ok;
}

Json
EditorView::FormState()
{
	Json form = Json::MakeObject();
	form.Set("contentId", Json::MakeNumber((double)fDraft.contentId));
	form.Set("version", Json::MakeNumber((double)fDraft.version));
	form.Set("currentVersion", Json::MakeNumber((double)fCurrentVersion));
	form.Set("remoteId", Json::MakeString(fRemoteId));
	Json texts = Json::MakeArray();
	Json values = Json::MakeArray();
	int offset = TimeZoneOffset();
	for (FormField& field : fFields) {
		if (field.kind == expapp::EditorKind::Website)
			continue;
		Json item = Json::MakeObject();
		item.Set("identifier", Json::MakeString(field.identifier));
		expapp::FieldValue value;
		value.identifier = field.identifier;
		value.datatype = field.datatype;
		if (field.line != NULL)
			value.text = field.line->Text();
		if (field.text != NULL)
			value.text = field.text->Text();
		if (field.label != NULL)
			value.label = field.label->Text();
		if (field.check != NULL)
			value.checked = field.check->Value() == B_CONTROL_ON;
		item.Set("text", Json::MakeString(value.text));
		item.Set("label", Json::MakeString(value.label));
		item.Set("checked", Json::MakeBool(value.checked));
		texts.Push(item);
		expapp::Encoded encoded = expapp::EncodeField(value, false, offset);
		if (encoded.ok) {
			Json encodedItem = Json::MakeObject();
			encodedItem.Set("identifier", Json::MakeString(field.identifier));
			encodedItem.Set("value", Json::MakeString(encoded.value));
			values.Push(encodedItem);
		}
	}
	form.Set("texts", texts);
	form.Set("values", values);
	return form;
}

void
EditorView::RestoreForm(const Json& form)
{
	for (const Json& item : form["texts"].Items()) {
		for (FormField& field : fFields) {
			if (field.identifier != item.Str("identifier"))
				continue;
			if (field.line != NULL)
				field.line->SetText(item.Str("text").c_str());
			if (field.text != NULL)
				field.text->SetText(item.Str("text").c_str());
			if (field.label != NULL)
				field.label->SetText(item.Str("label").c_str());
			if (field.check != NULL)
				field.check->SetValue(item.Flag("checked") ? B_CONTROL_ON : B_CONTROL_OFF);
		}
	}
	if (form.Int("version", 0) > 0)
		fDraft.version = form.Int("version", 0);
	if (form.Int("contentId", 0) > 0)
		fDraft.contentId = form.Int("contentId", 0);
	if (!form.Str("remoteId").empty())
		fRemoteId = form.Str("remoteId");
	SetStatus(B_TRANSLATE("Restored the text you typed before."));
}

void
EditorView::Autosave()
{
	if (!fEditing || fDraft.key.empty())
		return;
	// The name of the draft is its first line of text (title, name ...).
	for (FormField& field : fFields) {
		if (field.line != NULL && field.line->TextLength() > 0) {
			fDraft.name = field.line->Text();
			break;
		}
	}
	TheBackend().SaveDraft(fDraft, FormState());
}

void
EditorView::EditContent(int64 contentId, const std::string& language)
{
	ClearForm();
	fHeading->SetText(B_TRANSLATE("Loading" B_UTF8_ELLIPSIS));
	int32 generation = fGeneration;
	std::string siteId = TheBackend().CurrentSite().id;
	BMessenger target(this);
	Async("edit", [=]() {
		Json variables = Json::MakeObject();
		variables.Set("id", Json::MakeNumber((double)contentId));
		if (!language.empty())
			variables.Set("language", Json::MakeString(language));
		Answer answer = TheBackend().GraphQL(siteId, "ContentVersion", variables);
		BMessage reply(kMsgFormLoaded);
		reply.AddInt32("generation", generation);
		reply.AddString("site", siteId.c_str());
		if (answer.Ok() && Json::Parse(answer.body)["data"]["content"].IsObject())
			reply.AddString("body", answer.body.c_str());
		else
			reply.AddString("error", ErrorText(answer.apiError.kind == expapp::ErrorKind::None
				? expapp::MapHttpError(404, "") : answer.apiError).String());
		target.SendMessage(&reply);
	});
}

void
EditorView::CreateBelow(int64 parentLocationId)
{
	ClearForm();
	fHeading->SetText(B_TRANSLATE("Create"));
	fDraft.siteId = TheBackend().CurrentSite().id;
	fDraft.parentId = parentLocationId;
	fRemoteId = TheBackend().NewRemoteId();
	fDraft.key = "new-" + fRemoteId;
	while (fClassMenu->CountItems() > 0)
		delete fClassMenu->RemoveItem((int32)0);
	fClassField->Show();
	fClassField->SetEnabled(false);
	SetStatus(B_TRANSLATE("Loading the content types" B_UTF8_ELLIPSIS));
	int32 generation = fGeneration;
	std::string siteId = fDraft.siteId;
	BMessenger target(this);
	Async("classes", [=]() {
		// Which classes may be created below the parent: access.capabilities when the site offers it.
		std::set<std::string> allowed;
		bool filtered = false;
		if (TheBackend().State(siteId).featureSets.count("access") > 0) {
			Answer capabilities = TheBackend().FeatureGet(siteId, "/access/capabilities?nodeIds="
				+ std::to_string(parentLocationId));
			const Json& node = Json::Parse(capabilities.body)["nodes"].At(0);
			if (capabilities.Ok() && node["createClasses"].IsArray()) {
				filtered = true;
				for (const Json& id : node["createClasses"].Items())
					allowed.insert(id.AsString());
			}
		}
		Answer answer = TheBackend().ApiGet(siteId, "/classes", std::string());
		BMessage reply(kMsgClassesLoaded);
		reply.AddInt32("generation", generation);
		if (answer.Ok()) {
			Json list = Json::Parse(answer.body);
			const Json& items = list.IsArray() ? list : list["items"].IsArray() ? list["items"] : list["classes"];
			for (const Json& item : items.Items()) {
				std::string identifier = item.Str("identifier");
				if (filtered && allowed.count(identifier) == 0)
					continue;
				reply.AddString("identifier", identifier.c_str());
				reply.AddString("name", item.Str("name", identifier).c_str());
			}
		} else {
			reply.AddString("error", ErrorText(answer.apiError).String());
		}
		target.SendMessage(&reply);
	});
}

void
EditorView::UploadMedia(int64 parentLocationId)
{
	fUploadParent = parentLocationId > 0 ? parentLocationId
		: (TheBackend().Config().defaultParentLocationId > 0 ? TheBackend().Config().defaultParentLocationId : 0);
	if (fFilePanel == NULL) {
		BMessenger target(this);
		fFilePanel = new BFilePanel(B_OPEN_PANEL, &target, NULL, B_FILE_NODE, false,
			new BMessage(kMsgEditorFileChosen));
	}
	fFilePanel->Show();
}

void
EditorView::Save(bool publish)
{
	if (!fEditing || fBusy)
		return;
	std::vector<std::pair<std::string, std::string>> values;
	if (!CollectValues(values)) {
		SetStatus(B_TRANSLATE("Please check your input."), true);
		return;
	}
	Autosave();
	fBusy = true;
	SetStatus(publish ? B_TRANSLATE("Publishing" B_UTF8_ELLIPSIS) : B_TRANSLATE("Saving" B_UTF8_ELLIPSIS));
	DraftRef draft = fDraft;
	std::string remoteId = fRemoteId;
	int64 expected = fCurrentVersion;
	int32 generation = fGeneration;
	bool force = false;
	BMessenger target(this);
	Async("save", [=]() mutable {
		SaveOutcome outcome = SaveToServer(draft, values, remoteId, expected, publish, force);
		BMessage reply(kMsgSaveDone);
		reply.AddInt32("generation", generation);
		reply.AddBool("publish", publish);
		reply.AddInt64("contentId", draft.contentId);
		reply.AddInt64("version", draft.version);
		reply.AddInt64("nodeId", outcome.nodeId);
		reply.AddString("status", outcome.status.c_str());
		reply.AddInt32("http", outcome.answer.status);
		reply.AddInt32("kind", (int32)outcome.answer.apiError.kind);
		reply.AddString("error", ErrorText(outcome.answer.apiError).String());
		target.SendMessage(&reply);
	});
}

void
EditorView::Discard()
{
	BAlert* alert = new BAlert(B_TRANSLATE("Discard draft"),
		B_TRANSLATE("Discard this draft? This cannot be undone."), B_TRANSLATE("Cancel"),
		B_TRANSLATE("Discard draft"), NULL, B_WIDTH_AS_USUAL, B_WARNING_ALERT);
	alert->SetShortcut(0, B_ESCAPE);
	if (alert->Go() != 1)
		return;
	DraftRef draft = fDraft;
	TheBackend().RemoveDraft(draft.key);
	ClearForm();
	ShowDrafts();
	if (draft.contentId > 0 && draft.version > 0) {
		BMessenger target(this);
		Async("discard", [=]() {
			Json variables = Json::MakeObject();
			variables.Set("id", Json::MakeNumber((double)draft.contentId));
			variables.Set("version", Json::MakeNumber((double)draft.version));
			Answer answer = TheBackend().GraphQL(draft.siteId, "DiscardDraft", variables);
			BMessage reply(kMsgDiscardDone);
			if (!answer.Ok())
				reply.AddString("error", ErrorText(answer.apiError).String());
			target.SendMessage(&reply);
		});
	}
}

void
EditorView::MessageReceived(BMessage* message)
{
	switch (message->what) {
		case kMsgEditorSave:
			Save(false);
			break;
		case kMsgEditorPublish:
			Save(true);
			break;
		case kMsgEditorDiscard:
			Discard();
			break;
		case kMsgEditorAutosave:
			Autosave();
			break;
		case kMsgEditOnWebsite: {
			expapp::Site site = TheBackend().CurrentSite();
			if (fDraft.contentId > 0) {
				BString url;
				url << site.baseUrl.c_str() << "/content/edit/" << (int64)fDraft.contentId;
				OpenExternal(url.String());
			}
			break;
		}
		case kMsgNewDraft: {
			BMessage ask(kMsgEditorCreate);
			if (Window() != NULL)
				Window()->PostMessage(&ask);
			break;
		}
		case kMsgMediaButton: {
			BMessage ask(kMsgEditorUpload);
			if (Window() != NULL)
				Window()->PostMessage(&ask);
			break;
		}
		case kMsgDraftInvoked: {
			LocationItem* item = dynamic_cast<LocationItem*>(fDrafts->ItemAt(fDrafts->CurrentSelection()));
			if (item == NULL || item->Key().empty())
				break;
			std::string key = item->Key();
			for (const DraftRef& draft : TheBackend().Drafts(TheBackend().CurrentSite().id)) {
				if (draft.key != key)
					continue;
				if (draft.contentId > 0) {
					EditContent(draft.contentId, draft.language);
				} else {
					CreateBelow(draft.parentId);
					fDraft = draft;
					fRemoteId = draft.key.substr(4);
					BMessage chosen(kMsgEditorClassChosen);
					chosen.AddString("identifier", draft.classIdentifier.c_str());
					chosen.AddString("draftKey", draft.key.c_str());
					MessageReceived(&chosen);
				}
				break;
			}
			break;
		}
		case kMsgClassesLoaded: {
			if (message->GetInt32("generation", 0) != fGeneration)
				break;
			const char* error = NULL;
			if (message->FindString("error", &error) == B_OK) {
				SetStatus(error, true);
				break;
			}
			const char* identifier = NULL;
			for (int32 i = 0; message->FindString("identifier", i, &identifier) == B_OK; i++) {
				BMessage* chosen = new BMessage(kMsgEditorClassChosen);
				chosen->AddString("identifier", identifier);
				BMenuItem* item = new BMenuItem(message->GetString("name", i, identifier), chosen);
				item->SetTarget(this);
				fClassMenu->AddItem(item);
			}
			fClassField->SetEnabled(fClassMenu->CountItems() > 0);
			SetStatus(fClassMenu->CountItems() > 0 ? "" : B_TRANSLATE("You may not create content here."));
			break;
		}
		case kMsgEditorClassChosen: {
			std::string identifier = message->GetString("identifier", "");
			fDraft.classIdentifier = identifier;
			fDraft.siteId = TheBackend().CurrentSite().id;
			std::string draftKey = message->GetString("draftKey", "");
			int32 generation = fGeneration;
			std::string siteId = fDraft.siteId;
			BMessenger target(this);
			SetStatus(B_TRANSLATE("Loading" B_UTF8_ELLIPSIS));
			Async("class", [=]() {
				Answer answer = TheBackend().ApiGet(siteId, "/classes/" + expapp::UrlEncode(identifier), "");
				BMessage reply(kMsgClassFieldsLoaded);
				reply.AddInt32("generation", generation);
				reply.AddString("draftKey", draftKey.c_str());
				if (answer.Ok())
					reply.AddString("body", answer.body.c_str());
				else
					reply.AddString("error", ErrorText(answer.apiError).String());
				target.SendMessage(&reply);
			});
			break;
		}
		case kMsgClassFieldsLoaded: {
			if (message->GetInt32("generation", 0) != fGeneration)
				break;
			const char* error = NULL;
			if (message->FindString("error", &error) == B_OK) {
				SetStatus(error, true);
				break;
			}
			Json contentClass = Json::Parse(message->GetString("body", "{}"));
			while (BView* child = fForm->ChildAt(0)) {
				child->RemoveSelf();
				delete child;
			}
			fFields.clear();
			BString heading = Format(B_TRANSLATE("New {className}"), "className",
				contentClass.Str("name", fDraft.classIdentifier).c_str());
			fHeading->SetText(heading.String());
			BuildForm(contentClass["fields"], true);
			SetStatus("");
			Json form;
			std::string draftKey = message->GetString("draftKey", "");
			if (!draftKey.empty() && TheBackend().LoadDraftForm(draftKey, form))
				RestoreForm(form);
			break;
		}
		case kMsgFormLoaded: {
			if (message->GetInt32("generation", 0) != fGeneration)
				break;
			const char* error = NULL;
			if (message->FindString("error", &error) == B_OK) {
				fHeading->SetText(B_TRANSLATE("Edit"));
				SetStatus(error, true);
				break;
			}
			const Json& content = Json::Parse(message->GetString("body", "{}"))["data"]["content"];
			fDraft.siteId = message->GetString("site", "");
			fDraft.contentId = content.Int("id", 0);
			fDraft.version = 0;
			fDraft.language = content.Str("language");
			fDraft.classIdentifier = content.Str("classIdentifier");
			fDraft.name = content.Str("name");
			fDraft.key = "c" + std::to_string(fDraft.contentId) + "-" + fDraft.language;
			fCurrentVersion = content.Int("currentVersion", 0);
			fHeading->SetText(Format(B_TRANSLATE("Edit: {name}"), "name", fDraft.name.c_str()).String());
			BuildForm(content["formFields"], false);
			Json form;
			if (TheBackend().LoadDraftForm(fDraft.key, form))
				RestoreForm(form);
			break;
		}
		case kMsgSaveDone: {
			fBusy = false;
			if (message->GetInt32("generation", 0) != fGeneration)
				break;
			int64 contentId = message->GetInt64("contentId", 0);
			int64 version = message->GetInt64("version", 0);
			if (contentId > 0)
				fDraft.contentId = contentId;
			if (version > 0)
				fDraft.version = version;
			fWebsite->SetEnabled(fDraft.contentId > 0);
			int32 http = message->GetInt32("http", 0);
			expapp::ErrorKind kind = (expapp::ErrorKind)message->GetInt32("kind", 0);
			bool publish = message->GetBool("publish", false);
			if (http == 0) {
				if (publish) {
					SetStatus(B_TRANSLATE("No connection. Publishing needs the site; your text is saved on this "
						"device."), true);
				} else {
					fDraft.pendingSave = true;
					TheBackend().SaveDraft(fDraft, FormState());
					SetStatus(B_TRANSLATE("Saved on this device. It will be sent when you're online."));
				}
				break;
			}
			if (kind == expapp::ErrorKind::Conflict) {
				BAlert* alert = new BAlert(B_TRANSLATE("Newer version published"),
					B_TRANSLATE("Someone published a newer version while you were editing."), B_TRANSLATE("Reload"),
					B_TRANSLATE("Publish anyway"), NULL, B_WIDTH_AS_USUAL, B_WARNING_ALERT);
				if (alert->Go() == 1) {
					fCurrentVersion = 0;
					Save(true);
				} else {
					TheBackend().RemoveDraft(fDraft.key);
					EditContent(fDraft.contentId, fDraft.language);
				}
				break;
			}
			if (kind != expapp::ErrorKind::None) {
				SetStatus(message->GetString("error", ""), true);
				break;
			}
			fDraft.pendingSave = false;
			std::string status = message->GetString("status", "DRAFT");
			if (!publish || status == "DRAFT") {
				TheBackend().SaveDraft(fDraft, FormState());
				SetStatus(B_TRANSLATE("Draft saved"));
				ShowDrafts();
				break;
			}
			if (status == "PUBLISHED") {
				TheBackend().RemoveDraft(fDraft.key);
				Notify(B_TRANSLATE("Published"), fDraft.name.c_str());
				int64 nodeId = message->GetInt64("nodeId", 0);
				ClearForm();
				ShowDrafts();
				if (nodeId > 0 && Window() != NULL) {
					BMessage open(kMsgOpenLocation);
					open.AddInt64("location", nodeId);
					open.AddBool("reader", true);
					Window()->PostMessage(&open);
				}
			} else if (status == "PENDING") {
				TheBackend().RemoveDraft(fDraft.key);
				Notify(B_TRANSLATE("Sent for approval"), fDraft.name.c_str());
				ClearForm();
				ShowDrafts();
				SetStatus(B_TRANSLATE("Sent for approval"));
			} else {
				SetStatus(B_TRANSLATE("A workflow stopped the publish. Nothing changed."), true);
			}
			break;
		}
		case kMsgDiscardDone: {
			const char* error = NULL;
			if (message->FindString("error", &error) == B_OK)
				SetStatus(error, true);
			break;
		}
		case kMsgPendingDone:
			if (!fEditing) {
				while (fDrafts->CountItems() > 0)
					delete fDrafts->RemoveItem((int32)0);
				for (const DraftRef& draft : TheBackend().Drafts(TheBackend().CurrentSite().id)) {
					std::string detail = draft.classIdentifier;
					if (draft.pendingSave)
						detail += std::string(" \xC2\xB7 ") + B_TRANSLATE("Waiting to be sent");
					LocationItem* item = new LocationItem(draft.name, detail, 0, draft.contentId);
					item->SetKey(draft.key);
					fDrafts->AddItem(item);
				}
			}
			break;
		case kMsgEditorFileChosen: {
			entry_ref ref;
			if (message->FindRef("refs", &ref) != B_OK)
				break;
			ClearForm();
			BPath path(&ref);
			fHeading->SetText(B_TRANSLATE("Upload image"));
			BTextControl* name = new BTextControl("name", B_TRANSLATE("Name"), ref.name, NULL);
			BTextControl* alt = new BTextControl("alt", B_TRANSLATE("Alternative text (describe the image)"), "",
				NULL);
			BCheckBox* decorative = new BCheckBox("decorative", B_TRANSLATE("Decorative image"), NULL);
			BString parent;
			if (fUploadParent > 0)
				parent << (int64)fUploadParent;
			BTextControl* folder = new BTextControl("folder", B_TRANSLATE("Folder (location id)"), parent.String(),
				NULL);
			BMessage* go = new BMessage(kMsgResult);
			go->AddString("path", path.Path());
			BButton* upload = new BButton("upload", B_TRANSLATE("Upload"), go);
			fForm->AddChild(new BStringView(NULL, path.Leaf()));
			fForm->AddChild(name);
			fForm->AddChild(alt);
			fForm->AddChild(decorative);
			fForm->AddChild(folder);
			fForm->AddChild(upload);
			fForm->AddChild(new BView(NULL, 0));
			upload->SetTarget(this);
			alt->MakeFocus(true);
			break;
		}
		case kMsgResult: {
			// The Upload button of the upload form (E4).
			BTextControl* name = dynamic_cast<BTextControl*>(FindView("name"));
			BTextControl* alt = dynamic_cast<BTextControl*>(FindView("alt"));
			BCheckBox* decorative = dynamic_cast<BCheckBox*>(FindView("decorative"));
			BTextControl* folder = dynamic_cast<BTextControl*>(FindView("folder"));
			if (name == NULL || alt == NULL || decorative == NULL || folder == NULL)
				break;
			bool isDecorative = decorative->Value() == B_CONTROL_ON;
			if (TheBackend().Config().requireAltText && !isDecorative && alt->TextLength() == 0) {
				SetStatus(B_TRANSLATE("Describe the image for people who cannot see it, or mark it decorative."),
					true);
				break;
			}
			int64 parentId = atoll(folder->Text());
			if (parentId <= 0) {
				SetStatus(B_TRANSLATE("Choose the folder (location id) the image goes into."), true);
				break;
			}
			BPath path(message->GetString("path", ""));
			std::string siteId = TheBackend().CurrentSite().id;
			std::string imageName = name->Text();
			std::string altText = isDecorative ? std::string() : std::string(alt->Text());
			SetStatus(B_TRANSLATE("Uploading" B_UTF8_ELLIPSIS));
			BMessenger target(this);
			Async("upload", [=]() {
				Answer answer = TheBackend().UploadImage(siteId, path, parentId, imageName, altText, "");
				if (answer.apiError.kind == expapp::ErrorKind::None)
					answer.apiError = expapp::MapGraphQLErrors(answer.body);
				BMessage reply(kMsgUploadDone);
				reply.AddBool("ok", answer.Ok());
				reply.AddString("error", ErrorText(answer.apiError).String());
				reply.AddString("name", imageName.c_str());
				target.SendMessage(&reply);
			});
			break;
		}
		case kMsgUploadDone:
			if (message->GetBool("ok", false)) {
				Notify(B_TRANSLATE("Image uploaded"), message->GetString("name", ""));
				ClearForm();
				SetStatus(B_TRANSLATE("Image uploaded"));
			} else {
				// The form stays as it is, so the upload can be tried again.
				SetStatus(message->GetString("error", ""), true);
			}
			break;
		default:
			BView::MessageReceived(message);
	}
}
