// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A3 Notifications: the list (all or unread), mark read, mark all read, dismiss.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property bool unreadOnly: false
    property Query list: Repo.operation("GET", "/notifications/notifications", { state: unreadOnly ? "unread" : "", limit: 50 })
    readonly property var items: list.data ? (list.data.items || []) : []

    title: i18nc("@title", "Notifications")
    function refresh() { list.refresh(); }
    function act(method, path, body) {
        const q = Repo.operation(method, path, {}, body || {});
        q.finished.connect(ok => {
            if (!ok) applicationWindow().showPassiveNotification(App.errorMessage(q.error));
            page.refresh();
        });
    }

    actions: [
        Kirigami.Action {
            icon.name: "mail-mark-read"
            text: i18nc("@action:button", "Mark All Read")
            enabled: page.items.some(n => !n.read)
            onTriggered: page.act("POST", "/notifications/read-all")
        },
        Kirigami.Action {
            icon.name: "view-filter"
            text: i18nc("@action:button", "Unread Only")
            checkable: true
            checked: page.unreadOnly
            onTriggered: page.unreadOnly = !page.unreadOnly
        }
    ]

    ListView {
        id: view
        model: page.items
        Accessible.name: page.title
        delegate: QQC2.ItemDelegate {
            id: row
            required property var modelData
            width: ListView.view.width
            Accessible.name: (modelData.read ? "" : i18nc("@info accessible", "Unread") + ", ") + (modelData.title || modelData.label || "")
            onClicked: {
                if (!modelData.read) page.act("POST", "/notifications/notifications/" + modelData.id + "/read", { read: true });
                if (modelData.url) applicationWindow().openLink(modelData.url);
            }
            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Rectangle {
                    implicitWidth: Kirigami.Units.smallSpacing * 2
                    implicitHeight: implicitWidth
                    radius: width / 2
                    color: row.modelData.read ? "transparent" : App.brandColor
                    Accessible.ignored: true
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    QQC2.Label {
                        text: row.modelData.title || row.modelData.label || row.modelData.type
                        font.weight: row.modelData.read ? Font.Normal : Font.DemiBold
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    QQC2.Label {
                        visible: !!row.modelData.text
                        text: row.modelData.text || ""
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    QQC2.Label {
                        text: Repo.formatDate(row.modelData.created || "", true)
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.disabledTextColor
                    }
                }
                QQC2.ToolButton {
                    icon.name: row.modelData.read ? "mail-mark-unread" : "mail-mark-read"
                    text: row.modelData.read ? i18nc("@action:button", "Mark unread") : i18nc("@action:button", "Mark read")
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: text
                    onClicked: page.act("POST", "/notifications/notifications/" + row.modelData.id + "/read", { read: !row.modelData.read })
                }
                QQC2.ToolButton {
                    icon.name: "edit-delete"
                    text: i18nc("@action:button", "Dismiss")
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: text
                    onClicked: page.act("DELETE", "/notifications/notifications/" + row.modelData.id)
                }
            }
        }

        StatusView {
            anchors.fill: parent
            loading: page.list.loading
            hasData: view.count > 0
            error: page.list.error
            emptyIcon: "notifications"
            emptyText: page.unreadOnly ? i18nc("@info:placeholder", "No unread notifications") : i18nc("@info:placeholder", "No notifications")
            onRetry: page.refresh()
        }
        FeatureOffCard {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: page.list.error.kind === "disabled" || (page.list.error.kind === "notFound" && !(Caps.sets.indexOf("notifications") >= 0))
            set: "notifications"
        }
    }
}
