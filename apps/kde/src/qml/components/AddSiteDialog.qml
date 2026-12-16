// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Adding a site (spec 7): the address is checked (GET /api/content/v1/version), then the name is confirmed.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

Kirigami.Dialog {
    id: dialog

    property var checkResult: ({})
    readonly property bool checkedOk: checkResult.ok === true

    title: i18nc("@title:window", "Add Site")
    preferredWidth: Kirigami.Units.gridUnit * 26
    padding: Kirigami.Units.largeSpacing
    standardButtons: Kirigami.Dialog.NoButton
    onOpened: urlField.forceActiveFocus()
    onClosed: {
        Sites.cancelCheck();
        checkResult = {};
        urlField.text = "";
        nameField.text = "";
    }

    Connections {
        target: Sites
        function onChecked(r) {
            dialog.checkResult = r;
            if (r.ok)
                nameField.text = r.name;
        }
    }

    customFooterActions: [
        Kirigami.Action {
            text: i18nc("@action:button", "Check")
            icon.name: "view-refresh"
            visible: !dialog.checkedOk
            enabled: urlField.text.trim() !== "" && !Sites.checking
            onTriggered: Sites.check(urlField.text)
        },
        Kirigami.Action {
            text: i18nc("@action:button", "Add Site")
            icon.name: "list-add"
            visible: dialog.checkedOk
            onTriggered: {
                const id = Sites.add({ baseUrl: dialog.checkResult.baseUrl, name: nameField.text, id: dialog.checkResult.id });
                if (id !== "")
                    Sites.currentSiteId = id;
                dialog.close();
            }
        },
        Kirigami.Action {
            text: i18nc("@action:button", "Cancel")
            icon.name: "dialog-cancel"
            onTriggered: dialog.close()
        }
    ]

    Kirigami.FormLayout {
        QQC2.TextField {
            id: urlField
            Kirigami.FormData.label: i18nc("@label:textbox", "Address:")
            placeholderText: "https://www.example.com"
            inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
            onTextEdited: dialog.checkResult = {}
            onAccepted: if (!dialog.checkedOk) Sites.check(text)
        }
        QQC2.BusyIndicator {
            visible: Sites.checking
            running: visible
            Accessible.name: i18nc("@info accessible", "Checking the site")
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: dialog.checkResult.ok === false
            type: dialog.checkResult.problem === "duplicate" ? Kirigami.MessageType.Information : Kirigami.MessageType.Error
            text: App.siteCheckMessage(dialog.checkResult.problem || "")
        }
        QQC2.TextField {
            id: nameField
            visible: dialog.checkedOk
            Kirigami.FormData.label: i18nc("@label:textbox", "Name:")
        }
        QQC2.Label {
            visible: dialog.checkedOk
            Kirigami.FormData.label: i18nc("@label", "Version:")
            text: "Exponential " + (dialog.checkResult.kernel || "")
        }
    }
}
