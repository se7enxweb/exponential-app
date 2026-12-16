// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// E4 Media: images from the computer into a folder of the site, with alternative text (required unless the image is
// decorative, spec 12), upload progress per file and a retry queue.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property int folder: App.defaultMediaFolder > 0 ? App.defaultMediaFolder : 0
    property Query folderQuery: folder > 0 ? Repo.location(folder) : null
    property var chosen: [] // [{path, name, alt, decorative}]
    readonly property bool ready: folder > 0 && chosen.length > 0
        && chosen.every(c => c.decorative || !App.requireAltText || c.alt.trim() !== "")

    title: i18nc("@title", "Media")

    actions: [
        Kirigami.Action {
            icon.name: "list-add"
            text: i18nc("@action:button", "Add Images…")
            onTriggered: fileDialog.open()
        },
        Kirigami.Action {
            icon.name: "cloud-upload"
            text: i18nc("@action:button", "Upload")
            enabled: page.ready
            onTriggered: {
                Uploads.enqueue(page.chosen, page.folder, "");
                page.chosen = [];
            }
        }
    ]

    Dialogs.FileDialog {
        id: fileDialog
        fileMode: Dialogs.FileDialog.OpenFiles
        nameFilters: [i18nc("@item:inlistbox", "Images (*.jpg *.jpeg *.png *.gif *.webp)")]
        onAccepted: {
            const list = page.chosen.slice();
            for (const f of selectedFiles) {
                const path = Uploads.localPath(f);
                const name = path.split("/").pop().replace(/\.[^.]+$/, "");
                list.push({ path: path, name: name, alt: "", decorative: false });
            }
            page.chosen = list;
        }
    }

    Kirigami.Dialog {
        id: folderDialog
        title: i18nc("@title:window", "Upload To")
        preferredWidth: Kirigami.Units.gridUnit * 26
        preferredHeight: Kirigami.Units.gridUnit * 24
        LocationPicker {
            onChosen: id => { page.folder = id; folderDialog.close(); }
        }
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            QQC2.Label { text: i18nc("@label", "Upload to:") }
            QQC2.Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                font.weight: Font.DemiBold
                text: page.folderQuery && page.folderQuery.data ? page.folderQuery.data.name : i18nc("@info", "Choose a folder")
            }
            QQC2.Button {
                text: i18nc("@action:button", "Choose…")
                icon.name: "folder-open"
                onClicked: folderDialog.open()
            }
        }

        Repeater {
            model: page.chosen
            delegate: Kirigami.AbstractCard {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                contentItem: RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Image {
                        source: "file://" + modelData.path
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 5
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 5
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: width * 2
                        asynchronous: true
                        Accessible.ignored: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        QQC2.TextField {
                            Layout.fillWidth: true
                            text: modelData.name
                            Accessible.name: i18nc("@label:textbox", "Name")
                            onTextEdited: page.chosen[index].name = text
                        }
                        QQC2.TextField {
                            Layout.fillWidth: true
                            enabled: !decorative.checked
                            placeholderText: i18nc("@info:placeholder", "Alternative text: what the image shows")
                            text: modelData.alt
                            Accessible.name: i18nc("@label:textbox", "Alternative text")
                            onTextEdited: { const c = page.chosen.slice(); c[index].alt = text; page.chosen = c; }
                        }
                        QQC2.CheckBox {
                            id: decorative
                            text: i18nc("@option:check", "Decorative (no alternative text)")
                            checked: modelData.decorative
                            onToggled: { const c = page.chosen.slice(); c[index].decorative = checked; page.chosen = c; }
                        }
                    }
                    QQC2.ToolButton {
                        icon.name: "list-remove"
                        text: i18nc("@action:button", "Remove")
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: { const c = page.chosen.slice(); c.splice(index, 1); page.chosen = c; }
                    }
                }
            }
        }

        Kirigami.Heading {
            level: 4
            visible: Uploads.count > 0
            text: i18nc("@title", "Uploads")
        }
        Repeater {
            model: Uploads
            delegate: RowLayout {
                required property string fileName
                required property string state
                required property real progress
                required property int nodeId
                required property int index
                Layout.fillWidth: true
                Kirigami.Icon {
                    source: state === "done" ? "dialog-ok" : state === "failed" ? "dialog-error" : state === "retrying" ? "view-refresh" : "cloud-upload"
                    implicitWidth: Kirigami.Units.iconSizes.smallMedium
                    implicitHeight: implicitWidth
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    QQC2.Label { text: fileName; elide: Text.ElideMiddle; Layout.fillWidth: true }
                    QQC2.ProgressBar {
                        Layout.fillWidth: true
                        visible: state === "uploading"
                        value: progress
                        Accessible.name: i18nc("@info accessible %1 file", "Uploading %1", fileName)
                    }
                    QQC2.Label {
                        visible: state !== "uploading"
                        font: Kirigami.Theme.smallFont
                        color: state === "failed" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.disabledTextColor
                        text: state === "done" ? i18nc("@info:status", "Uploaded")
                            : state === "failed" ? i18nc("@info:status", "Failed")
                            : state === "retrying" ? i18nc("@info:status", "Trying again soon")
                            : i18nc("@info:status", "Waiting")
                        Accessible.role: Accessible.StaticText
                    }
                }
                QQC2.Button {
                    visible: state === "failed"
                    text: i18nc("@action:button", "Retry")
                    onClicked: Uploads.retry(index)
                }
                QQC2.Button {
                    visible: state === "done" && nodeId > 0
                    text: i18nc("@action:button", "Open")
                    onClicked: applicationWindow().openLocation(nodeId, page)
                }
            }
        }

        Kirigami.PlaceholderMessage {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.gridUnit * 3
            visible: page.chosen.length === 0 && Uploads.count === 0
            icon.name: "insert-image"
            text: i18nc("@info:placeholder", "Upload images to the site")
            explanation: i18nc("@info", "Choose images on this computer, describe them, and upload them into a folder.")
            helpfulAction: Kirigami.Action {
                icon.name: "list-add"
                text: i18nc("@action:button", "Add Images…")
                onTriggered: fileDialog.open()
            }
        }
    }
}
