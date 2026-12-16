// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// E2 Create: 1 the parent location (tree), 2 the class (only those the user may create there when the site says so),
// 3 the language when the site has several. Then E3 on a new draft.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property int parentLocationId: 0
    property string preselectedClass: ""
    property int browseLocation: Caps.rootLocationId
    property string language: (Caps.siteaccess.languages && Caps.siteaccess.languages.length) ? Caps.siteaccess.languages[0] : ""
    // access.capabilities answers which classes may be created below the parent (set "access")
    property Query capabilities: parentLocationId > 0 && (Caps.sets.indexOf("access") >= 0) ? Repo.operation("GET", "/access/capabilities", { nodeIds: String(parentLocationId) }) : null
    readonly property var creatable: {
        if (capabilities && capabilities.data && capabilities.data.nodes && capabilities.data.nodes.length)
            return capabilities.data.nodes[0].createClasses || [];
        return null; // unknown: every class, the server refuses what is not allowed
    }
    readonly property var classes: Object.keys(Repo.classMap)
        .filter(k => creatable === null || creatable.indexOf(k) >= 0)
        .sort((a, b) => Repo.classMap[a].name.localeCompare(Repo.classMap[b].name))
    property Query parentQuery: parentLocationId > 0 ? Repo.location(parentLocationId) : null

    title: i18nc("@title", "Create")

    function start(cls) {
        applicationWindow().openEdit({ parentLocationId: page.parentLocationId, classIdentifier: cls, language: page.language }, page);
    }

    Component.onCompleted: if (parentLocationId > 0 && preselectedClass !== "") start(preselectedClass)

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        // Step 1: where
        Kirigami.Heading { level: 3; text: i18nc("@title step 1", "1. Where") }
        RowLayout {
            visible: page.parentLocationId > 0
            Layout.fillWidth: true
            Kirigami.Icon { source: "folder"; implicitWidth: Kirigami.Units.iconSizes.medium; implicitHeight: implicitWidth }
            QQC2.Label {
                text: page.parentQuery && page.parentQuery.data ? page.parentQuery.data.name : "…"
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            QQC2.Button {
                text: i18nc("@action:button", "Change")
                icon.name: "document-edit"
                onClicked: page.parentLocationId = 0
            }
        }
        LocationPicker {
            visible: page.parentLocationId === 0
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 18
            locationId: page.browseLocation
            onChosen: id => page.parentLocationId = id
        }

        // Step 3 (shown before the classes, as it is one choice): the language
        RowLayout {
            visible: page.parentLocationId > 0 && Caps.siteaccess.languages && Caps.siteaccess.languages.length > 1
            QQC2.Label { text: i18nc("@label:listbox", "Language:") }
            QQC2.ComboBox {
                model: Caps.siteaccess.languages || []
                currentIndex: Math.max(0, model.indexOf(page.language))
                onActivated: page.language = currentText
                Accessible.name: i18nc("@label:listbox", "Language")
            }
        }

        // Step 2: what
        Kirigami.Heading {
            level: 3
            visible: page.parentLocationId > 0
            text: i18nc("@title step 2", "2. What")
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.parentLocationId > 0 && page.creatable !== null && page.classes.length === 0
            type: Kirigami.MessageType.Warning
            text: i18nc("@info", "You may not create content here. Choose another place.")
        }
        Kirigami.CardsLayout {
            visible: page.parentLocationId > 0
            Layout.fillWidth: true
            maximumColumns: 3
            Repeater {
                model: page.parentLocationId > 0 ? page.classes : []
                delegate: Kirigami.AbstractCard {
                    required property string modelData
                    readonly property var info: Repo.classMap[modelData]
                    showClickFeedback: true
                    Accessible.name: info.name
                    onClicked: page.start(modelData)
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            source: info.container ? "folder-new" : "document-new"
                            implicitWidth: Kirigami.Units.iconSizes.medium
                            implicitHeight: implicitWidth
                        }
                        ColumnLayout {
                            spacing: 0
                            Layout.fillWidth: true
                            QQC2.Label { text: info.name; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                            QQC2.Label {
                                visible: !!info.description
                                text: info.description || ""
                                font: Kirigami.Theme.smallFont
                                color: Kirigami.Theme.disabledTextColor
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }
        }
    }
}
