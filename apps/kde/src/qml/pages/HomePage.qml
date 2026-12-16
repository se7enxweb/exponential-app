// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// R1 Home: the site root with its hero image and its children as cards.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    readonly property var root: rootQuery ? rootQuery.data : null
    property Query rootQuery: Repo.home()
    readonly property int rootLocationId: root && root.location ? root.location.id : Caps.rootLocationId
    readonly property string heroUrl: {
        if (!root || !root.fields) return "";
        for (const k in root.fields) {
            const f = root.fields[k];
            if (f && typeof f === "object" && f.variations !== undefined && f.url)
                return Repo.imageVariation(f, "large");
        }
        return "";
    }

    function refresh() {
        rootQuery.refresh();
        children.reload();
    }

    title: Sites.currentSite.name || App.name
    supportsRefreshing: true
    onRefreshingChanged: if (refreshing) { refresh(); refreshing = false; }

    actions: [
        Kirigami.Action {
            icon.name: "search"
            text: i18nc("@action:button", "Search")
            onTriggered: applicationWindow().navigate({ screen: "search" })
        },
        Kirigami.Action {
            icon.name: "view-refresh"
            text: i18nc("@action:button", "Refresh")
            displayHint: Kirigami.DisplayHint.IconOnly
            onTriggered: page.refresh()
        }
    ]

    ContentListModel {
        id: children
        locationId: page.rootLocationId
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        // Hero: the first image of the root, with the site name over it
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: page.heroUrl ? Math.min(width * 0.38, Kirigami.Units.gridUnit * 16) : Kirigami.Units.gridUnit * 6
            radius: Kirigami.Units.cornerRadius * 2
            clip: true
            color: App.brandColor
            Image {
                anchors.fill: parent
                source: page.heroUrl ? Repo.image(page.heroUrl) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                Accessible.ignored: true
            }
            Rectangle {
                anchors.fill: parent
                visible: page.heroUrl !== ""
                gradient: Gradient {
                    GradientStop { position: 0.4; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.65) }
                }
            }
            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Kirigami.Units.gridUnit
                spacing: 0
                Kirigami.Heading {
                    level: 1
                    text: page.root ? page.root.name : (Sites.currentSite.name || "")
                    color: page.heroUrl ? "white" : App.onBrandColor
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Accessible.role: Accessible.Heading
                }
                QQC2.Label {
                    text: Sites.currentSite.host || ""
                    color: page.heroUrl ? "white" : App.onBrandColor
                    opacity: 0.85
                }
            }
        }

        UpdatedStamp {
            fetchedAt: children.fetchedAt
            offline: children.offline
            old: page.rootQuery.old
        }

        Kirigami.CardsLayout {
            Layout.fillWidth: true
            maximumColumns: 3
            Repeater {
                model: children
                delegate: Kirigami.Card {
                    required property int contentId
                    required property int locationId
                    required property string name
                    required property string className
                    required property string published
                    required property string thumbnail
                    required property bool container

                    showClickFeedback: true
                    Accessible.name: name + ", " + className
                    banner.source: thumbnail
                    banner.title: thumbnail ? "" : name
                    banner.titleIcon: thumbnail ? "" : (container ? "folder" : "text-x-generic")
                    onClicked: container ? applicationWindow().openBrowse(locationId, page) : applicationWindow().openLocation(locationId, page)
                    contentItem: ColumnLayout {
                        spacing: Kirigami.Units.smallSpacing
                        QQC2.Label {
                            visible: !!thumbnail
                            text: name
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }
                        QQC2.Label {
                            text: [className, published ? Repo.formatDate(published) : ""].filter(s => s).join(" · ")
                            font: Kirigami.Theme.smallFont
                            color: Kirigami.Theme.disabledTextColor
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        QQC2.Button {
            Layout.alignment: Qt.AlignHCenter
            visible: children.count > 0 && children.count < children.total
            text: i18nc("@action:button", "Show All")
            icon.name: "folder-open"
            onClicked: applicationWindow().openBrowse(page.rootLocationId, page)
        }

        StatusView {
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 14
            loading: children.loading || page.rootQuery.loading
            hasData: children.count > 0
            error: children.hasError ? children.error : page.rootQuery.error
            emptyText: i18nc("@info:placeholder", "Nothing published here yet.")
            onRetry: page.refresh()
        }
    }
}
