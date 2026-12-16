// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// R5 Saved: bookmarks (local) and the items saved for offline reading, with their size.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property int tab: App.bookmarksFeature ? 0 : 1
    title: i18nc("@title", "Saved")

    function refresh() { Repo.refreshPinned(); }

    actions: [
        Kirigami.Action {
            icon.name: "view-refresh"
            text: i18nc("@action:button", "Refresh All")
            visible: page.tab === 1 && Repo.pinnedItems.length > 0
            onTriggered: Repo.refreshPinned()
        }
    ]

    header: QQC2.TabBar {
        visible: App.bookmarksFeature && App.offlineFeature
        currentIndex: page.tab
        onCurrentIndexChanged: page.tab = currentIndex
        QQC2.TabButton { text: i18nc("@title:tab", "Bookmarks") }
        QQC2.TabButton { text: i18nc("@title:tab", "Offline") }
    }

    ListView {
        id: list
        model: page.tab === 0 ? Bookmarks : Repo.pinnedItems
        Accessible.name: page.tab === 0 ? i18nc("@title:tab", "Bookmarks") : i18nc("@title:tab", "Offline")

        delegate: QQC2.ItemDelegate {
            id: row
            required property var model
            required property int index
            readonly property var entry: page.tab === 0 ? model : model.modelData
            width: ListView.view.width
            Accessible.name: entry.name
            onClicked: applicationWindow().openLocation(page.tab === 0 ? entry.locationId : entry.location.id, page)
            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: page.tab === 0 ? "bookmarks" : "emblem-downloads"
                    implicitWidth: Kirigami.Units.iconSizes.medium
                    implicitHeight: implicitWidth
                    Accessible.ignored: true
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    QQC2.Label { text: row.entry.name; elide: Text.ElideRight; Layout.fillWidth: true }
                    QQC2.Label {
                        text: page.tab === 0 ? row.entry.className
                            : [row.entry.className, Repo.formatBytes(row.entry.bytes || 0),
                               row.entry.fetchedAt ? i18nc("@info %1 relative time", "updated %1", Repo.relativeTime(row.entry.fetchedAt)) : ""].filter(s => s).join(" · ")
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.disabledTextColor
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                QQC2.ToolButton {
                    icon.name: "edit-delete-remove"
                    text: page.tab === 0 ? i18nc("@action:button", "Remove bookmark") : i18nc("@action:button", "Remove offline copy")
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: text
                    onClicked: page.tab === 0 ? Bookmarks.remove(row.entry.contentId) : Repo.setPinned(row.entry.location.id, false)
                }
            }
        }

        footer: QQC2.Label {
            width: list.width
            visible: page.tab === 1
            padding: Kirigami.Units.largeSpacing
            horizontalAlignment: Text.AlignHCenter
            color: Kirigami.Theme.disabledTextColor
            text: i18nc("@info %1 size, %2 size", "%1 stored on this computer for this site (limit %2)", Repo.formatBytes(Repo.offlineBytes),
                        Repo.formatBytes(Repo.offlineLimitMb * 1024 * 1024))
        }

        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: list.count === 0
            icon.name: page.tab === 0 ? "bookmarks" : "emblem-downloads"
            text: page.tab === 0 ? i18nc("@info:placeholder", "No bookmarks yet") : i18nc("@info:placeholder", "Nothing saved for offline reading")
            explanation: page.tab === 0 ? i18nc("@info", "Bookmark content to find it here again.")
                                        : i18nc("@info", "Use “Save Offline” on a page to read it without a connection.")
        }
    }
}
