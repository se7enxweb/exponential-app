// SPDX-License-Identifier: GPL-2.0-or-later
// Message codes shared by the windows of the app.
#ifndef EXP_DEFS_H
#define EXP_DEFS_H

#include <SupportDefs.h>

enum {
	// Navigation
	kMsgGoHome = 'gHom',
	kMsgGoSearch = 'gSrc',
	kMsgGoSaved = 'gSav',
	kMsgGoDrafts = 'gDrf',
	kMsgGoAdmin = 'gAdm',
	kMsgRefresh = 'gRfr',
	kMsgOpenLocation = 'oLoc',		// "location" int64
	kMsgOpenContent = 'oCnt',		// "content" int64
	kMsgOpenRoute = 'oRte',			// "route" string (spec 3.3)
	kMsgOpenUrl = 'oUrl',			// "url" string: same-site links in the app, others in the browser
	kMsgOpenDocs = 'oDoc',
	kMsgOpenSettings = 'oSet',
	kMsgOpenAbout = 'oAbt',
	kMsgSelectSite = 'sSit',		// "site" string
	kMsgSelectMode = 'sMod',		// "mode" int32: 0 reader, 1 editor, 2 admin
	kMsgSitesChanged = 'cSit',
	kMsgPrefsChanged = 'cPrf',
	kMsgSessionChanged = 'cSes',	// "site" string

	// Tree and lists
	kMsgTreeSelected = 'tSel',
	kMsgTreeExpand = 'tExp',		// "location" int64
	kMsgListInvoked = 'lInv',

	// Content actions
	kMsgBookmark = 'aBmk',
	kMsgSaveOffline = 'aOff',
	kMsgCopyLink = 'aCpy',
	kMsgOpenInBrowser = 'aBrw',
	kMsgShowImages = 'aImg',		// "index" int32
	kMsgEdit = 'aEdt',
	kMsgEditOnWebsite = 'aWeb',

	// Search
	kMsgSearchModified = 'sMdf',
	kMsgSearchRun = 'sRun',
	kMsgSearchClass = 'sCls',

	// Saved
	kMsgSavedRemove = 'vRem',
	kMsgSavedRefreshAll = 'vRfa',
	kMsgSavedSegment = 'vSeg',

	// Editor
	kMsgEditorSave = 'eSav',
	kMsgEditorPublish = 'ePub',
	kMsgEditorDiscard = 'eDis',
	kMsgEditorPreview = 'ePrv',
	kMsgEditorAutosave = 'eAut',
	kMsgEditorCreate = 'eCre',
	kMsgEditorUpload = 'eUpl',
	kMsgEditorFileChosen = 'eFil',
	kMsgEditorClassChosen = 'eCls',

	// Admin
	kMsgAdminRefresh = 'dRfr',
	kMsgAdminPurge = 'dPrg',

	// Settings and sign-in
	kMsgAddSite = 'tAdd',
	kMsgRemoveSite = 'tRem',
	kMsgSiteUp = 'tUp_',
	kMsgSiteDown = 'tDwn',
	kMsgSiteDefault = 'tDef',
	kMsgSiteSelected = 'tSit',
	kMsgSignInBrowser = 'tSib',
	kMsgSaveApiKey = 'tKey',
	kMsgSignOut = 'tOut',
	kMsgLoopbackToggled = 'tLbk',
	kMsgTextScale = 'tTxt',
	kMsgHighContrast = 'tHic',
	kMsgCacheLimit = 'tLim',
	kMsgClearCache = 'tClr',

	// Results of work done in a thread: "request" int32 names what was asked
	kMsgResult = 'rslt'
};

#endif
