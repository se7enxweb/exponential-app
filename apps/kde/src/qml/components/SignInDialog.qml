// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Sign-in (spec 6): the site's own login page in the system browser, never an embedded web view. Advanced: a
// personal API key for sites without OAuth.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

Kirigami.Dialog {
    id: dialog

    title: i18nc("@title:window", "Sign In to %1", Sites.currentSite.name || "")
    preferredWidth: Kirigami.Units.gridUnit * 26
    padding: Kirigami.Units.largeSpacing
    standardButtons: Kirigami.Dialog.NoButton
    onClosed: {
        if (Auth.waitingForBrowser)
            Auth.cancelSignIn();
        keyField.text = "";
        advanced.checked = false;
    }

    customFooterActions: [
        Kirigami.Action {
            text: Auth.waitingForBrowser ? i18nc("@action:button", "Open Browser Again") : i18nc("@action:button", "Continue in Browser")
            icon.name: "internet-web-browser"
            visible: !advanced.checked
            enabled: !Auth.busy
            onTriggered: Auth.signIn()
        },
        Kirigami.Action {
            text: i18nc("@action:button", "Use Key")
            icon.name: "dialog-password"
            visible: advanced.checked
            enabled: keyField.text.trim().length > 8
            onTriggered: {
                Auth.useApiKey(keyField.text);
                dialog.close();
            }
        },
        Kirigami.Action {
            text: i18nc("@action:button", "Cancel")
            icon.name: "dialog-cancel"
            onTriggered: dialog.close()
        }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            visible: !advanced.checked
            text: Auth.waitingForBrowser
                ? i18nc("@info", "Sign in on the page that opened in your browser. The app continues as soon as the site sends you back.")
                : i18nc("@info", "You sign in on %1 itself, in your web browser. The app never sees your password.", Sites.currentSite.host || "")
        }
        QQC2.BusyIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: Auth.waitingForBrowser || Auth.busy
            running: visible
            Accessible.name: i18nc("@info accessible", "Waiting for the sign-in")
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: Sites.currentSite.loopback === true && !advanced.checked
            type: Kirigami.MessageType.Information
            text: i18nc("@info", "This site sends the sign-in back to %1 on this computer.", Auth.redirectUri)
        }

        QQC2.CheckBox {
            id: advanced
            text: i18nc("@option:check", "Use a personal API key instead")
        }
        Kirigami.PasswordField {
            id: keyField
            visible: advanced.checked
            Layout.fillWidth: true
            placeholderText: "expk_…"
            Accessible.name: i18nc("@label", "Personal API key")
            onAccepted: if (text.trim().length > 8) { Auth.useApiKey(text); dialog.close(); }
        }
        QQC2.Label {
            visible: advanced.checked
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            color: Kirigami.Theme.disabledTextColor
            text: i18nc("@info", "Make a key on the site under My account > API access. It is kept in the system wallet.")
        }
    }
}
