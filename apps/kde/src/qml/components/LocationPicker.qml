// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The tree in picker mode (R2 used by E2, E4): open containers, choose the current one.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

ColumnLayout {
    id: picker

    property int locationId: Caps.rootLocationId
    property Query current: Repo.location(locationId)
    signal chosen(int locationId)

    spacing: 0

    RowLayout {
        Layout.fillWidth: true
        QQC2.ToolButton {
            icon.name: "go-up"
            text: i18nc("@action:button", "Up")
            display: QQC2.AbstractButton.IconOnly
            enabled: picker.current.data && picker.current.data.location && picker.locationId !== Caps.rootLocationId
            onClicked: picker.locationId = picker.current.data.location.parentId
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: text
        }
        QQC2.Label {
            text: picker.current.data ? picker.current.data.name : "…"
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
        QQC2.Button {
            text: i18nc("@action:button", "Choose This Place")
            icon.name: "dialog-ok-apply"
            enabled: picker.current.data !== undefined
            onClicked: picker.chosen(picker.locationId)
        }
    }
    Kirigami.Separator { Layout.fillWidth: true }
    QQC2.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        ListView {
            id: list
            clip: true
            model: ContentListModel {
                id: children
                locationId: picker.locationId
            }
            delegate: QQC2.ItemDelegate {
                required property int locationId
                required property string name
                required property bool container
                width: ListView.view.width
                enabled: container
                icon.name: container ? "folder" : "text-x-generic"
                text: name
                onClicked: picker.locationId = locationId
            }
            Kirigami.PlaceholderMessage {
                anchors.centerIn: parent
                visible: list.count === 0 && !children.loading
                text: i18nc("@info:placeholder", "No sections below")
            }
        }
    }
}
