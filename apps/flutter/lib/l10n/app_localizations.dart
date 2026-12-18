import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Exponential'**
  String get appTitle;

  /// No description provided for @modeReader.
  ///
  /// In en, this message translates to:
  /// **'Reader'**
  String get modeReader;

  /// No description provided for @modeEditor.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get modeEditor;

  /// No description provided for @modeAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get modeAdmin;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get navBrowse;

  /// No description provided for @navSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// No description provided for @navSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get navSaved;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @navDrafts.
  ///
  /// In en, this message translates to:
  /// **'Drafts'**
  String get navDrafts;

  /// No description provided for @navCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get navCreate;

  /// No description provided for @navMedia.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get navMedia;

  /// No description provided for @navDashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get navDashboard;

  /// No description provided for @navApprovals.
  ///
  /// In en, this message translates to:
  /// **'Approvals'**
  String get navApprovals;

  /// No description provided for @navNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get navNotifications;

  /// No description provided for @navUsers.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get navUsers;

  /// No description provided for @navCache.
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get navCache;

  /// No description provided for @navSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get navSystem;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get actionOk;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get actionShare;

  /// No description provided for @actionBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark'**
  String get actionBookmark;

  /// No description provided for @actionRemoveBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get actionRemoveBookmark;

  /// No description provided for @actionOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get actionOpenInBrowser;

  /// No description provided for @actionSaveOffline.
  ///
  /// In en, this message translates to:
  /// **'Save offline'**
  String get actionSaveOffline;

  /// No description provided for @actionRemoveOffline.
  ///
  /// In en, this message translates to:
  /// **'Remove from offline'**
  String get actionRemoveOffline;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionVersions.
  ///
  /// In en, this message translates to:
  /// **'Versions'**
  String get actionVersions;

  /// No description provided for @actionLocations.
  ///
  /// In en, this message translates to:
  /// **'Locations'**
  String get actionLocations;

  /// No description provided for @actionTranslations.
  ///
  /// In en, this message translates to:
  /// **'Translations'**
  String get actionTranslations;

  /// No description provided for @actionCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get actionCopyLink;

  /// No description provided for @actionSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get actionSignIn;

  /// No description provided for @actionSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get actionSignOut;

  /// No description provided for @actionAddSite.
  ///
  /// In en, this message translates to:
  /// **'Add site'**
  String get actionAddSite;

  /// No description provided for @actionRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get actionRemove;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get linkCopied;

  /// No description provided for @errorNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check your network and try again.'**
  String get errorNetwork;

  /// No description provided for @errorUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in has expired. Please sign in again.'**
  String get errorUnauthorized;

  /// No description provided for @errorForbidden.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to do this.'**
  String get errorForbidden;

  /// No description provided for @errorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Not found, or not visible to you.'**
  String get errorNotFound;

  /// No description provided for @errorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Please wait {seconds} seconds.'**
  String errorRateLimited(int seconds);

  /// No description provided for @errorBadInput.
  ///
  /// In en, this message translates to:
  /// **'Please check your input.'**
  String get errorBadInput;

  /// No description provided for @errorConflict.
  ///
  /// In en, this message translates to:
  /// **'Someone published a newer version.'**
  String get errorConflict;

  /// No description provided for @errorDisabled.
  ///
  /// In en, this message translates to:
  /// **'This feature is switched off on this site.'**
  String get errorDisabled;

  /// No description provided for @errorServer.
  ///
  /// In en, this message translates to:
  /// **'The site had a problem. Request ID: {id}'**
  String errorServer(String id);

  /// No description provided for @errorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get errorUnknown;

  /// No description provided for @offlineBanner.
  ///
  /// In en, this message translates to:
  /// **'Offline – showing saved content'**
  String get offlineBanner;

  /// No description provided for @updatedAgo.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String updatedAgo(String time);

  /// No description provided for @emptyHome.
  ///
  /// In en, this message translates to:
  /// **'Nothing published here yet.'**
  String get emptyHome;

  /// No description provided for @emptyChildren.
  ///
  /// In en, this message translates to:
  /// **'This item has no children.'**
  String get emptyChildren;

  /// No description provided for @emptySearch.
  ///
  /// In en, this message translates to:
  /// **'No results for “{query}”.'**
  String emptySearch(String query);

  /// No description provided for @emptyBookmarks.
  ///
  /// In en, this message translates to:
  /// **'No bookmarks yet. Tap the bookmark icon on any page to keep it here.'**
  String get emptyBookmarks;

  /// No description provided for @emptyOffline.
  ///
  /// In en, this message translates to:
  /// **'Nothing saved for offline reading.'**
  String get emptyOffline;

  /// No description provided for @emptyDrafts.
  ///
  /// In en, this message translates to:
  /// **'No drafts. Start with Create.'**
  String get emptyDrafts;

  /// No description provided for @emptyNotifications.
  ///
  /// In en, this message translates to:
  /// **'You\'re all caught up.'**
  String get emptyNotifications;

  /// No description provided for @emptyApprovals.
  ///
  /// In en, this message translates to:
  /// **'Nothing is waiting for approval.'**
  String get emptyApprovals;

  /// No description provided for @noSites.
  ///
  /// In en, this message translates to:
  /// **'Add an Exponential site to get started.'**
  String get noSites;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search this site'**
  String get searchHint;

  /// No description provided for @searchRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecent;

  /// No description provided for @searchClearRecent.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get searchClearRecent;

  /// No description provided for @searchOfflineNote.
  ///
  /// In en, this message translates to:
  /// **'Offline: searching saved content only.'**
  String get searchOfflineNote;

  /// No description provided for @searchAllClasses.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get searchAllClasses;

  /// No description provided for @savedBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get savedBookmarks;

  /// No description provided for @savedOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get savedOffline;

  /// No description provided for @contentPublished.
  ///
  /// In en, this message translates to:
  /// **'Published {date}'**
  String contentPublished(String date);

  /// No description provided for @contentLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get contentLanguage;

  /// No description provided for @contentChildren.
  ///
  /// In en, this message translates to:
  /// **'In this section'**
  String get contentChildren;

  /// No description provided for @contentImageCount.
  ///
  /// In en, this message translates to:
  /// **'Image {index} of {count}'**
  String contentImageCount(int index, int count);

  /// No description provided for @contentOpenFile.
  ///
  /// In en, this message translates to:
  /// **'Open file'**
  String get contentOpenFile;

  /// No description provided for @contentHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get contentHidden;

  /// No description provided for @breadcrumbLabel.
  ///
  /// In en, this message translates to:
  /// **'Breadcrumb'**
  String get breadcrumbLabel;

  /// No description provided for @sitesTitle.
  ///
  /// In en, this message translates to:
  /// **'Sites'**
  String get sitesTitle;

  /// No description provided for @siteSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch site'**
  String get siteSwitch;

  /// No description provided for @siteAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add an Exponential site'**
  String get siteAddTitle;

  /// No description provided for @siteAddHint.
  ///
  /// In en, this message translates to:
  /// **'Address, e.g. www.example.com'**
  String get siteAddHint;

  /// No description provided for @siteAddCheck.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get siteAddCheck;

  /// No description provided for @siteAddFound.
  ///
  /// In en, this message translates to:
  /// **'Found “{name}”. Add it?'**
  String siteAddFound(String name);

  /// No description provided for @siteErrorHttps.
  ///
  /// In en, this message translates to:
  /// **'Only https:// addresses are supported.'**
  String get siteErrorHttps;

  /// No description provided for @siteErrorNotExponential.
  ///
  /// In en, this message translates to:
  /// **'This address is not an Exponential site with the API switched on.'**
  String get siteErrorNotExponential;

  /// No description provided for @siteErrorDisabled.
  ///
  /// In en, this message translates to:
  /// **'The site\'s API is switched off.'**
  String get siteErrorDisabled;

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {site}'**
  String signInTitle(String site);

  /// No description provided for @signInBody.
  ///
  /// In en, this message translates to:
  /// **'You sign in on the site\'s own page. The app never sees your password.'**
  String get signInBody;

  /// No description provided for @signInApiKey.
  ///
  /// In en, this message translates to:
  /// **'Use a personal API key instead'**
  String get signInApiKey;

  /// No description provided for @signInApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'expk_…'**
  String get signInApiKeyHint;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {name}'**
  String signedInAs(String name);

  /// No description provided for @notSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Not signed in'**
  String get notSignedIn;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsHighContrast.
  ///
  /// In en, this message translates to:
  /// **'High contrast'**
  String get settingsHighContrast;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System language'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get settingsTextSize;

  /// No description provided for @settingsOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline storage'**
  String get settingsOffline;

  /// No description provided for @settingsOfflineUsed.
  ///
  /// In en, this message translates to:
  /// **'{used} of {limit} used'**
  String settingsOfflineUsed(String used, String limit);

  /// No description provided for @settingsOfflineClear.
  ///
  /// In en, this message translates to:
  /// **'Clear offline data'**
  String get settingsOfflineClear;

  /// No description provided for @settingsDataSaver.
  ///
  /// In en, this message translates to:
  /// **'Data saver (no images on cellular)'**
  String get settingsDataSaver;

  /// No description provided for @settingsAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsAccount;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsLicenses.
  ///
  /// In en, this message translates to:
  /// **'Licenses'**
  String get settingsLicenses;

  /// No description provided for @settingsSource.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get settingsSource;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy: this app collects no data.'**
  String get settingsPrivacy;

  /// No description provided for @aboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String aboutVersion(String version);

  /// No description provided for @editorNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New {className}'**
  String editorNewTitle(String className);

  /// No description provided for @editorPickParent.
  ///
  /// In en, this message translates to:
  /// **'Where should it go?'**
  String get editorPickParent;

  /// No description provided for @editorPickClass.
  ///
  /// In en, this message translates to:
  /// **'What do you want to create?'**
  String get editorPickClass;

  /// No description provided for @editorPickHere.
  ///
  /// In en, this message translates to:
  /// **'Choose this location'**
  String get editorPickHere;

  /// No description provided for @editorSaveDraft.
  ///
  /// In en, this message translates to:
  /// **'Save draft'**
  String get editorSaveDraft;

  /// No description provided for @editorPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get editorPreview;

  /// No description provided for @editorPublish.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get editorPublish;

  /// No description provided for @editorDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard draft'**
  String get editorDiscard;

  /// No description provided for @editorDiscardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard this draft? This cannot be undone.'**
  String get editorDiscardConfirm;

  /// No description provided for @editorDiscardUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This site does not let apps discard drafts, so the draft stays on the site. You can remove it there.'**
  String get editorDiscardUnavailable;

  /// No description provided for @editorSaved.
  ///
  /// In en, this message translates to:
  /// **'Draft saved'**
  String get editorSaved;

  /// No description provided for @editorSavedOffline.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device. It will be sent when you\'re online.'**
  String get editorSavedOffline;

  /// No description provided for @editorPublished.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get editorPublished;

  /// No description provided for @editorPending.
  ///
  /// In en, this message translates to:
  /// **'Sent for approval'**
  String get editorPending;

  /// No description provided for @editorCancelled.
  ///
  /// In en, this message translates to:
  /// **'A workflow stopped the publish. Nothing changed.'**
  String get editorCancelled;

  /// No description provided for @editorConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Newer version published'**
  String get editorConflictTitle;

  /// No description provided for @editorConflictBody.
  ///
  /// In en, this message translates to:
  /// **'Someone published a newer version while you were editing.'**
  String get editorConflictBody;

  /// No description provided for @editorConflictReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get editorConflictReload;

  /// No description provided for @editorConflictPublishAnyway.
  ///
  /// In en, this message translates to:
  /// **'Publish anyway'**
  String get editorConflictPublishAnyway;

  /// No description provided for @editorRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get editorRequired;

  /// No description provided for @editorFieldRequired.
  ///
  /// In en, this message translates to:
  /// **'{field} is required.'**
  String editorFieldRequired(String field);

  /// No description provided for @editorGenericField.
  ///
  /// In en, this message translates to:
  /// **'This field can be edited on the website.'**
  String get editorGenericField;

  /// No description provided for @editorEditOnWebsite.
  ///
  /// In en, this message translates to:
  /// **'Edit on the website'**
  String get editorEditOnWebsite;

  /// No description provided for @editorPickImage.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get editorPickImage;

  /// No description provided for @editorTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get editorTakePhoto;

  /// No description provided for @editorPickFile.
  ///
  /// In en, this message translates to:
  /// **'Choose file'**
  String get editorPickFile;

  /// No description provided for @editorRemoveFile.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get editorRemoveFile;

  /// No description provided for @editorAltText.
  ///
  /// In en, this message translates to:
  /// **'Alternative text (describe the image)'**
  String get editorAltText;

  /// No description provided for @editorAltRequired.
  ///
  /// In en, this message translates to:
  /// **'Describe the image for people who cannot see it, or mark it decorative.'**
  String get editorAltRequired;

  /// No description provided for @editorDecorative.
  ///
  /// In en, this message translates to:
  /// **'Decorative image'**
  String get editorDecorative;

  /// No description provided for @editorPickContent.
  ///
  /// In en, this message translates to:
  /// **'Choose content'**
  String get editorPickContent;

  /// No description provided for @editorAddRow.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get editorAddRow;

  /// No description provided for @editorLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Link text'**
  String get editorLinkLabel;

  /// No description provided for @editorLocked.
  ///
  /// In en, this message translates to:
  /// **'{name} is editing this content. You can read it but not change it now.'**
  String editorLocked(String name);

  /// No description provided for @editorLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get editorLanguage;

  /// No description provided for @editorRichBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get editorRichBold;

  /// No description provided for @editorRichItalic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get editorRichItalic;

  /// No description provided for @editorRichHeading.
  ///
  /// In en, this message translates to:
  /// **'Heading'**
  String get editorRichHeading;

  /// No description provided for @editorRichList.
  ///
  /// In en, this message translates to:
  /// **'Bulleted list'**
  String get editorRichList;

  /// No description provided for @editorRichNumbered.
  ///
  /// In en, this message translates to:
  /// **'Numbered list'**
  String get editorRichNumbered;

  /// No description provided for @editorRichLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get editorRichLink;

  /// No description provided for @editorRichQuote.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get editorRichQuote;

  /// No description provided for @editorRichHelp.
  ///
  /// In en, this message translates to:
  /// **'Plain paragraphs; **bold**, *italic*, ## heading, - list, 1. list, > quote, [text](https://…)'**
  String get editorRichHelp;

  /// No description provided for @editorPendingSave.
  ///
  /// In en, this message translates to:
  /// **'Waiting to be sent'**
  String get editorPendingSave;

  /// No description provided for @editorLocalOnly.
  ///
  /// In en, this message translates to:
  /// **'Not yet on the site'**
  String get editorLocalOnly;

  /// No description provided for @mediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Upload images'**
  String get mediaTitle;

  /// No description provided for @mediaFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get mediaFolder;

  /// No description provided for @mediaChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get mediaChooseFolder;

  /// No description provided for @mediaUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get mediaUpload;

  /// No description provided for @mediaUploaded.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get mediaUploaded;

  /// No description provided for @mediaFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get mediaFailed;

  /// No description provided for @mediaName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get mediaName;

  /// No description provided for @locationsMain.
  ///
  /// In en, this message translates to:
  /// **'Main location'**
  String get locationsMain;

  /// No description provided for @locationsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add location'**
  String get locationsAdd;

  /// No description provided for @locationsMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get locationsMove;

  /// No description provided for @locationsHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get locationsHide;

  /// No description provided for @locationsReveal.
  ///
  /// In en, this message translates to:
  /// **'Reveal'**
  String get locationsReveal;

  /// No description provided for @locationsTrash.
  ///
  /// In en, this message translates to:
  /// **'Move to trash'**
  String get locationsTrash;

  /// No description provided for @locationsTrashConfirm.
  ///
  /// In en, this message translates to:
  /// **'Move this location to the trash?'**
  String get locationsTrashConfirm;

  /// No description provided for @translationsTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get translationsTranslate;

  /// No description provided for @translationsInto.
  ///
  /// In en, this message translates to:
  /// **'Translate into'**
  String get translationsInto;

  /// No description provided for @versionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Version history'**
  String get versionsTitle;

  /// No description provided for @versionsCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get versionsCompare;

  /// No description provided for @versionsRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore as new draft'**
  String get versionsRestore;

  /// No description provided for @versionsNumber.
  ///
  /// In en, this message translates to:
  /// **'Version {number}'**
  String versionsNumber(int number);

  /// No description provided for @versionsSelectTwo.
  ///
  /// In en, this message translates to:
  /// **'Select two versions to compare.'**
  String get versionsSelectTwo;

  /// No description provided for @versionsUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Unchanged'**
  String get versionsUnchanged;

  /// No description provided for @statusDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get statusDraft;

  /// No description provided for @statusPublished.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get statusPublished;

  /// No description provided for @statusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get statusPending;

  /// No description provided for @statusArchived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get statusArchived;

  /// No description provided for @statusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get statusRejected;

  /// No description provided for @featureOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Not available on this site'**
  String get featureOffTitle;

  /// No description provided for @featureOffBody.
  ///
  /// In en, this message translates to:
  /// **'The site administrator can switch it on: {setting}'**
  String featureOffBody(String setting);

  /// No description provided for @dashboardHealth.
  ///
  /// In en, this message translates to:
  /// **'System health'**
  String get dashboardHealth;

  /// No description provided for @dashboardWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you'**
  String get dashboardWaiting;

  /// No description provided for @dashboardUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get dashboardUnread;

  /// No description provided for @dashboardPublished.
  ///
  /// In en, this message translates to:
  /// **'Published this week'**
  String get dashboardPublished;

  /// No description provided for @dashboardPopular.
  ///
  /// In en, this message translates to:
  /// **'Most read'**
  String get dashboardPopular;

  /// No description provided for @dashboardCache.
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get dashboardCache;

  /// No description provided for @healthOk.
  ///
  /// In en, this message translates to:
  /// **'All systems normal'**
  String get healthOk;

  /// No description provided for @healthProblem.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get healthProblem;

  /// No description provided for @approvalsApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approvalsApprove;

  /// No description provided for @approvalsReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get approvalsReject;

  /// No description provided for @approvalsComment.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get approvalsComment;

  /// No description provided for @approvalsCommentHint.
  ///
  /// In en, this message translates to:
  /// **'Optional comment'**
  String get approvalsCommentHint;

  /// No description provided for @approvalsDone.
  ///
  /// In en, this message translates to:
  /// **'Decision sent'**
  String get approvalsDone;

  /// No description provided for @notificationsMarkAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all as read'**
  String get notificationsMarkAllRead;

  /// No description provided for @notificationsMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get notificationsMarkRead;

  /// No description provided for @notificationsDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get notificationsDismiss;

  /// No description provided for @notificationsUnreadOnly.
  ///
  /// In en, this message translates to:
  /// **'Unread only'**
  String get notificationsUnreadOnly;

  /// No description provided for @usersSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search users'**
  String get usersSearchHint;

  /// No description provided for @usersGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get usersGroups;

  /// No description provided for @usersEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get usersEnabled;

  /// No description provided for @usersDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get usersDisabled;

  /// No description provided for @cachePurgeAll.
  ///
  /// In en, this message translates to:
  /// **'Purge the whole site cache'**
  String get cachePurgeAll;

  /// No description provided for @cachePurgeSubtree.
  ///
  /// In en, this message translates to:
  /// **'Purge a subtree'**
  String get cachePurgeSubtree;

  /// No description provided for @cachePurgeTags.
  ///
  /// In en, this message translates to:
  /// **'Purge cache tags'**
  String get cachePurgeTags;

  /// No description provided for @cachePurgeTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Tags, comma separated (c57, l89)'**
  String get cachePurgeTagsHint;

  /// No description provided for @cachePurgeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Purge: {what}?'**
  String cachePurgeConfirm(String what);

  /// No description provided for @cachePurged.
  ///
  /// In en, this message translates to:
  /// **'Cache purged'**
  String get cachePurged;

  /// No description provided for @systemVersion.
  ///
  /// In en, this message translates to:
  /// **'Kernel'**
  String get systemVersion;

  /// No description provided for @systemApi.
  ///
  /// In en, this message translates to:
  /// **'API'**
  String get systemApi;

  /// No description provided for @systemSchema.
  ///
  /// In en, this message translates to:
  /// **'Schema hash'**
  String get systemSchema;

  /// No description provided for @systemSiteaccess.
  ///
  /// In en, this message translates to:
  /// **'Siteaccess'**
  String get systemSiteaccess;

  /// No description provided for @systemLanguages.
  ///
  /// In en, this message translates to:
  /// **'Languages'**
  String get systemLanguages;

  /// No description provided for @systemFeatureSets.
  ///
  /// In en, this message translates to:
  /// **'Feature sets on'**
  String get systemFeatureSets;

  /// No description provided for @systemNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get systemNone;

  /// No description provided for @systemChecks.
  ///
  /// In en, this message translates to:
  /// **'Checks'**
  String get systemChecks;

  /// No description provided for @systemCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic summary'**
  String get systemCopy;

  /// No description provided for @systemCopied.
  ///
  /// In en, this message translates to:
  /// **'Summary copied'**
  String get systemCopied;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
