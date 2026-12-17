// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// E1 My drafts: what the app created or opened (gap G3: the server lists no drafts across objects), newest first,
// with the saves waiting for a connection.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

Kirigami.ScrollablePage {
    id: page

    title: i18nc("@title", "My Drafts")

    // G3 closed: the user's drafts on the site (editorial/my-drafts), next to the ones only on this computer
    property Query siteDrafts: Caps.sets.indexOf("editorial") >= 0 && Auth.signedIn ? Repo.operation("GET", "/editorial/my-drafts", { limit: 50 }) : null
    readonly property var onSite: {
        if (!siteDrafts || !siteDrafts.data || !siteDrafts.data.items) return [];
        const local = [];
        for (let i = 0; i < Drafts.count; ++i) local.push(Drafts.data(Drafts.index(i, 0), Qt.UserRole + 2));
        return siteDrafts.data.items.filter(d => local.indexOf(d.objectId) < 0);
    }
    function refresh() { if (siteDrafts) siteDrafts.refresh(); }

    actions: [
        Kirigami.Action {
            icon.name: "document-new"
            text: i18nc("@action:button", "Create")
            onTriggered: applicationWindow().navigate({ screen: "create" })
        }
    ]

    header: Kirigami.InlineMessage {
        position: Kirigami.InlineMessage.Position.Header
        visible: Drafts.pendingCount > 0
        type: Kirigami.MessageType.Information
        icon.name: "cloud-upload"
        text: i18ncp("@info", "%1 save waits for a connection and is sent automatically.",
                     "%1 saves wait for a connection and are sent automatically.", Drafts.pendingCount)
    }

    Kirigami.PromptDialog {
        id: confirmDiscard
        property string draftKey
        property string draftName
        title: i18nc("@title:window", "Discard Draft?")
        subtitle: i18nc("@info", "“%1” and the changes you made in the app will be removed from this computer.", draftName)
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18nc("@action:button", "Discard")
                icon.name: "edit-delete"
                onTriggered: { Drafts.remove(confirmDiscard.draftKey); confirmDiscard.close(); }
            },
            Kirigami.Action {
                text: i18nc("@action:button", "Keep")
                icon.name: "dialog-cancel"
                onTriggered: confirmDiscard.close()
            }
        ]
    }

    ListView {
        id: list
        model: Drafts
        Accessible.name: page.title

        footer: ColumnLayout {
            width: list.width
            spacing: 0
            visible: page.onSite.length > 0
            Kirigami.ListSectionHeader {
                Layout.fillWidth: true
                text: i18nc("@title:group", "On the Site")
            }
            Repeater {
                model: page.onSite
                delegate: QQC2.ItemDelegate {
                    required property var modelData
                    Layout.fillWidth: true
                    objectName: "site-draft"
                    icon.name: "document-edit"
                    text: modelData.name || i18nc("@info:placeholder", "Untitled")
                    Accessible.name: text + ", " + i18nc("@info accessible", "draft on the site")
                    onClicked: applicationWindow().openEdit({ contentId: modelData.objectId, version: modelData.version,
                                                              language: modelData.language || "" }, page)
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: [Repo.classMap[modelData.classIdentifier] ? Repo.classMap[modelData.classIdentifier].name : modelData.classIdentifier,
                                        modelData.language, i18nc("@info %1 version", "version %1", modelData.version)].filter(s => s).join(" · ")
                }
            }
        }

        delegate: QQC2.ItemDelegate {
            id: row
            required property string draftKey
            required property string name
            required property string classIdentifier
            required property string language
            required property var modified
            required property bool localOnly
            required property bool pending
            width: ListView.view.width
            Accessible.name: [name, pending ? i18nc("@info accessible", "waiting for a connection") : "",
                              localOnly ? i18nc("@info accessible", "only on this computer") : ""].filter(s => s).join(", ")
            onClicked: applicationWindow().openEdit({ draftKey: draftKey }, page)
            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: row.pending ? "cloud-offline" : (row.localOnly ? "document-new" : "document-edit")
                    implicitWidth: Kirigami.Units.iconSizes.medium
                    implicitHeight: implicitWidth
                    Accessible.ignored: true
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    QQC2.Label {
                        text: row.name || i18nc("@info:placeholder", "Untitled")
                        elide: Text.ElideRight
                        font.italic: !row.name
                        Layout.fillWidth: true
                    }
                    QQC2.Label {
                        text: [Repo.classMap[row.classIdentifier] ? Repo.classMap[row.classIdentifier].name : row.classIdentifier,
                               row.language, Repo.relativeTime(row.modified),
                               row.pending ? i18nc("@info:status", "waiting for a connection") : (row.localOnly ? i18nc("@info:status", "not saved on the site yet") : "")]
                              .filter(s => s).join(" · ")
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.disabledTextColor
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                QQC2.ToolButton {
                    icon.name: "edit-delete"
                    text: i18nc("@action:button", "Discard draft")
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: text
                    onClicked: {
                        confirmDiscard.draftKey = row.draftKey;
                        confirmDiscard.draftName = row.name;
                        confirmDiscard.open();
                    }
                }
            }
        }

        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: list.count === 0 && page.onSite.length === 0
            icon.name: "document-edit"
            text: i18nc("@info:placeholder", "No drafts")
            explanation: i18nc("@info", "Drafts you create or edit in the app appear here.")
            helpfulAction: Kirigami.Action {
                icon.name: "document-new"
                text: i18nc("@action:button", "Create Content")
                onTriggered: applicationWindow().navigate({ screen: "create" })
            }
        }
    }
}
