// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get appTitle => 'Exponential';

  @override
  String get modeReader => 'Lesen';

  @override
  String get modeEditor => 'Bearbeiten';

  @override
  String get modeAdmin => 'Verwaltung';

  @override
  String get navHome => 'Start';

  @override
  String get navBrowse => 'Durchsuchen';

  @override
  String get navSearch => 'Suche';

  @override
  String get navSaved => 'Gespeichert';

  @override
  String get navSettings => 'Einstellungen';

  @override
  String get navDrafts => 'Entwürfe';

  @override
  String get navCreate => 'Erstellen';

  @override
  String get navMedia => 'Medien';

  @override
  String get navDashboard => 'Übersicht';

  @override
  String get navApprovals => 'Freigaben';

  @override
  String get navNotifications => 'Benachrichtigungen';

  @override
  String get navUsers => 'Benutzer';

  @override
  String get navCache => 'Cache';

  @override
  String get navSystem => 'System';

  @override
  String get actionRetry => 'Erneut versuchen';

  @override
  String get actionCancel => 'Abbrechen';

  @override
  String get actionOk => 'OK';

  @override
  String get actionSave => 'Speichern';

  @override
  String get actionDelete => 'Löschen';

  @override
  String get actionShare => 'Teilen';

  @override
  String get actionBookmark => 'Merken';

  @override
  String get actionRemoveBookmark => 'Lesezeichen entfernen';

  @override
  String get actionOpenInBrowser => 'Im Browser öffnen';

  @override
  String get actionSaveOffline => 'Offline speichern';

  @override
  String get actionRemoveOffline => 'Aus Offline entfernen';

  @override
  String get actionEdit => 'Bearbeiten';

  @override
  String get actionVersions => 'Versionen';

  @override
  String get actionLocations => 'Orte';

  @override
  String get actionTranslations => 'Übersetzungen';

  @override
  String get actionCopyLink => 'Link kopieren';

  @override
  String get actionSignIn => 'Anmelden';

  @override
  String get actionSignOut => 'Abmelden';

  @override
  String get actionAddSite => 'Website hinzufügen';

  @override
  String get actionRemove => 'Entfernen';

  @override
  String get actionClose => 'Schließen';

  @override
  String get actionBack => 'Zurück';

  @override
  String get actionRefresh => 'Aktualisieren';

  @override
  String get linkCopied => 'Link kopiert';

  @override
  String get errorNetwork =>
      'Keine Verbindung. Bitte prüfen Sie Ihr Netzwerk und versuchen Sie es erneut.';

  @override
  String get errorUnauthorized =>
      'Ihre Anmeldung ist abgelaufen. Bitte melden Sie sich erneut an.';

  @override
  String get errorForbidden => 'Dafür fehlt Ihnen die Berechtigung.';

  @override
  String get errorNotFound => 'Nicht gefunden oder für Sie nicht sichtbar.';

  @override
  String errorRateLimited(int seconds) {
    return 'Zu viele Anfragen. Bitte warten Sie $seconds Sekunden.';
  }

  @override
  String get errorBadInput => 'Bitte prüfen Sie Ihre Eingabe.';

  @override
  String get errorConflict => 'Jemand hat eine neuere Version veröffentlicht.';

  @override
  String get errorDisabled =>
      'Diese Funktion ist auf dieser Website ausgeschaltet.';

  @override
  String errorServer(String id) {
    return 'Die Website hatte ein Problem. Anfrage-ID: $id';
  }

  @override
  String get errorUnknown => 'Etwas ist schiefgelaufen.';

  @override
  String get offlineBanner => 'Offline – gespeicherte Inhalte werden angezeigt';

  @override
  String updatedAgo(String time) {
    return 'Aktualisiert $time';
  }

  @override
  String get emptyHome => 'Hier ist noch nichts veröffentlicht.';

  @override
  String get emptyChildren => 'Dieser Eintrag hat keine Unterelemente.';

  @override
  String emptySearch(String query) {
    return 'Keine Ergebnisse für „$query“.';
  }

  @override
  String get emptyBookmarks =>
      'Noch keine Lesezeichen. Tippen Sie auf einer Seite auf das Lesezeichen-Symbol, um sie hier zu behalten.';

  @override
  String get emptyOffline => 'Nichts für das Offline-Lesen gespeichert.';

  @override
  String get emptyDrafts => 'Keine Entwürfe. Beginnen Sie mit Erstellen.';

  @override
  String get emptyNotifications => 'Sie sind auf dem neuesten Stand.';

  @override
  String get emptyApprovals => 'Nichts wartet auf Freigabe.';

  @override
  String get noSites =>
      'Fügen Sie eine Exponential-Website hinzu, um zu beginnen.';

  @override
  String get searchHint => 'Diese Website durchsuchen';

  @override
  String get searchRecent => 'Letzte Suchen';

  @override
  String get searchClearRecent => 'Leeren';

  @override
  String get searchOfflineNote =>
      'Offline: nur gespeicherte Inhalte werden durchsucht.';

  @override
  String get searchAllClasses => 'Alle';

  @override
  String get savedBookmarks => 'Lesezeichen';

  @override
  String get savedOffline => 'Offline';

  @override
  String contentPublished(String date) {
    return 'Veröffentlicht $date';
  }

  @override
  String get contentLanguage => 'Sprache';

  @override
  String get contentChildren => 'In diesem Bereich';

  @override
  String contentImageCount(int index, int count) {
    return 'Bild $index von $count';
  }

  @override
  String get contentOpenFile => 'Datei öffnen';

  @override
  String get contentHidden => 'Verborgen';

  @override
  String get breadcrumbLabel => 'Navigationspfad';

  @override
  String get sitesTitle => 'Websites';

  @override
  String get siteSwitch => 'Website wechseln';

  @override
  String get siteAddTitle => 'Exponential-Website hinzufügen';

  @override
  String get siteAddHint => 'Adresse, z. B. www.example.com';

  @override
  String get siteAddCheck => 'Prüfen';

  @override
  String siteAddFound(String name) {
    return '„$name“ gefunden. Hinzufügen?';
  }

  @override
  String get siteErrorHttps => 'Nur https://-Adressen werden unterstützt.';

  @override
  String get siteErrorNotExponential =>
      'Diese Adresse ist keine Exponential-Website mit eingeschaltetem API.';

  @override
  String get siteErrorDisabled => 'Die API der Website ist ausgeschaltet.';

  @override
  String signInTitle(String site) {
    return 'Bei $site anmelden';
  }

  @override
  String get signInBody =>
      'Sie melden sich auf der Seite der Website an. Die App sieht Ihr Passwort nie.';

  @override
  String get signInApiKey =>
      'Stattdessen einen persönlichen API-Schlüssel verwenden';

  @override
  String get signInApiKeyHint => 'expk_…';

  @override
  String signedInAs(String name) {
    return 'Angemeldet als $name';
  }

  @override
  String get notSignedIn => 'Nicht angemeldet';

  @override
  String get settingsAppearance => 'Darstellung';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Hell';

  @override
  String get settingsThemeDark => 'Dunkel';

  @override
  String get settingsHighContrast => 'Hoher Kontrast';

  @override
  String get settingsLanguage => 'Sprache';

  @override
  String get settingsLanguageSystem => 'Systemsprache';

  @override
  String get settingsTextSize => 'Textgröße';

  @override
  String get settingsOffline => 'Offline-Speicher';

  @override
  String settingsOfflineUsed(String used, String limit) {
    return '$used von $limit belegt';
  }

  @override
  String get settingsOfflineClear => 'Offline-Daten löschen';

  @override
  String get settingsDataSaver => 'Datensparmodus (keine Bilder im Mobilfunk)';

  @override
  String get settingsAccount => 'Konto';

  @override
  String get settingsAbout => 'Über';

  @override
  String get settingsLicenses => 'Lizenzen';

  @override
  String get settingsSource => 'Quellcode';

  @override
  String get settingsPrivacy => 'Datenschutz: Diese App erhebt keine Daten.';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String editorNewTitle(String className) {
    return 'Neu: $className';
  }

  @override
  String get editorPickParent => 'Wo soll es hin?';

  @override
  String get editorPickClass => 'Was möchten Sie erstellen?';

  @override
  String get editorPickHere => 'Diesen Ort wählen';

  @override
  String get editorSaveDraft => 'Entwurf speichern';

  @override
  String get editorPreview => 'Vorschau';

  @override
  String get editorPublish => 'Veröffentlichen';

  @override
  String get editorDiscard => 'Entwurf verwerfen';

  @override
  String get editorDiscardConfirm =>
      'Diesen Entwurf verwerfen? Das kann nicht rückgängig gemacht werden.';

  @override
  String get editorDiscardUnavailable =>
      'Diese Website lässt Apps keine Entwürfe verwerfen, daher bleibt der Entwurf auf der Website. Sie können ihn dort entfernen.';

  @override
  String get editorSaved => 'Entwurf gespeichert';

  @override
  String get editorSavedOffline =>
      'Auf diesem Gerät gespeichert. Wird gesendet, sobald Sie online sind.';

  @override
  String get editorPublished => 'Veröffentlicht';

  @override
  String get editorPending => 'Zur Freigabe gesendet';

  @override
  String get editorCancelled =>
      'Ein Workflow hat das Veröffentlichen gestoppt. Nichts wurde geändert.';

  @override
  String get editorConflictTitle => 'Neuere Version veröffentlicht';

  @override
  String get editorConflictBody =>
      'Während Sie bearbeitet haben, wurde eine neuere Version veröffentlicht.';

  @override
  String get editorConflictReload => 'Neu laden';

  @override
  String get editorConflictPublishAnyway => 'Trotzdem veröffentlichen';

  @override
  String get editorRequired => 'Pflichtfeld';

  @override
  String editorFieldRequired(String field) {
    return '$field ist ein Pflichtfeld.';
  }

  @override
  String get editorGenericField =>
      'Dieses Feld kann auf der Website bearbeitet werden.';

  @override
  String get editorEditOnWebsite => 'Auf der Website bearbeiten';

  @override
  String get editorPickImage => 'Bild wählen';

  @override
  String get editorTakePhoto => 'Foto aufnehmen';

  @override
  String get editorPickFile => 'Datei wählen';

  @override
  String get editorRemoveFile => 'Entfernen';

  @override
  String get editorAltText => 'Alternativtext (Bild beschreiben)';

  @override
  String get editorAltRequired =>
      'Beschreiben Sie das Bild für Menschen, die es nicht sehen können, oder markieren Sie es als dekorativ.';

  @override
  String get editorDecorative => 'Dekoratives Bild';

  @override
  String get editorPickContent => 'Inhalt wählen';

  @override
  String get editorAddRow => 'Hinzufügen';

  @override
  String get editorLinkLabel => 'Linktext';

  @override
  String editorLocked(String name) {
    return '$name bearbeitet diesen Inhalt. Sie können ihn lesen, aber jetzt nicht ändern.';
  }

  @override
  String get editorLanguage => 'Sprache';

  @override
  String get editorRichBold => 'Fett';

  @override
  String get editorRichItalic => 'Kursiv';

  @override
  String get editorRichHeading => 'Überschrift';

  @override
  String get editorRichList => 'Aufzählung';

  @override
  String get editorRichNumbered => 'Nummerierte Liste';

  @override
  String get editorRichLink => 'Link';

  @override
  String get editorRichQuote => 'Zitat';

  @override
  String get editorRichHelp =>
      'Absätze; **fett**, *kursiv*, ## Überschrift, - Liste, 1. Liste, > Zitat, [Text](https://…)';

  @override
  String get editorPendingSave => 'Wartet auf Versand';

  @override
  String get editorLocalOnly => 'Noch nicht auf der Website';

  @override
  String get mediaTitle => 'Bilder hochladen';

  @override
  String get mediaFolder => 'Ordner';

  @override
  String get mediaChooseFolder => 'Ordner wählen';

  @override
  String get mediaUpload => 'Hochladen';

  @override
  String get mediaUploaded => 'Hochgeladen';

  @override
  String get mediaFailed => 'Fehlgeschlagen';

  @override
  String get mediaName => 'Name';

  @override
  String get locationsMain => 'Hauptort';

  @override
  String get locationsAdd => 'Ort hinzufügen';

  @override
  String get locationsMove => 'Verschieben';

  @override
  String get locationsHide => 'Verbergen';

  @override
  String get locationsReveal => 'Anzeigen';

  @override
  String get locationsTrash => 'In den Papierkorb';

  @override
  String get locationsTrashConfirm =>
      'Diesen Ort in den Papierkorb verschieben?';

  @override
  String get translationsTranslate => 'Übersetzen';

  @override
  String get translationsInto => 'Übersetzen in';

  @override
  String get versionsTitle => 'Versionsverlauf';

  @override
  String get versionsCompare => 'Vergleichen';

  @override
  String get versionsRestore => 'Als neuen Entwurf wiederherstellen';

  @override
  String versionsNumber(int number) {
    return 'Version $number';
  }

  @override
  String get versionsSelectTwo => 'Wählen Sie zwei Versionen zum Vergleichen.';

  @override
  String get versionsUnchanged => 'Unverändert';

  @override
  String get statusDraft => 'Entwurf';

  @override
  String get statusPublished => 'Veröffentlicht';

  @override
  String get statusPending => 'Ausstehend';

  @override
  String get statusArchived => 'Archiviert';

  @override
  String get statusRejected => 'Abgelehnt';

  @override
  String get featureOffTitle => 'Auf dieser Website nicht verfügbar';

  @override
  String featureOffBody(String setting) {
    return 'Die Administration der Website kann es einschalten: $setting';
  }

  @override
  String get dashboardHealth => 'Systemzustand';

  @override
  String get dashboardWaiting => 'Wartet auf Sie';

  @override
  String get dashboardUnread => 'Ungelesen';

  @override
  String get dashboardPublished => 'Diese Woche veröffentlicht';

  @override
  String get dashboardPopular => 'Meistgelesen';

  @override
  String get dashboardCache => 'Cache';

  @override
  String get healthOk => 'Alle Systeme normal';

  @override
  String get healthProblem => 'Benötigt Aufmerksamkeit';

  @override
  String get approvalsApprove => 'Freigeben';

  @override
  String get approvalsReject => 'Ablehnen';

  @override
  String get approvalsComment => 'Kommentar';

  @override
  String get approvalsCommentHint => 'Optionaler Kommentar';

  @override
  String get approvalsDone => 'Entscheidung gesendet';

  @override
  String get notificationsMarkAllRead => 'Alle als gelesen markieren';

  @override
  String get notificationsMarkRead => 'Als gelesen markieren';

  @override
  String get notificationsDismiss => 'Verwerfen';

  @override
  String get notificationsUnreadOnly => 'Nur ungelesene';

  @override
  String get usersSearchHint => 'Benutzer suchen';

  @override
  String get usersGroups => 'Gruppen';

  @override
  String get usersEnabled => 'Aktiv';

  @override
  String get usersDisabled => 'Deaktiviert';

  @override
  String get cachePurgeAll => 'Gesamten Website-Cache leeren';

  @override
  String get cachePurgeSubtree => 'Einen Teilbaum leeren';

  @override
  String get cachePurgeTags => 'Cache-Tags leeren';

  @override
  String get cachePurgeTagsHint => 'Tags, kommagetrennt (c57, l89)';

  @override
  String cachePurgeConfirm(String what) {
    return 'Leeren: $what?';
  }

  @override
  String get cachePurged => 'Cache geleert';

  @override
  String get systemVersion => 'Kernel';

  @override
  String get systemApi => 'API';

  @override
  String get systemSchema => 'Schema-Hash';

  @override
  String get systemSiteaccess => 'Siteaccess';

  @override
  String get systemLanguages => 'Sprachen';

  @override
  String get systemFeatureSets => 'Eingeschaltete Feature-Sets';

  @override
  String get systemNone => 'Keine';

  @override
  String get systemChecks => 'Prüfungen';

  @override
  String get systemCopy => 'Diagnosezusammenfassung kopieren';

  @override
  String get systemCopied => 'Zusammenfassung kopiert';
}
