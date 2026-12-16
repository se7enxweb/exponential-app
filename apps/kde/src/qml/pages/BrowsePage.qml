// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// R2 Browse: the children of a location, 25 at a time as the list scrolls, with a breadcrumb and sorting.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property int locationId: Caps.rootLocationId
    property Query locationQuery: Repo.location(locationId)
    readonly property var item: locationQuery.data
    readonly property var path: item && item.location ? item.location.pathString.split("/").filter(s => s !== "" && s !== "1").map(Number) : []
    property int selectedLocation: 0

    function refresh() {
        locationQuery.refresh();
        model.reload();
    }

    title: item ? item.name : i18nc("@title", "Browse")
    supportsRefreshing: true
    onRefreshingChanged: if (refreshing) { refresh(); refreshing = false; }

    actions: [
        Kirigami.Action {
            icon.name: "go-up"
            text: i18nc("@action:button", "Up")
            enabled: page.item && page.item.location && page.item.location.parentId > 1 && page.locationId !== Caps.rootLocationId
            onTriggered: applicationWindow().showPage(applicationWindow().pages.browse, { locationId: page.item.location.parentId })
        },
        Kirigami.Action {
            icon.name: "view-sort"
            text: i18nc("@action:button", "Sort")
            Kirigami.Action {
                text: i18nc("@option:radio sort", "As on the Site")
                checkable: true
                checked: model.sort === ""
                onTriggered: { model.sort = ""; model.order = ""; }
            }
            Kirigami.Action {
                text: i18nc("@option:radio sort", "Name")
                checkable: true
                checked: model.sort === "name"
                onTriggered: { model.sort = "name"; model.order = "asc"; }
            }
            Kirigami.Action {
                text: i18nc("@option:radio sort", "Newest First")
                checkable: true
                checked: model.sort === "published"
                onTriggered: { model.sort = "published"; model.order = "desc"; }
            }
        },
        Kirigami.Action {
            icon.name: "document-preview"
            text: i18nc("@action:button", "Open")
            visible: page.locationId !== Caps.rootLocationId
            onTriggered: applicationWindow().openLocation(page.locationId, page)
        },
        Kirigami.Action {
            icon.name: "document-new"
            text: i18nc("@action:button", "Create Here")
            visible: Caps.editorAvailable && page.item !== null && Repo.isContainer(page.item ? page.item.classIdentifier : "")
            onTriggered: applicationWindow().showPage(applicationWindow().pages.create, { parentLocationId: page.locationId })
        }
    ]

    header: QQC2.ToolBar {
        visible: page.path.length > 1
        contentItem: Flickable {
            implicitHeight: crumbs.implicitHeight
            contentWidth: crumbs.implicitWidth
            clip: true
            flickableDirection: Flickable.HorizontalFlick
            RowLayout {
                id: crumbs
                spacing: 0
                Accessible.role: Accessible.PageTabList
                Accessible.name: i18nc("@info accessible", "Location")
                Repeater {
                    model: page.path
                    delegate: RowLayout {
                        required property int modelData
                        required property int index
                        spacing: 0
                        property Query q: Repo.location(modelData)
                        Kirigami.Icon {
                            visible: index > 0
                            source: "go-next-symbolic"
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: implicitWidth
                            Accessible.ignored: true
                        }
                        QQC2.ToolButton {
                            text: q.data ? q.data.name : "…"
                            enabled: modelData !== page.locationId
                            font.weight: modelData === page.locationId ? Font.DemiBold : Font.Normal
                            onClicked: applicationWindow().showPage(applicationWindow().pages.browse, { locationId: modelData })
                        }
                    }
                }
            }
        }
    }

    ListView {
        id: list
        model: ContentListModel {
            id: model
            locationId: page.locationId
        }
        reuseItems: true
        currentIndex: -1
        keyNavigationEnabled: true
        Accessible.name: page.title
        section.property: ""

        delegate: ContentDelegate {
            required property int index
            required property int contentId
            required property int locationId
            required property string name
            required property string className
            required property string modified
            required property string thumbnail
            required property bool hidden
            required property bool container
            current: page.selectedLocation === locationId
            onClicked: {
                page.selectedLocation = locationId;
                list.currentIndex = index;
                if (container)
                    applicationWindow().openBrowse(locationId, page);
                else
                    applicationWindow().openLocation(locationId, page);
            }
        }

        footer: ColumnLayout {
            width: list.width
            QQC2.BusyIndicator {
                Layout.alignment: Qt.AlignHCenter
                visible: model.loading && model.count > 0
                running: visible
            }
            UpdatedStamp {
                Layout.alignment: Qt.AlignHCenter
                Layout.margins: Kirigami.Units.largeSpacing
                fetchedAt: model.fetchedAt
                offline: model.offline
                old: page.locationQuery.old
            }
        }

        StatusView {
            anchors.fill: parent
            loading: model.loading
            hasData: model.count > 0
            error: model.error
            emptyText: i18nc("@info:placeholder", "Nothing published here yet.")
            onRetry: page.refresh()
        }
    }
}
