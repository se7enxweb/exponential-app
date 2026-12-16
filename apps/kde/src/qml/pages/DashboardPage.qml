// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A1 Dashboard: a tile per switched-on feature set (health, notifications, approvals, cache, publishing); each opens
// its screen. Refreshed every 60 s while visible.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    title: i18nc("@title", "Dashboard")
    property Query health: (Caps.sets.indexOf("health") >= 0) ? Repo.operation("GET", "/health/status") : null
    property Query unread: (Caps.sets.indexOf("notifications") >= 0) ? Repo.operation("GET", "/notifications/unread-count") : null
    property Query inbox: (Caps.sets.indexOf("editorial") >= 0) ? Repo.operation("GET", "/editorial/inbox", { role: "approver", limit: 1 }) : null
    property Query cache: (Caps.sets.indexOf("cache") >= 0) ? Repo.operation("GET", "/cache/status") : null
    property Query publishing: (Caps.sets.indexOf("analytics") >= 0)
        ? Repo.operation("GET", "/analytics/publishing", { from: new Date(Date.now() - 7 * 86400000).toISOString().slice(0, 10), to: new Date().toISOString().slice(0, 10) })
        : null

    function refresh() {
        for (const q of [health, unread, inbox, cache, publishing])
            if (q) q.refresh();
        Caps.refresh();
    }

    Timer {
        interval: 60000
        repeat: true
        running: page.visible && Qt.application.state === Qt.ApplicationActive
        onTriggered: page.refresh()
    }

    actions: [
        Kirigami.Action {
            icon.name: "view-refresh"
            text: i18nc("@action:button", "Refresh")
            onTriggered: page.refresh()
        }
    ]

    component Tile: Kirigami.Card {
        id: tile
        property string iconName
        property string label
        property string value
        property string detail
        property bool good: true
        property bool loading: false
        signal open()
        showClickFeedback: true
        Accessible.name: label + ": " + value + (detail ? ", " + detail : "")
        onClicked: open()
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            RowLayout {
                Kirigami.Icon { source: tile.iconName; implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth }
                QQC2.Label { text: tile.label; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                QQC2.BusyIndicator { visible: tile.loading; running: visible; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
            }
            Kirigami.Heading {
                level: 1
                text: tile.value
                color: tile.good ? Kirigami.Theme.textColor : Kirigami.Theme.negativeTextColor
            }
            QQC2.Label {
                text: tile.detail
                visible: text !== ""
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        }
    }

    ColumnLayout {
        Kirigami.CardsLayout {
            Layout.fillWidth: true
            maximumColumns: 3

            Tile {
                visible: page.health !== null
                iconName: "computer"
                label: i18nc("@title tile", "System Health")
                loading: page.health ? page.health.loading : false
                readonly property var d: page.health && page.health.data ? page.health.data : null
                readonly property var failed: d && d.checks ? d.checks.filter(c => c.ok === false) : []
                good: d ? d.status === "ok" && failed.length === 0 : !(page.health && page.health.hasError)
                value: d ? (good ? i18nc("@info:status", "All good") : i18nc("@info:status", "Needs attention"))
                         : (page.health && page.health.hasError ? App.errorTitle(page.health.error) : "…")
                detail: d ? (failed.length ? failed.map(c => c.name).join(", ") : "Exponential " + (d.kernel || "")) : ""
                onOpen: applicationWindow().navigate({ screen: "system" })
            }
            Tile {
                visible: page.unread !== null
                iconName: "notifications"
                label: i18nc("@title tile", "Unread Notifications")
                loading: page.unread ? page.unread.loading : false
                value: page.unread && page.unread.data ? String(page.unread.data.unread !== undefined ? page.unread.data.unread : page.unread.data.count || 0) : "…"
                onOpen: applicationWindow().navigate({ screen: "notifications" })
            }
            Tile {
                visible: page.inbox !== null
                iconName: "checkmark"
                label: i18nc("@title tile", "Waiting for You")
                loading: page.inbox ? page.inbox.loading : false
                value: page.inbox && page.inbox.data ? String(page.inbox.data.waitingForMe || 0) : "…"
                detail: i18nc("@info", "Approvals open on the website.")
                onOpen: App.openExternal(Sites.currentSite.baseUrl + "/collaboration/view/summary")
            }
            Tile {
                visible: page.publishing !== null
                iconName: "view-statistics"
                label: i18nc("@title tile", "Published This Week")
                loading: page.publishing ? page.publishing.loading : false
                value: {
                    const d = page.publishing && page.publishing.data;
                    if (!d) return "…";
                    const days = d.days || d.items || [];
                    let n = 0;
                    for (const day of days) n += day.count !== undefined ? day.count : (day.total || 0);
                    return String(n);
                }
            }
            Tile {
                visible: page.cache !== null
                iconName: "edit-clear-all"
                label: i18nc("@title tile", "Cache")
                loading: page.cache ? page.cache.loading : false
                readonly property var d: page.cache && page.cache.data ? page.cache.data : null
                value: d ? (d.http && d.http.enabled ? i18nc("@info:status", "On") : i18nc("@info:status", "Off")) : "…"
                detail: d && d.http && d.http.hits !== undefined ? i18nc("@info %1 hits %2 misses", "%1 hits, %2 misses", d.http.hits, d.http.misses) : ""
                onOpen: applicationWindow().navigate({ screen: "cache" })
            }
        }

        Kirigami.PlaceholderMessage {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.gridUnit * 2
            visible: !(Caps.sets.indexOf("health") >= 0) && !(Caps.sets.indexOf("notifications") >= 0) && !(Caps.sets.indexOf("cache") >= 0) && !(Caps.sets.indexOf("editorial") >= 0) && !(Caps.sets.indexOf("analytics") >= 0)
            icon.name: "dashboard-show"
            text: i18nc("@info:placeholder", "No admin features are switched on for this site")
            explanation: i18nc("@info", "The site administrator can switch on the feature sets health, notifications, cache, editorial and analytics (rest.ini, [ApiOperationSettings] EnabledSetList[]).")
        }
    }
}
