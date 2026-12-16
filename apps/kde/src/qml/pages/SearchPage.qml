// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// R4 Search: results as you type (300 ms, from 2 characters), class filters, recent searches; offline it searches the
// saved content and says so.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property string initialText: ""
    property var initialClasses: []

    title: i18nc("@title", "Search")
    Component.onCompleted: {
        field.text = initialText;
        results.classes = initialClasses;
        results.searchText = initialText;
        field.forceActiveFocus();
    }

    function refresh() { results.reload(); }

    header: QQC2.Control {
        padding: Kirigami.Units.largeSpacing
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Kirigami.SearchField {
                id: field
                Layout.fillWidth: true
                placeholderText: i18nc("@info:placeholder", "Search %1…", Sites.currentSite.name || "")
                delaySearch: false
                autoAccept: true
                onTextChanged: results.searchText = text
                onAccepted: Bookmarks.addRecentSearch(text)
                Keys.onDownPressed: list.forceActiveFocus()
            }
            Flow {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                visible: Object.keys(Repo.classMap).length > 0
                Accessible.role: Accessible.Grouping
                Accessible.name: i18nc("@info accessible", "Filter by type")
                Repeater {
                    model: Object.keys(Repo.classMap).sort((a, b) => Repo.classMap[a].name.localeCompare(Repo.classMap[b].name)).slice(0, 12)
                    delegate: Kirigami.Chip {
                        required property string modelData
                        text: Repo.classMap[modelData].name
                        checkable: true
                        closable: false
                        checked: results.classes.indexOf(modelData) >= 0
                        onToggled: {
                            const c = results.classes.slice();
                            const i = c.indexOf(modelData);
                            if (i >= 0) c.splice(i, 1); else c.push(modelData);
                            results.classes = c;
                        }
                    }
                }
            }
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: results.offline && field.text.length >= 2
                type: Kirigami.MessageType.Information
                text: i18nc("@info", "Offline: these results come from the content saved on this computer.")
            }
        }
    }

    ListView {
        id: list
        model: ContentListModel {
            id: results
            mode: "search"
        }
        reuseItems: true
        keyNavigationEnabled: true
        Accessible.name: i18nc("@info accessible", "Search results")

        delegate: ContentDelegate {
            required property int locationId
            required property string name
            required property string className
            required property string modified
            required property string thumbnail
            required property bool hidden
            required property bool container
            onClicked: {
                Bookmarks.addRecentSearch(field.text);
                applicationWindow().openLocation(locationId, page);
            }
        }

        // Recent searches while nothing is typed
        header: ColumnLayout {
            width: list.width
            visible: field.text.length < 2 && Bookmarks.recentSearches.length > 0
            height: visible ? implicitHeight : 0
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                Kirigami.Heading { level: 4; text: i18nc("@title", "Recent Searches"); Layout.fillWidth: true }
                QQC2.ToolButton {
                    text: i18nc("@action:button", "Clear")
                    onClicked: Bookmarks.clearRecentSearches()
                }
            }
            Repeater {
                model: Bookmarks.recentSearches
                delegate: QQC2.ItemDelegate {
                    required property string modelData
                    Layout.fillWidth: true
                    icon.name: "search"
                    text: modelData
                    onClicked: field.text = modelData
                }
            }
        }

        StatusView {
            anchors.fill: parent
            visible: field.text.length >= 2
            loading: results.loading
            hasData: results.count > 0
            error: results.offline ? ({}) : results.error
            emptyIcon: "search"
            emptyText: i18nc("@info:placeholder %1 search text", "No results for “%1”.", field.text)
            onRetry: results.reload()
        }

        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: field.text.length < 2 && Bookmarks.recentSearches.length === 0
            icon.name: "search"
            text: i18nc("@info:placeholder", "Search the site")
            explanation: i18nc("@info", "Type at least two characters.")
        }
    }
}
