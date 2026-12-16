// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Loading, error and empty states of a page (spec 4 "empty/error states", spec 15 wording).
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.exponential.app

Item {
    id: status

    property bool loading: false
    property bool hasData: true
    property var error: ({})
    property string emptyText
    property string emptyIcon: "folder-open"
    property string emptyExplanation
    signal retry()

    readonly property bool hasError: error && error.kind !== undefined && error.kind !== ""
    visible: (loading && !hasData) || (hasError && !hasData) || (!loading && !hasError && !hasData && emptyText !== "")

    Kirigami.LoadingPlaceholder {
        anchors.centerIn: parent
        visible: status.loading && !status.hasData
        text: i18nc("@info:placeholder", "Loading…")
    }

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: status.hasError && !status.hasData && !status.loading
        icon.name: status.error.kind === "network" ? "network-disconnect"
            : status.error.kind === "forbidden" ? "object-locked"
            : status.error.kind === "notFound" ? "search" : "dialog-warning"
        text: App.errorTitle(status.error)
        explanation: App.errorMessage(status.error)
        helpfulAction: Kirigami.Action {
            icon.name: "view-refresh"
            text: i18nc("@action:button", "Try Again")
            enabled: status.error.kind !== "forbidden" && status.error.kind !== "notFound"
            onTriggered: status.retry()
        }
    }

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: !status.loading && !status.hasError && !status.hasData && status.emptyText !== ""
        icon.name: status.emptyIcon
        text: status.emptyText
        explanation: status.emptyExplanation
    }
}
