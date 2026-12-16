// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// S1 Settings: sites, account, appearance, language, text size, offline storage, about.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import org.exponential.app

FormCard.FormCardPage {
    id: page

    title: i18nc("@title", "Settings")

    // --- Sites ---------------------------------------------------------------------------------------------
    FormCard.FormHeader { title: i18nc("@title:group", "Sites") }
    FormCard.FormCard {
        Repeater {
            model: Sites
            delegate: ColumnLayout {
                id: siteRow
                required property int index
                required property string siteId
                required property string name
                required property string host
                required property bool isDefault
                required property bool isCurrent
                required property bool fromConfig
                required property bool loopback
                required property string clientId
                Layout.fillWidth: true
                spacing: 0
                FormCard.FormDelegateSeparator { visible: siteRow.index > 0 }
                FormCard.AbstractFormDelegate {
                    Layout.fillWidth: true
                    onClicked: Sites.currentSiteId = siteRow.siteId
                    Accessible.name: siteRow.name + ", " + siteRow.host + (siteRow.isCurrent ? ", " + i18nc("@info accessible", "current site") : "")
                    contentItem: RowLayout {
                        ColumnLayout {
                            spacing: 0
                            Layout.fillWidth: true
                            QQC2.Label { text: siteRow.name; font.weight: siteRow.isCurrent ? Font.DemiBold : Font.Normal; Layout.fillWidth: true; elide: Text.ElideRight }
                            QQC2.Label {
                                text: [siteRow.host, siteRow.isDefault ? i18nc("@info", "opens first") : ""].filter(s => s).join(" · ")
                                font: Kirigami.Theme.smallFont
                                color: Kirigami.Theme.disabledTextColor
                            }
                        }
                        QQC2.ToolButton {
                            icon.name: "go-up"; display: QQC2.AbstractButton.IconOnly; text: i18nc("@action:button", "Move up")
                            enabled: siteRow.index > 0
                            onClicked: Sites.move(siteRow.index, siteRow.index - 1)
                            QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        }
                        QQC2.ToolButton {
                            icon.name: "starred-symbolic"; display: QQC2.AbstractButton.IconOnly; text: i18nc("@action:button", "Open this site first")
                            checkable: true; checked: siteRow.isDefault
                            onClicked: Sites.setDefault(siteRow.siteId)
                            QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        }
                        QQC2.ToolButton {
                            icon.name: "configure"; display: QQC2.AbstractButton.IconOnly; text: i18nc("@action:button", "Sign-in options")
                            onClicked: { optionsDialog.siteId = siteRow.siteId; optionsDialog.clientId = siteRow.clientId; optionsDialog.loopback = siteRow.loopback; optionsDialog.open(); }
                            QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        }
                        QQC2.ToolButton {
                            icon.name: "list-remove"; display: QQC2.AbstractButton.IconOnly; text: i18nc("@action:button", "Remove site")
                            visible: !siteRow.fromConfig
                            onClicked: { removeDialog.siteId = siteRow.siteId; removeDialog.siteName = siteRow.name; removeDialog.open(); }
                            QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        }
                    }
                }
            }
        }
        FormCard.FormDelegateSeparator { visible: Sites.allowUserSites }
        FormCard.FormButtonDelegate {
            visible: Sites.allowUserSites
            icon.name: "list-add"
            text: i18nc("@action:button", "Add Site…")
            onClicked: applicationWindow().addSite()
        }
    }

    // --- Account -------------------------------------------------------------------------------------------
    FormCard.FormHeader { title: i18nc("@title:group %1 site", "Account on %1", Sites.currentSite.name || "") }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: Auth.signedIn ? (Caps.currentUser.name || i18nc("@info", "Signed in")) : i18nc("@info", "Not signed in")
            description: Auth.signedIn ? (Auth.usesApiKey ? i18nc("@info", "With a personal API key") : (Caps.currentUser.login || ""))
                                       : i18nc("@info", "You can read without signing in. Sign in to edit and administer.")
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            visible: !Auth.signedIn
            icon.name: "user-identity"
            text: i18nc("@action:button", "Sign In…")
            onClicked: applicationWindow().signIn()
        }
        FormCard.FormButtonDelegate {
            visible: Auth.signedIn
            icon.name: "system-log-out"
            text: i18nc("@action:button", "Sign Out")
            description: i18nc("@info", "Removes the sign-in and the private offline copies of this site from this computer.")
            onClicked: Auth.signOut()
        }
    }

    // --- Appearance ----------------------------------------------------------------------------------------
    FormCard.FormHeader { title: i18nc("@title:group", "Appearance") }
    FormCard.FormCard {
        FormCard.FormComboBoxDelegate {
            text: i18nc("@label:listbox", "Colors")
            textRole: "text"
            valueRole: "value"
            model: [
                { value: "system", text: i18nc("@item:inlistbox", "Like the system") },
                { value: "light", text: i18nc("@item:inlistbox", "Light") },
                { value: "dark", text: i18nc("@item:inlistbox", "Dark") },
                { value: "highContrast", text: i18nc("@item:inlistbox", "High contrast") }
            ]
            Component.onCompleted: currentIndex = indexOfValue(App.appearance)
            onActivated: App.appearance = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            id: followSystemText
            text: i18nc("@option:check", "Text size like the system")
            checked: App.textScale <= 0
            onToggled: App.textScale = checked ? 0 : 1.0
        }
        FormCard.AbstractFormDelegate {
            visible: !followSystemText.checked
            background: null
            contentItem: RowLayout {
                QQC2.Label { text: "A"; font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85; Accessible.ignored: true }
                QQC2.Slider {
                    Layout.fillWidth: true
                    from: 0.85; to: 2.0; stepSize: 0.05
                    value: App.textScale > 0 ? App.textScale : 1.0
                    onMoved: App.textScale = value
                    Accessible.name: i18nc("@label:slider", "Text size")
                }
                QQC2.Label { text: "A"; font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.6; Accessible.ignored: true }
                QQC2.Label { text: Math.round((App.textScale > 0 ? App.textScale : 1) * 100) + " %"; Layout.minimumWidth: Kirigami.Units.gridUnit * 3 }
            }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            text: i18nc("@label:listbox", "Language")
            description: App.languageChangePending ? i18nc("@info", "Takes effect when the app starts again.") : ""
            textRole: "text"
            valueRole: "value"
            model: [{ value: "", text: i18nc("@item:inlistbox", "Like the system") }].concat(App.uiLanguages.map(l => ({
                value: l, text: l === "de" ? "Deutsch" : l === "en" ? "English" : l })))
            Component.onCompleted: currentIndex = indexOfValue(App.uiLanguage)
            onActivated: App.uiLanguage = currentValue
        }
    }

    // --- Offline -------------------------------------------------------------------------------------------
    FormCard.FormHeader { title: i18nc("@title:group", "Offline Reading"); visible: App.offlineFeature }
    FormCard.FormCard {
        visible: App.offlineFeature
        FormCard.FormTextDelegate {
            text: i18nc("@info", "Stored for this site")
            description: Repo.formatBytes(Repo.offlineBytes)
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            text: i18nc("@label:listbox", "Storage limit")
            textRole: "text"
            valueRole: "value"
            model: [50, 100, 200, 500, 1024, 2048].map(mb => ({ value: mb, text: Repo.formatBytes(mb * 1024 * 1024) }))
            Component.onCompleted: currentIndex = indexOfValue(Repo.offlineLimitMb)
            onActivated: Repo.offlineLimitMb = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "edit-clear-history"
            text: i18nc("@action:button", "Clear Stored Content")
            description: i18nc("@info", "Pages saved for offline reading stay.")
            onClicked: Repo.clearOffline(false)
        }
        FormCard.FormButtonDelegate {
            icon.name: "edit-delete"
            text: i18nc("@action:button", "Clear Everything, Saved Pages Too")
            onClicked: Repo.clearOffline(true)
        }
    }

    // --- About ---------------------------------------------------------------------------------------------
    FormCard.FormHeader { title: i18nc("@title:group", "Help and About") }
    FormCard.FormCard {
        FormCard.FormButtonDelegate {
            objectName: "settings-docs"
            icon.name: "documentation"
            text: i18nc("@action:button", "Help & documentation")
            description: App.support.docsUrl
            onClicked: App.openExternal(App.support.docsUrl)
        }
        FormCard.FormButtonDelegate {
            icon.name: "help-about"
            text: i18nc("@action:button %1 app name", "About %1", App.name)
            description: i18nc("@info", "Version %1", App.version)
            onClicked: applicationWindow().openPage("about", {}, page)
        }
        FormCard.FormButtonDelegate {
            icon.name: "security-high"
            text: i18nc("@action:button", "Privacy")
            description: i18nc("@info", "No tracking, no analytics. Sign-ins stay in the system wallet.")
            onClicked: App.openExternal(App.support.privacyUrl)
        }
    }

    Kirigami.Dialog {
        id: optionsDialog
        property string siteId
        property string clientId
        property bool loopback
        title: i18nc("@title:window", "Sign-In Options")
        preferredWidth: Kirigami.Units.gridUnit * 28
        standardButtons: Kirigami.Dialog.Save | Kirigami.Dialog.Cancel
        onAccepted: Sites.update(siteId, { clientId: clientField.text.trim() || "exponential-app", loopback: loopbackBox.checked })
        Kirigami.FormLayout {
            QQC2.TextField {
                id: clientField
                Kirigami.FormData.label: i18nc("@label:textbox", "Client id:")
                text: optionsDialog.clientId
            }
            QQC2.CheckBox {
                id: loopbackBox
                Kirigami.FormData.label: i18nc("@label", "Return address:")
                text: i18nc("@option:check", "Use http://127.0.0.1:47913/oauth/callback")
                checked: optionsDialog.loopback
            }
            QQC2.Label {
                Layout.maximumWidth: Kirigami.Units.gridUnit * 22
                wrapMode: Text.Wrap
                font: Kirigami.Theme.smallFont
                color: Kirigami.Theme.disabledTextColor
                text: i18nc("@info", "The site must have registered exactly this address for the client id. By default the app uses %1.", App.urlScheme + ":/oauth/callback")
            }
        }
    }

    Kirigami.PromptDialog {
        id: removeDialog
        property string siteId
        property string siteName
        title: i18nc("@title:window", "Remove Site?")
        subtitle: i18nc("@info", "“%1”, its sign-in, bookmarks, drafts and offline copies are removed from this computer.", siteName)
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action { text: i18nc("@action:button", "Remove"); icon.name: "list-remove"; onTriggered: { Sites.remove(removeDialog.siteId); removeDialog.close(); } },
            Kirigami.Action { text: i18nc("@action:button", "Cancel"); icon.name: "dialog-cancel"; onTriggered: removeDialog.close() }
        ]
    }
}
