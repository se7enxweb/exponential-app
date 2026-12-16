// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The content picker of the relation editors (spec 9): search the site, or browse its tree.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

Kirigami.Dialog {
    id: dialog

    signal picked(int contentId)

    title: i18nc("@title:window", "Choose Content")
    preferredWidth: Kirigami.Units.gridUnit * 28
    preferredHeight: Kirigami.Units.gridUnit * 30
    standardButtons: Kirigami.Dialog.Cancel
    onOpened: search.forceActiveFocus()

    ColumnLayout {
        spacing: Kirigami.Units.smallSpacing
        Kirigami.SearchField {
            id: search
            Layout.fillWidth: true
            onTextChanged: results.searchText = text
        }
        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            ListView {
                id: list
                clip: true
                model: search.text.length >= 2 ? results : children
                delegate: QQC2.ItemDelegate {
                    required property int contentId
                    required property int locationId
                    required property string name
                    required property string className
                    required property bool container
                    width: ListView.view.width
                    text: name
                    icon.name: container ? "folder" : "text-x-generic"
                    onClicked: {
                        dialog.picked(contentId);
                        dialog.close();
                    }
                    onPressAndHold: if (container) children.locationId = locationId
                    QQC2.ToolButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: parent.container && search.text.length < 2
                        icon.name: "go-next"
                        display: QQC2.AbstractButton.IconOnly
                        text: i18nc("@action:button", "Open %1", parent.name)
                        onClicked: children.locationId = parent.locationId
                    }
                }
            }
        }
    }

    ContentListModel {
        id: results
        mode: "search"
    }
    ContentListModel {
        id: children
        locationId: Caps.rootLocationId
    }
}
