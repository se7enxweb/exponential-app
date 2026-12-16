// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The app shell (docs/spec.md section 3): a sidebar with the site switcher, the mode switcher and the destinations of
// the current mode; pages open as columns (list and detail side by side on wide windows, one column on narrow ones).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "pages"
import "components"

Kirigami.ApplicationWindow {
    id: root

    title: Sites.currentSite.name ? i18nc("@title:window %1 site name, %2 app name", "%1 – %2", Sites.currentSite.name, App.name) : App.name
    minimumWidth: Kirigami.Units.gridUnit * 22
    minimumHeight: Kirigami.Units.gridUnit * 22
    width: Kirigami.Units.gridUnit * 64
    height: Kirigami.Units.gridUnit * 42

    // Reader | Editor | Admin: only the modes the user has on this site (spec 2)
    property string mode: "reader"
    readonly property var availableModes: {
        const m = [];
        if (App.readerMode) m.push("reader");
        if (Caps.editorAvailable) m.push("editor");
        if (Caps.adminAvailable) m.push("admin");
        return m;
    }
    onAvailableModesChanged: {
        if (availableModes.indexOf(mode) < 0 && availableModes.length > 0)
            setMode(availableModes[0], false);
    }

    function setMode(m, open) {
        if (availableModes.indexOf(m) < 0)
            return;
        mode = m;
        Sites.setLastMode(Sites.currentSiteId, m);
        if (open !== false)
            openStart();
    }

    function openStart() {
        if (mode === "editor")
            showPage(draftsPage, {});
        else if (mode === "admin")
            showPage(dashboardPage, {});
        else
            showPage(homePage, {});
    }

    // Replaces the columns with one page (a destination of the sidebar).
    function showPage(component, props) {
        pageStack.clear();
        pageStack.push(component, props || {});
    }

    // Opens a page next to the given one (list -> detail), replacing what was right of it.
    function pushPage(component, props, fromPage) {
        if (fromPage && pageStack.items.indexOf(fromPage) >= 0)
            pageStack.pop(fromPage);
        return pageStack.push(component, props || {});
    }

    function openLocation(locationId, fromPage) { pushPage(contentPage, { locationId: locationId }, fromPage); }
    function openContent(contentId, fromPage) { pushPage(contentPage, { contentId: contentId }, fromPage); }
    function openBrowse(locationId, fromPage) { pushPage(browsePage, { locationId: locationId }, fromPage); }
    function openEdit(props, fromPage) {
        if (!Caps.editorAvailable) {
            showPassiveNotification(i18nc("@info", "Sign in with an account that may edit to change content."));
            return;
        }
        pushPage(editPage, props, fromPage);
    }
    function openPage(name, props, fromPage) { pushPage(pages[name], props, fromPage); }
    function openLink(url) {
        const route = Repo.routeForLink(url);
        if (route !== "")
            navigate(App.parseRoute(route));
        else
            App.openExternal(url);
    }

    // Routes and deep links of spec 3.3
    function navigate(r) {
        switch (r.screen) {
        case "home": setMode("reader", false); showPage(homePage, {}); break;
        case "site": Sites.currentSiteId = r.siteId; break;
        case "browse": setMode("reader", false); showPage(browsePage, { locationId: r.locationId || Caps.rootLocationId }); break;
        case "signin": if (!Auth.signedIn) signIn(); break;
        case "media": setMode("editor", false); showPage(mediaPage, {}); break;
        case "location": setMode("reader", false); showPage(contentPage, { locationId: r.locationId }); break;
        case "content": setMode("reader", false); showPage(contentPage, { contentId: r.contentId }); break;
        case "path": setMode("reader", false); showPage(contentPage, { path: r.path }); break;
        case "search": setMode("reader", false); showPage(searchPage, { initialText: r.q || "", initialClasses: r.classes || [] }); break;
        case "saved": setMode("reader", false); showPage(savedPage, {}); break;
        case "drafts": setMode("editor", false); showPage(draftsPage, {}); break;
        case "create": setMode("editor", false); showPage(createPage, { parentLocationId: r.parentLocationId || 0, preselectedClass: r.classIdentifier || "" }); break;
        case "edit": setMode("editor", false); showPage(editPage, { contentId: r.contentId, version: r.version, language: r.language || "" }); break;
        case "admin": setMode("admin", false); showPage(dashboardPage, {}); break;
        case "notifications": setMode("admin", false); showPage(notificationsPage, {}); break;
        case "cache": setMode("admin", false); showPage(cachePage, {}); break;
        case "system": setMode("admin", false); showPage(systemPage, {}); break;
        case "settings": showPage(settingsPage, {}); break;
        case "about": showPage(aboutPage, {}); break;
        case "approvals":
        case "users":
        case "versions":
        case "locations":
        case "translations":
            showPassiveNotification(i18nc("@info", "This screen is not in the desktop app yet. Open it on the website."));
            break;
        default:
            break;
        }
    }

    Connections {
        target: App
        function onNavigate(route) { root.navigate(route); }
    }
    Connections {
        target: Sites
        function onCurrentSiteChanged() {
            root.mode = Sites.lastMode(Sites.currentSiteId);
            root.openStart();
        }
    }
    Connections {
        target: Auth
        function onSignInFailed(kind, detail) {
            signInDialog.close();
            root.showPassiveNotification(App.signInFailedMessage(kind, detail), "long");
        }
        function onSignedInTo(siteId) {
            if (siteId === Sites.currentSiteId && signInDialog.visible) {
                signInDialog.close();
                root.showPassiveNotification(i18nc("@info", "Signed in to %1.", Sites.currentSite.name));
            }
        }
        function onSignedOutOf(siteId) {
            if (siteId === Sites.currentSiteId)
                root.showPassiveNotification(i18nc("@info", "Signed out. You can keep reading."));
        }
    }
    Connections {
        target: Uploads
        function onUploaded(name, nodeId) { root.showPassiveNotification(i18nc("@info", "Uploaded “%1”.", name)); }
    }

    // Keyboard (spec 12): / search, Esc back, F5 refresh
    Shortcut {
        sequences: ["/", StandardKey.Find]
        enabled: App.readerMode && !(root.activeFocusItem && root.activeFocusItem.hasOwnProperty("cursorPosition"))
        onActivated: root.navigate({ screen: "search" })
    }
    Shortcut {
        sequence: "Esc"
        enabled: pageStack.depth > 1 && !(pageStack.currentItem && pageStack.currentItem.blocksEscape === true)
        onActivated: pageStack.goBack()
    }
    Shortcut {
        // F1: the documentation of doc.exponential.earth (spec S2, "in three places")
        sequences: [StandardKey.HelpContents]
        onActivated: App.openExternal(App.support.docsUrl)
    }
    Shortcut {
        sequences: [StandardKey.Preferences]
        onActivated: root.navigate({ screen: "settings" })
    }
    Shortcut {
        sequences: [StandardKey.Refresh]
        onActivated: if (pageStack.currentItem && pageStack.currentItem.refresh) pageStack.currentItem.refresh()
    }

    pageStack.initialPage: homePage
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.ToolBar
    pageStack.globalToolBar.showNavigationButtons: Kirigami.ApplicationHeaderStyle.ShowBackButton
    pageStack.defaultColumnWidth: Kirigami.Units.gridUnit * 24
    pageStack.columnView.columnResizeMode: root.wideScreen ? Kirigami.ColumnView.DynamicColumns : Kirigami.ColumnView.SingleColumn

    header: Kirigami.InlineMessage {
        // "Offline – showing saved content" (spec 8)
        position: Kirigami.InlineMessage.Position.Header
        type: Kirigami.MessageType.Warning
        visible: !Repo.online
        icon.name: "network-disconnect"
        text: i18nc("@info", "Offline – showing saved content")
        actions: Kirigami.Action {
            text: i18nc("@action:button", "Try again")
            icon.name: "view-refresh"
            onTriggered: if (pageStack.currentItem && pageStack.currentItem.refresh) pageStack.currentItem.refresh()
        }
    }

    globalDrawer: AppDrawer {
        appWindow: root
    }

    SignInDialog { id: signInDialog }
    AddSiteDialog { id: addSiteDialog }

    function signIn() { signInDialog.open(); }
    function addSite() { addSiteDialog.open(); }

    Component { id: homePage; HomePage {} }
    Component { id: browsePage; BrowsePage {} }
    Component { id: contentPage; ContentPage {} }
    Component { id: searchPage; SearchPage {} }
    Component { id: savedPage; SavedPage {} }
    Component { id: draftsPage; DraftsPage {} }
    Component { id: createPage; CreatePage {} }
    Component { id: editPage; EditPage {} }
    Component { id: mediaPage; MediaPage {} }
    Component { id: dashboardPage; DashboardPage {} }
    Component { id: notificationsPage; NotificationsPage {} }
    Component { id: cachePage; CachePage {} }
    Component { id: systemPage; SystemPage {} }
    Component { id: settingsPage; SettingsPage {} }
    Component { id: aboutPage; AboutPage {} }

    readonly property var pages: ({
        home: homePage, browse: browsePage, content: contentPage, search: searchPage, saved: savedPage,
        drafts: draftsPage, create: createPage, edit: editPage, media: mediaPage,
        dashboard: dashboardPage, notifications: notificationsPage, cache: cachePage, system: systemPage,
        settings: settingsPage, about: aboutPage
    })

    Component.onCompleted: {
        mode = Sites.lastMode(Sites.currentSiteId);
        if (availableModes.indexOf(mode) < 0)
            mode = availableModes.length ? availableModes[0] : "reader";
        if (mode !== "reader")
            Qt.callLater(openStart);
    }
}
