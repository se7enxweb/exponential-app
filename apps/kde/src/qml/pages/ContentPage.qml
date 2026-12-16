// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// R3 Content: title, meta line, the fields in class order through their renderers, then the children of a container.
// Actions: share, bookmark, open in browser, save offline; for editors: edit.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property int locationId: 0
    property int contentId: 0
    property string path: ""
    property var preview: null // E3 preview: a ContentItem-like map, no request

    property Query query: preview ? null : (locationId > 0 ? Repo.location(locationId) : contentId > 0 ? Repo.content(contentId) : Repo.resolve(path || "/"))
    readonly property var item: preview ? preview : (query && query.data ? query.data : null)
    readonly property var classInfo: item ? Repo.classMap[item.classIdentifier] : undefined
    readonly property int shownLocation: item && item.location ? item.location.id : (item ? (item.mainLocationId || 0) : 0)
    readonly property bool container: item ? Repo.isContainer(item.classIdentifier) : false
    property bool pinned: shownLocation > 0 && Repo.isPinned(shownLocation)
    readonly property var orderedFields: {
        if (!item || !item.fields) return [];
        const out = [];
        const seen = {};
        const defs = classInfo && classInfo.fields ? classInfo.fields : [];
        for (const d of defs) {
            if (item.fields[d.identifier] !== undefined) {
                out.push({ identifier: d.identifier, name: d.name, datatype: d.datatype, value: item.fields[d.identifier] });
                seen[d.identifier] = true;
            }
        }
        for (const k in item.fields)
            if (!seen[k]) out.push({ identifier: k, name: k, datatype: "", value: item.fields[k] });
        // the field that holds the name is the page title already
        return out.filter(f => !(typeof f.value === "string" && f.value === item.name));
    }
    readonly property var images: {
        const list = [];
        for (const f of orderedFields)
            if (f.value && typeof f.value === "object" && f.value.variations !== undefined && f.value.url)
                list.push({ url: Repo.imageVariation(f.value, "large"), alt: f.value.alt || "" });
        return list;
    }

    function refresh() { if (query) query.refresh(); }

    title: item ? item.name : (query && query.loading ? i18nc("@title", "Loading…") : "")
    supportsRefreshing: !preview
    onRefreshingChanged: if (refreshing) { refresh(); refreshing = false; }

    Connections {
        target: Repo
        function onOfflineChanged() { page.pinned = page.shownLocation > 0 && Repo.isPinned(page.shownLocation); }
    }

    actions: [
        Kirigami.Action {
            icon.name: "document-edit"
            text: i18nc("@action:button", "Edit")
            visible: !page.preview && Caps.editorAvailable && page.item !== null
            onTriggered: applicationWindow().openEdit({ contentId: page.item.id, language: page.item.language }, page)
        },
        Kirigami.Action {
            icon.name: page.item && Bookmarks.count >= 0 && Bookmarks.contains(page.item.id) ? "bookmark-remove" : "bookmark-new"
            text: page.item && Bookmarks.count >= 0 && Bookmarks.contains(page.item.id) ? i18nc("@action:button", "Remove Bookmark") : i18nc("@action:button", "Bookmark")
            visible: !page.preview && App.bookmarksFeature && page.item !== null
            onTriggered: Bookmarks.toggle(page.item.id, page.shownLocation, page.item.name, page.item.className)
        },
        Kirigami.Action {
            icon.name: "document-share"
            text: i18nc("@action:button", "Share")
            visible: !page.preview && App.shareFeature && page.item !== null && !!page.item.url
            Kirigami.Action {
                icon.name: "edit-copy"
                text: i18nc("@action:inmenu", "Copy Link")
                onTriggered: {
                    App.copyToClipboard(page.item.url);
                    applicationWindow().showPassiveNotification(i18nc("@info", "Link copied."));
                }
            }
            Kirigami.Action {
                icon.name: "mail-message-new"
                text: i18nc("@action:inmenu", "Send by Email…")
                onTriggered: App.mailLink(page.item.name, page.item.url)
            }
        },
        Kirigami.Action {
            icon.name: "internet-web-browser"
            text: i18nc("@action:button", "Open in Browser")
            displayHint: Kirigami.DisplayHint.AlwaysHide
            visible: !page.preview && page.item !== null && !!page.item.url
            onTriggered: App.openExternal(page.item.url)
        },
        Kirigami.Action {
            icon.name: page.pinned ? "edit-delete-remove" : "download"
            text: page.pinned ? i18nc("@action:button", "Remove Offline Copy") : i18nc("@action:button", "Save Offline")
            displayHint: Kirigami.DisplayHint.AlwaysHide
            visible: !page.preview && App.offlineFeature && page.shownLocation > 0
            onTriggered: {
                Repo.setPinned(page.shownLocation, !page.pinned);
                applicationWindow().showPassiveNotification(page.pinned ? i18nc("@info", "Removed from offline reading.")
                                                                        : i18nc("@info", "Saved for offline reading."));
            }
        },
        Kirigami.Action {
            icon.name: "view-refresh"
            text: i18nc("@action:button", "Refresh")
            displayHint: Kirigami.DisplayHint.AlwaysHide
            visible: !page.preview
            onTriggered: page.refresh()
        }
    ]

    ImageViewer { id: viewer }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing * 1.5
        visible: page.item !== null

        // A reading column (spec 11: max 720 px)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 40
            Layout.alignment: Qt.AlignHCenter
            spacing: Kirigami.Units.largeSpacing * 1.5

            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                Layout.fillWidth: true
                Kirigami.Heading {
                    level: 1
                    text: page.item ? page.item.name : ""
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Accessible.role: Accessible.Heading
                }
                QQC2.Label {
                    // meta line: class, published, languages
                    text: page.item ? [page.item.className,
                                       page.item.published ? i18nc("@info %1 date", "Published %1", Repo.formatDate(page.item.published)) : "",
                                       page.item.languages && page.item.languages.length > 1 ? i18ncp("@info", "%1 language", "%1 languages", page.item.languages.length) : ""]
                                      .filter(s => s).join(" · ") : ""
                    color: Kirigami.Theme.disabledTextColor
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
                RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.Chip {
                        visible: page.preview !== null
                        text: i18nc("@info:status", "Preview")
                        icon.name: "document-preview"
                        closable: false
                        checkable: false
                    }
                    Kirigami.Chip {
                        visible: page.pinned
                        text: i18nc("@info:status", "Available offline")
                        icon.name: "emblem-downloads"
                        closable: false
                        checkable: false
                    }
                    Kirigami.Chip {
                        visible: !!(page.item && page.item.location && page.item.location.hidden) && Caps.editorAvailable
                        text: i18nc("@info:status", "Hidden")
                        icon.name: "view-hidden"
                        closable: false
                        checkable: false
                    }
                    UpdatedStamp {
                        fetchedAt: page.query ? page.query.fetchedAt : undefined
                        offline: page.query ? page.query.offline : false
                        old: page.query ? page.query.old : false
                    }
                }
            }

            Repeater {
                model: page.orderedFields
                delegate: FieldView {
                    required property var modelData
                    Layout.fillWidth: true
                    label: modelData.name
                    datatype: modelData.datatype
                    value: modelData.value
                    onLinkActivated: url => applicationWindow().openLink(url)
                    onOpenContent: (cid, lid) => lid > 0 ? applicationWindow().openLocation(lid, page) : applicationWindow().openContent(cid, page)
                    onSearchTag: tag => applicationWindow().navigate({ screen: "search", q: tag })
                    onZoomImage: image => {
                        const url = Repo.imageVariation(image, "large");
                        const i = page.images.findIndex(x => x.url === url);
                        viewer.show(page.images, Math.max(0, i));
                    }
                }
            }
        }

        // Children of a container (R3)
        ColumnLayout {
            visible: !page.preview && childList.count > 0
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 40
            Layout.alignment: Qt.AlignHCenter
            spacing: 0
            Kirigami.Heading {
                level: 3
                text: i18nc("@title", "In this section")
                Layout.bottomMargin: Kirigami.Units.smallSpacing
            }
            Repeater {
                id: childList
                model: ContentListModel {
                    id: children
                    // G14: without the class contract (anonymous readers) the app cannot know containers: it asks.
                    locationId: (page.container || Object.keys(Repo.classMap).length === 0) && !page.preview ? page.shownLocation : 0
                }
                delegate: ContentDelegate {
                    required property int locationId
                    required property string name
                    required property string className
                    required property string modified
                    required property string thumbnail
                    required property bool hidden
                    required property bool container
                    Layout.fillWidth: true
                    width: undefined
                    onClicked: container ? applicationWindow().openBrowse(locationId, page) : applicationWindow().openLocation(locationId, page)
                }
            }
            QQC2.Button {
                visible: children.total > children.count
                text: i18nc("@action:button %1 number", "Show All %1", children.total)
                icon.name: "folder-open"
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.largeSpacing
                onClicked: applicationWindow().openBrowse(page.shownLocation, page)
            }
        }
    }

    StatusView {
        anchors.fill: parent
        visible: page.item === null && !page.preview
        loading: page.query ? page.query.loading : false
        hasData: page.item !== null
        error: page.query ? page.query.error : ({})
        onRetry: page.refresh()
    }
}
