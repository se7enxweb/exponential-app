// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// E3 Edit: the form of the class contract with an editor per field; Save draft (Ctrl+S), Preview, Publish
// (Ctrl+Enter), Discard. Autosaved locally every 5 s. On wide windows the form and a live preview sit side by side.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property int contentId: 0
    property int version: 0
    property string language: ""
    property int parentLocationId: 0
    property string classIdentifier: ""
    property string draftKey: ""
    readonly property bool blocksEscape: editSession.dirty
    readonly property bool sideBySide: width > Kirigami.Units.gridUnit * 50

    EditSession { id: editSession }

    Component.onCompleted: load()
    function load() {
        if (draftKey !== "")
            editSession.restore(draftKey);
        else if (contentId > 0)
            editSession.open(contentId, version, language);
        else
            editSession.create(parentLocationId, classIdentifier, language);
    }

    title: editSession.isNew ? i18nc("@title %1 class name", "New %1", editSession.className || "") : (editSession.name || i18nc("@title", "Edit"))

    Connections {
        target: editSession
        function onSaved(queued) {
            applicationWindow().showPassiveNotification(queued ? i18nc("@info", "Offline: the draft is saved on this computer and sent when you are online.")
                                                               : i18nc("@info", "Draft saved."));
        }
        function onPublished(status, locationId) {
            if (status === "PUBLISHED") {
                applicationWindow().showPassiveNotification(i18nc("@info", "Published."));
                if (locationId > 0)
                    applicationWindow().showPage(applicationWindow().pages.content, { locationId: locationId });
            } else if (status === "PENDING") {
                applicationWindow().showPassiveNotification(i18nc("@info", "Sent for approval."), "long");
                applicationWindow().navigate({ screen: "drafts" });
            } else if (status === "CANCELLED") {
                applicationWindow().showPassiveNotification(i18nc("@info", "A workflow of the site cancelled the publication."), "long");
            } else {
                applicationWindow().showPassiveNotification(i18nc("@info", "Saved as a draft."));
            }
        }
        function onConflict() { conflictDialog.open(); }
        function onDiscarded() { applicationWindow().navigate({ screen: "drafts" }); }
        function onFailed(error) {
            if (error.kind !== "badInput" || !error.field)
                applicationWindow().showPassiveNotification(App.errorMessage(error), "long");
        }
    }

    Shortcut { sequences: [StandardKey.Save]; enabled: page.visible && !editSession.busy; onActivated: editSession.saveDraft() }
    Shortcut { sequences: ["Ctrl+Return", "Ctrl+Enter"]; enabled: page.visible && !editSession.busy; onActivated: editSession.publish(false) }

    actions: [
        Kirigami.Action {
            icon.name: "document-save"
            text: i18nc("@action:button", "Save Draft")
            tooltip: i18nc("@info:tooltip", "Save the draft (Ctrl+S)")
            enabled: !editSession.busy && !editSession.loading
            onTriggered: editSession.saveDraft()
        },
        Kirigami.Action {
            icon.name: "document-send"
            text: i18nc("@action:button", "Publish")
            tooltip: i18nc("@info:tooltip", "Publish (Ctrl+Enter)")
            enabled: !editSession.busy && !editSession.loading
            onTriggered: editSession.publish(false)
        },
        Kirigami.Action {
            icon.name: "document-preview"
            text: i18nc("@action:button", "Preview")
            visible: !page.sideBySide
            onTriggered: applicationWindow().pushPage(applicationWindow().pages.content, { preview: editSession.previewItem() }, page)
        },
        Kirigami.Action {
            icon.name: "edit-delete"
            text: i18nc("@action:button", "Discard")
            displayHint: Kirigami.DisplayHint.AlwaysHide
            onTriggered: discardDialog.open()
        }
    ]

    header: ColumnLayout {
        spacing: 0
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            position: Kirigami.InlineMessage.Position.Header
            visible: editSession.restored
            type: Kirigami.MessageType.Information
            text: i18nc("@info", "Your unsaved changes from earlier are back.")
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            position: Kirigami.InlineMessage.Position.Header
            visible: editSession.invalidCount > 0
            type: Kirigami.MessageType.Error
            text: i18ncp("@info", "%1 field needs your attention.", "%1 fields need your attention.", editSession.invalidCount)
        }
        QQC2.ProgressBar {
            Layout.fillWidth: true
            visible: editSession.busy
            indeterminate: true
            Accessible.name: i18nc("@info accessible", "Saving")
        }
    }

    Kirigami.PromptDialog {
        id: conflictDialog
        title: i18nc("@title:window", "Newer Version Published")
        subtitle: i18nc("@info", "Someone published a newer version while you were editing.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18nc("@action:button", "Reload")
                icon.name: "view-refresh"
                onTriggered: {
                    conflictDialog.close();
                    editSession.discard();
                    applicationWindow().showPage(applicationWindow().pages.edit, { contentId: editSession.contentId, language: editSession.language });
                }
            },
            Kirigami.Action {
                text: i18nc("@action:button", "Publish Anyway")
                icon.name: "document-send"
                onTriggered: { conflictDialog.close(); editSession.publish(true); }
            }
        ]
    }

    Kirigami.PromptDialog {
        id: discardDialog
        title: i18nc("@title:window", "Discard Changes?")
        subtitle: editSession.canDiscardOnServer ? i18nc("@info", "The draft is removed from this computer and from the site.")
                                             : i18nc("@info", "Your changes on this computer are removed. Drafts already saved on the site stay there.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18nc("@action:button", "Discard")
                icon.name: "edit-delete"
                onTriggered: { discardDialog.close(); editSession.discard(); }
            },
            Kirigami.Action {
                text: i18nc("@action:button", "Keep Editing")
                icon.name: "dialog-cancel"
                onTriggered: discardDialog.close()
            }
        ]
    }

    RowLayout {
        spacing: Kirigami.Units.gridUnit

        ColumnLayout {
            id: form
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            Layout.maximumWidth: page.sideBySide ? page.width / 2 : Kirigami.Units.gridUnit * 40
            spacing: Kirigami.Units.largeSpacing * 1.5

            Repeater {
                model: editSession
                delegate: FieldEditor {
                    session: editSession
                    Layout.fillWidth: true
                    // required properties of the model roles
                }
            }
        }

        // Live preview (spec 3.2, expanded: form and preview side by side)
        ColumnLayout {
            visible: page.sideBySide && !editSession.loading
            Layout.alignment: Qt.AlignTop
            Layout.fillWidth: true
            Kirigami.Heading { level: 4; text: i18nc("@title", "Preview"); color: Kirigami.Theme.disabledTextColor }
            Repeater {
                id: previewFields
                model: {
                    editSession.revision; // re-read on every change
                    const item = editSession.previewItem();
                    return Object.keys(item.fields || {}).map(k => ({ id: k, value: item.fields[k] }));
                }
                delegate: FieldView {
                    required property var modelData
                    Layout.fillWidth: true
                    showLabel: false
                    value: modelData.value
                }
            }
        }
    }

    StatusView {
        anchors.fill: parent
        visible: editSession.loading || (editSession.rowCount() === 0 && editSession.error.kind !== undefined)
        loading: editSession.loading
        hasData: false
        error: editSession.error
        onRetry: page.load()
    }
}
