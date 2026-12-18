// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Exponential';

  @override
  String get modeReader => 'Reader';

  @override
  String get modeEditor => 'Editor';

  @override
  String get modeAdmin => 'Admin';

  @override
  String get navHome => 'Home';

  @override
  String get navBrowse => 'Browse';

  @override
  String get navSearch => 'Search';

  @override
  String get navSaved => 'Saved';

  @override
  String get navSettings => 'Settings';

  @override
  String get navDrafts => 'Drafts';

  @override
  String get navCreate => 'Create';

  @override
  String get navMedia => 'Media';

  @override
  String get navDashboard => 'Dashboard';

  @override
  String get navApprovals => 'Approvals';

  @override
  String get navNotifications => 'Notifications';

  @override
  String get navUsers => 'Users';

  @override
  String get navCache => 'Cache';

  @override
  String get navSystem => 'System';

  @override
  String get actionRetry => 'Try again';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionOk => 'OK';

  @override
  String get actionSave => 'Save';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionShare => 'Share';

  @override
  String get actionBookmark => 'Bookmark';

  @override
  String get actionRemoveBookmark => 'Remove bookmark';

  @override
  String get actionOpenInBrowser => 'Open in browser';

  @override
  String get actionSaveOffline => 'Save offline';

  @override
  String get actionRemoveOffline => 'Remove from offline';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionVersions => 'Versions';

  @override
  String get actionLocations => 'Locations';

  @override
  String get actionTranslations => 'Translations';

  @override
  String get actionCopyLink => 'Copy link';

  @override
  String get actionSignIn => 'Sign in';

  @override
  String get actionSignOut => 'Sign out';

  @override
  String get actionAddSite => 'Add site';

  @override
  String get actionRemove => 'Remove';

  @override
  String get actionClose => 'Close';

  @override
  String get actionBack => 'Back';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get linkCopied => 'Link copied';

  @override
  String get errorNetwork => 'No connection. Check your network and try again.';

  @override
  String get errorUnauthorized =>
      'Your sign-in has expired. Please sign in again.';

  @override
  String get errorForbidden => 'You don\'t have permission to do this.';

  @override
  String get errorNotFound => 'Not found, or not visible to you.';

  @override
  String errorRateLimited(int seconds) {
    return 'Too many requests. Please wait $seconds seconds.';
  }

  @override
  String get errorBadInput => 'Please check your input.';

  @override
  String get errorConflict => 'Someone published a newer version.';

  @override
  String get errorDisabled => 'This feature is switched off on this site.';

  @override
  String errorServer(String id) {
    return 'The site had a problem. Request ID: $id';
  }

  @override
  String get errorUnknown => 'Something went wrong.';

  @override
  String get offlineBanner => 'Offline – showing saved content';

  @override
  String updatedAgo(String time) {
    return 'Updated $time';
  }

  @override
  String get emptyHome => 'Nothing published here yet.';

  @override
  String get emptyChildren => 'This item has no children.';

  @override
  String emptySearch(String query) {
    return 'No results for “$query”.';
  }

  @override
  String get emptyBookmarks =>
      'No bookmarks yet. Tap the bookmark icon on any page to keep it here.';

  @override
  String get emptyOffline => 'Nothing saved for offline reading.';

  @override
  String get emptyDrafts => 'No drafts. Start with Create.';

  @override
  String get emptyNotifications => 'You\'re all caught up.';

  @override
  String get emptyApprovals => 'Nothing is waiting for approval.';

  @override
  String get noSites => 'Add an Exponential site to get started.';

  @override
  String get searchHint => 'Search this site';

  @override
  String get searchRecent => 'Recent searches';

  @override
  String get searchClearRecent => 'Clear';

  @override
  String get searchOfflineNote => 'Offline: searching saved content only.';

  @override
  String get searchAllClasses => 'All';

  @override
  String get savedBookmarks => 'Bookmarks';

  @override
  String get savedOffline => 'Offline';

  @override
  String contentPublished(String date) {
    return 'Published $date';
  }

  @override
  String get contentLanguage => 'Language';

  @override
  String get contentChildren => 'In this section';

  @override
  String contentImageCount(int index, int count) {
    return 'Image $index of $count';
  }

  @override
  String get contentOpenFile => 'Open file';

  @override
  String get contentHidden => 'Hidden';

  @override
  String get breadcrumbLabel => 'Breadcrumb';

  @override
  String get sitesTitle => 'Sites';

  @override
  String get siteSwitch => 'Switch site';

  @override
  String get siteAddTitle => 'Add an Exponential site';

  @override
  String get siteAddHint => 'Address, e.g. www.example.com';

  @override
  String get siteAddCheck => 'Check';

  @override
  String siteAddFound(String name) {
    return 'Found “$name”. Add it?';
  }

  @override
  String get siteErrorHttps => 'Only https:// addresses are supported.';

  @override
  String get siteErrorNotExponential =>
      'This address is not an Exponential site with the API switched on.';

  @override
  String get siteErrorDisabled => 'The site\'s API is switched off.';

  @override
  String signInTitle(String site) {
    return 'Sign in to $site';
  }

  @override
  String get signInBody =>
      'You sign in on the site\'s own page. The app never sees your password.';

  @override
  String get signInApiKey => 'Use a personal API key instead';

  @override
  String get signInApiKeyHint => 'expk_…';

  @override
  String signedInAs(String name) {
    return 'Signed in as $name';
  }

  @override
  String get notSignedIn => 'Not signed in';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsHighContrast => 'High contrast';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageSystem => 'System language';

  @override
  String get settingsTextSize => 'Text size';

  @override
  String get settingsOffline => 'Offline storage';

  @override
  String settingsOfflineUsed(String used, String limit) {
    return '$used of $limit used';
  }

  @override
  String get settingsOfflineClear => 'Clear offline data';

  @override
  String get settingsDataSaver => 'Data saver (no images on cellular)';

  @override
  String get settingsAccount => 'Account';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsLicenses => 'Licenses';

  @override
  String get settingsSource => 'Source code';

  @override
  String get settingsPrivacy => 'Privacy: this app collects no data.';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String editorNewTitle(String className) {
    return 'New $className';
  }

  @override
  String get editorPickParent => 'Where should it go?';

  @override
  String get editorPickClass => 'What do you want to create?';

  @override
  String get editorPickHere => 'Choose this location';

  @override
  String get editorSaveDraft => 'Save draft';

  @override
  String get editorPreview => 'Preview';

  @override
  String get editorPublish => 'Publish';

  @override
  String get editorDiscard => 'Discard draft';

  @override
  String get editorDiscardConfirm =>
      'Discard this draft? This cannot be undone.';

  @override
  String get editorDiscardUnavailable =>
      'This site does not let apps discard drafts, so the draft stays on the site. You can remove it there.';

  @override
  String get editorSaved => 'Draft saved';

  @override
  String get editorSavedOffline =>
      'Saved on this device. It will be sent when you\'re online.';

  @override
  String get editorPublished => 'Published';

  @override
  String get editorPending => 'Sent for approval';

  @override
  String get editorCancelled =>
      'A workflow stopped the publish. Nothing changed.';

  @override
  String get editorConflictTitle => 'Newer version published';

  @override
  String get editorConflictBody =>
      'Someone published a newer version while you were editing.';

  @override
  String get editorConflictReload => 'Reload';

  @override
  String get editorConflictPublishAnyway => 'Publish anyway';

  @override
  String get editorRequired => 'Required';

  @override
  String editorFieldRequired(String field) {
    return '$field is required.';
  }

  @override
  String get editorGenericField => 'This field can be edited on the website.';

  @override
  String get editorEditOnWebsite => 'Edit on the website';

  @override
  String get editorPickImage => 'Choose image';

  @override
  String get editorTakePhoto => 'Take photo';

  @override
  String get editorPickFile => 'Choose file';

  @override
  String get editorRemoveFile => 'Remove';

  @override
  String get editorAltText => 'Alternative text (describe the image)';

  @override
  String get editorAltRequired =>
      'Describe the image for people who cannot see it, or mark it decorative.';

  @override
  String get editorDecorative => 'Decorative image';

  @override
  String get editorPickContent => 'Choose content';

  @override
  String get editorAddRow => 'Add';

  @override
  String get editorLinkLabel => 'Link text';

  @override
  String editorLocked(String name) {
    return '$name is editing this content. You can read it but not change it now.';
  }

  @override
  String get editorLanguage => 'Language';

  @override
  String get editorRichBold => 'Bold';

  @override
  String get editorRichItalic => 'Italic';

  @override
  String get editorRichHeading => 'Heading';

  @override
  String get editorRichList => 'Bulleted list';

  @override
  String get editorRichNumbered => 'Numbered list';

  @override
  String get editorRichLink => 'Link';

  @override
  String get editorRichQuote => 'Quote';

  @override
  String get editorRichHelp =>
      'Plain paragraphs; **bold**, *italic*, ## heading, - list, 1. list, > quote, [text](https://…)';

  @override
  String get editorPendingSave => 'Waiting to be sent';

  @override
  String get editorLocalOnly => 'Not yet on the site';

  @override
  String get mediaTitle => 'Upload images';

  @override
  String get mediaFolder => 'Folder';

  @override
  String get mediaChooseFolder => 'Choose folder';

  @override
  String get mediaUpload => 'Upload';

  @override
  String get mediaUploaded => 'Uploaded';

  @override
  String get mediaFailed => 'Failed';

  @override
  String get mediaName => 'Name';

  @override
  String get locationsMain => 'Main location';

  @override
  String get locationsAdd => 'Add location';

  @override
  String get locationsMove => 'Move';

  @override
  String get locationsHide => 'Hide';

  @override
  String get locationsReveal => 'Reveal';

  @override
  String get locationsTrash => 'Move to trash';

  @override
  String get locationsTrashConfirm => 'Move this location to the trash?';

  @override
  String get translationsTranslate => 'Translate';

  @override
  String get translationsInto => 'Translate into';

  @override
  String get versionsTitle => 'Version history';

  @override
  String get versionsCompare => 'Compare';

  @override
  String get versionsRestore => 'Restore as new draft';

  @override
  String versionsNumber(int number) {
    return 'Version $number';
  }

  @override
  String get versionsSelectTwo => 'Select two versions to compare.';

  @override
  String get versionsUnchanged => 'Unchanged';

  @override
  String get statusDraft => 'Draft';

  @override
  String get statusPublished => 'Published';

  @override
  String get statusPending => 'Pending';

  @override
  String get statusArchived => 'Archived';

  @override
  String get statusRejected => 'Rejected';

  @override
  String get featureOffTitle => 'Not available on this site';

  @override
  String featureOffBody(String setting) {
    return 'The site administrator can switch it on: $setting';
  }

  @override
  String get dashboardHealth => 'System health';

  @override
  String get dashboardWaiting => 'Waiting for you';

  @override
  String get dashboardUnread => 'Unread';

  @override
  String get dashboardPublished => 'Published this week';

  @override
  String get dashboardPopular => 'Most read';

  @override
  String get dashboardCache => 'Cache';

  @override
  String get healthOk => 'All systems normal';

  @override
  String get healthProblem => 'Needs attention';

  @override
  String get approvalsApprove => 'Approve';

  @override
  String get approvalsReject => 'Reject';

  @override
  String get approvalsComment => 'Comment';

  @override
  String get approvalsCommentHint => 'Optional comment';

  @override
  String get approvalsDone => 'Decision sent';

  @override
  String get notificationsMarkAllRead => 'Mark all as read';

  @override
  String get notificationsMarkRead => 'Mark as read';

  @override
  String get notificationsDismiss => 'Dismiss';

  @override
  String get notificationsUnreadOnly => 'Unread only';

  @override
  String get usersSearchHint => 'Search users';

  @override
  String get usersGroups => 'Groups';

  @override
  String get usersEnabled => 'Enabled';

  @override
  String get usersDisabled => 'Disabled';

  @override
  String get cachePurgeAll => 'Purge the whole site cache';

  @override
  String get cachePurgeSubtree => 'Purge a subtree';

  @override
  String get cachePurgeTags => 'Purge cache tags';

  @override
  String get cachePurgeTagsHint => 'Tags, comma separated (c57, l89)';

  @override
  String cachePurgeConfirm(String what) {
    return 'Purge: $what?';
  }

  @override
  String get cachePurged => 'Cache purged';

  @override
  String get systemVersion => 'Kernel';

  @override
  String get systemApi => 'API';

  @override
  String get systemSchema => 'Schema hash';

  @override
  String get systemSiteaccess => 'Siteaccess';

  @override
  String get systemLanguages => 'Languages';

  @override
  String get systemFeatureSets => 'Feature sets on';

  @override
  String get systemNone => 'None';

  @override
  String get systemChecks => 'Checks';

  @override
  String get systemCopy => 'Copy diagnostic summary';

  @override
  String get systemCopied => 'Summary copied';
}
