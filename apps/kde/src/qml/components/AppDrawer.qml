// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The sidebar: the current site (switcher), the modes the user has, the destinations of the mode, then the account
// and the settings. A real sidebar on wide windows, a drawer on narrow ones.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

Kirigami.GlobalDrawer {
    id: drawer

    required property var appWindow
    readonly property string mode: appWindow.mode

    modal: !appWindow.wideScreen
    collapsible: !modal
    showHeaderWhenCollapsed: true
    width: Kirigami.Units.gridUnit * 15
    handleVisible: modal

    header: ColumnLayout {
        spacing: Kirigami.Units.smallSpacing

        // Site switcher (spec 3.1): the logo/avatar of the current site; the menu lists all sites
        QQC2.ToolButton {
            id: siteButton
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            implicitHeight: Kirigami.Units.gridUnit * 3
            Accessible.name: i18nc("@action:button %1 site", "Site: %1. Switch site", Sites.currentSite.name || "")
            onClicked: siteMenu.popup(siteButton, 0, siteButton.height)

            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                SiteAvatar {
                    name: Sites.currentSite.name || App.name
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                }
                ColumnLayout {
                    spacing: 0
                    visible: !drawer.collapsed
                    Layout.fillWidth: true
                    QQC2.Label {
                        text: Sites.currentSite.name || App.name
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    QQC2.Label {
                        text: Auth.signedIn
                            ? (Caps.currentUser.name ? i18nc("@info:status", "Signed in as %1", Caps.currentUser.name) : i18nc("@info:status", "Signed in"))
                            : Sites.currentSite.host || ""
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.disabledTextColor
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                Kirigami.Icon {
                    source: "arrow-down"
                    visible: !drawer.collapsed
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: Kirigami.Units.iconSizes.small
                }
            }
        }

        QQC2.Menu {
            id: siteMenu
            Instantiator {
                model: Sites
                delegate: QQC2.MenuItem {
                    required property string siteId
                    required property string name
                    required property string host
                    required property bool isCurrent
                    text: name
                    checkable: true
                    checked: isCurrent
                    QQC2.ToolTip.text: host
                    onTriggered: Sites.currentSiteId = siteId
                }
                onObjectAdded: (index, object) => siteMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => siteMenu.removeItem(object)
            }
            QQC2.MenuSeparator {}
            QQC2.MenuItem {
                text: i18nc("@action:inmenu", "Add Site…")
                icon.name: "list-add"
                enabled: Sites.allowUserSites
                visible: Sites.allowUserSites
                onTriggered: drawer.appWindow.addSite()
            }
            QQC2.MenuItem {
                text: i18nc("@action:inmenu", "Manage Sites…")
                icon.name: "configure"
                onTriggered: drawer.appWindow.navigate({ screen: "settings" })
            }
        }

        // Mode switcher (spec 2): only the modes the user has
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.smallSpacing
            Layout.rightMargin: Kirigami.Units.smallSpacing
            visible: drawer.appWindow.availableModes.length > 1 && !drawer.collapsed
            spacing: 0

            QQC2.ButtonGroup { id: modeGroup }
            Repeater {
                model: drawer.appWindow.availableModes
                delegate: QQC2.Button {
                    required property string modelData
                    Layout.fillWidth: true
                    checkable: true
                    checked: drawer.mode === modelData
                    QQC2.ButtonGroup.group: modeGroup
                    text: modelData === "reader" ? i18nc("@option:radio mode", "Read")
                        : modelData === "editor" ? i18nc("@option:radio mode", "Edit") : i18nc("@option:radio mode", "Admin")
                    Accessible.name: modelData === "reader" ? i18nc("@option:radio", "Reader mode")
                        : modelData === "editor" ? i18nc("@option:radio", "Editor mode") : i18nc("@option:radio", "Admin mode")
                    onClicked: drawer.appWindow.setMode(modelData)
                }
            }
        }
    }

    actions: drawer.mode === "editor" ? editorActions : drawer.mode === "admin" ? adminActions : readerActions

    readonly property list<Kirigami.Action> readerActions: [
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Home")
            icon.name: "go-home"
            onTriggered: drawer.appWindow.navigate({ screen: "home" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Browse")
            icon.name: "folder"
            onTriggered: drawer.appWindow.navigate({ screen: "browse", locationId: Caps.rootLocationId })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Search")
            icon.name: "search"
            onTriggered: drawer.appWindow.navigate({ screen: "search" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Saved")
            icon.name: "bookmarks"
            visible: App.bookmarksFeature || App.offlineFeature
            onTriggered: drawer.appWindow.navigate({ screen: "saved" })
        }
    ]

    readonly property list<Kirigami.Action> editorActions: [
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "My Drafts")
            icon.name: "document-edit"
            onTriggered: drawer.appWindow.navigate({ screen: "drafts" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Create")
            icon.name: "document-new"
            onTriggered: drawer.appWindow.navigate({ screen: "create" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Media")
            icon.name: "insert-image"
            onTriggered: drawer.appWindow.navigate({ screen: "media" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Browse")
            icon.name: "folder"
            onTriggered: drawer.appWindow.showPage(drawer.appWindow.pages.browse, { locationId: Caps.rootLocationId })
        }
    ]

    readonly property list<Kirigami.Action> adminActions: [
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Dashboard")
            icon.name: "dashboard-show"
            onTriggered: drawer.appWindow.navigate({ screen: "admin" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Notifications")
            icon.name: "notifications"
            visible: (Caps.sets.indexOf("notifications") >= 0)
            onTriggered: drawer.appWindow.navigate({ screen: "notifications" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "Cache")
            icon.name: "edit-clear-all"
            visible: (Caps.sets.indexOf("cache") >= 0)
            onTriggered: drawer.appWindow.navigate({ screen: "cache" })
        },
        Kirigami.Action {
            text: i18nc("@action:button sidebar", "System")
            icon.name: "computer"
            onTriggered: drawer.appWindow.navigate({ screen: "system" })
        }
    ]

    footer: ColumnLayout {
        spacing: 0
        Kirigami.Separator { Layout.fillWidth: true }
        QQC2.ItemDelegate {
            Layout.fillWidth: true
            visible: !Auth.signedIn
            icon.name: "user-identity"
            text: drawer.collapsed ? "" : i18nc("@action:button", "Sign In")
            Accessible.name: i18nc("@action:button", "Sign In")
            QQC2.ToolTip.visible: drawer.collapsed && hovered
            QQC2.ToolTip.text: Accessible.name
            onClicked: drawer.appWindow.signIn()
        }
        QQC2.ItemDelegate {
            objectName: "menu-docs"
            readonly property string url: App.support.docsUrl
            Layout.fillWidth: true
            icon.name: "documentation"
            text: drawer.collapsed ? "" : i18nc("@action:button", "Documentation")
            Accessible.name: i18nc("@action:button", "Documentation (F1)")
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: url + " (F1)"
            onClicked: App.openExternal(url)
        }
        QQC2.ItemDelegate {
            Layout.fillWidth: true
            icon.name: "help-about"
            text: drawer.collapsed ? "" : i18nc("@action:button", "About %1", App.name)
            Accessible.name: i18nc("@action:button", "About %1", App.name)
            QQC2.ToolTip.visible: drawer.collapsed && hovered
            QQC2.ToolTip.text: Accessible.name
            onClicked: drawer.appWindow.navigate({ screen: "about" })
        }
        QQC2.ItemDelegate {
            Layout.fillWidth: true
            icon.name: "settings-configure"
            text: drawer.collapsed ? "" : i18nc("@action:button", "Settings")
            Accessible.name: i18nc("@action:button", "Settings")
            QQC2.ToolTip.visible: drawer.collapsed && hovered
            QQC2.ToolTip.text: Accessible.name
            onClicked: drawer.appWindow.navigate({ screen: "settings" })
        }
    }
}
