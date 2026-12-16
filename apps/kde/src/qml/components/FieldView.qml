// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// One field of R3 through its renderer (spec 4 R3, spec 10): rich text, images (zoom), files, relations, links,
// dates, maps, tags (chips that search), and a readable fallback for everything else.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

ColumnLayout {
    id: field

    property string label
    property string datatype
    property var value
    property bool showLabel: true

    signal linkActivated(string url)
    signal openContent(int contentId, int locationId)
    signal searchTag(string tag)
    signal zoomImage(var image)

    readonly property string kind: {
        const v = value;
        if (v === null || v === undefined || v === "")
            return "empty";
        if (typeof v === "boolean")
            return "boolean";
        if (typeof v === "number")
            return "number";
        if (typeof v === "string")
            return /^\d{4}-\d{2}-\d{2}T/.test(v) ? "date" : "text";
        if (Array.isArray(v)) {
            if (v.length === 0)
                return "empty";
            if (typeof v[0] === "string")
                return "tags";
            if (v[0] && v[0].classIdentifier !== undefined)
                return "relations";
            if (v[0] && v[0].name !== undefined && Object.keys(v[0]).length <= 3)
                return "names";
            return "generic";
        }
        if (v.html !== undefined || v.text !== undefined && v.links !== undefined)
            return (v.html || v.text) ? "richtext" : "empty";
        if (v.variations !== undefined)
            return v.url ? "image" : "empty";
        if (v.fileName !== undefined)
            return "file";
        if (v.classIdentifier !== undefined)
            return "relations";
        if (v.latitude !== undefined)
            return "map";
        if (v.url !== undefined)
            return "link";
        if (v.average !== undefined)
            return "rating";
        if (v.price !== undefined)
            return "price";
        return "generic";
    }

    visible: kind !== "empty"
    spacing: Kirigami.Units.smallSpacing

    Kirigami.Heading {
        visible: field.showLabel && field.kind !== "richtext" && field.kind !== "image"
        text: field.label
        level: 5
        color: Kirigami.Theme.disabledTextColor
        Layout.fillWidth: true
        Accessible.role: Accessible.Heading
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "richtext"
        visible: active
        sourceComponent: RichTextView {
            html: field.value.html || ("<p>" + (field.value.text || "") + "</p>")
            onLinkActivated: url => field.linkActivated(url)
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "image"
        visible: active
        sourceComponent: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            QQC2.AbstractButton {
                id: imageButton
                Layout.fillWidth: true
                Layout.preferredHeight: img.status === Image.Ready && img.implicitWidth > 0
                    ? Math.min(width * img.implicitHeight / img.implicitWidth, Kirigami.Units.gridUnit * 30) : Kirigami.Units.gridUnit * 10
                Accessible.name: field.value.alt ? i18nc("@action:button %1 alt text", "Image: %1. Show larger", field.value.alt)
                                                 : i18nc("@action:button", "Show image larger")
                onClicked: field.zoomImage(field.value)
                contentItem: Image {
                    id: img
                    source: Repo.image(Repo.imageVariation(field.value, "large"))
                    fillMode: Image.PreserveAspectFit
                    horizontalAlignment: Image.AlignLeft
                    asynchronous: true
                    sourceSize.width: imageButton.width * Screen.devicePixelRatio
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
            QQC2.Label {
                visible: !!field.value.alt
                text: field.value.alt || ""
                font: Kirigami.Theme.smallFont
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                Accessible.ignored: true
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "text" || field.kind === "number" || field.kind === "date" || field.kind === "boolean"
        visible: active
        sourceComponent: QQC2.Label {
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: field.kind === "date" ? Repo.formatDate(field.value, field.datatype !== "ezdate")
                : field.kind === "boolean" ? (field.value ? i18nc("@info boolean field", "Yes") : i18nc("@info boolean field", "No"))
                : field.kind === "number" ? Number(field.value).toLocaleString(Qt.locale(), "f", Number.isInteger(field.value) ? 0 : 2)
                : String(field.value)
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "tags"
        visible: active
        sourceComponent: Flow {
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: field.value
                delegate: Kirigami.Chip {
                    required property string modelData
                    text: modelData
                    closable: false
                    checkable: false
                    icon.name: "tag"
                    Accessible.name: i18nc("@action:button %1 tag", "Search for %1", modelData)
                    onClicked: field.searchTag(modelData)
                }
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "relations"
        visible: active
        sourceComponent: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: Array.isArray(field.value) ? field.value : [field.value]
                delegate: Kirigami.AbstractCard {
                    required property var modelData
                    Layout.fillWidth: true
                    showClickFeedback: true
                    Accessible.name: modelData.name
                    Accessible.role: Accessible.Link
                    onClicked: field.openContent(modelData.id, modelData.mainLocationId || 0)
                    contentItem: RowLayout {
                        Kirigami.Icon { source: "document-open"; implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth }
                        QQC2.Label { text: modelData.name; elide: Text.ElideRight; Layout.fillWidth: true }
                        Kirigami.Icon { source: "go-next-symbolic"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                    }
                }
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "link"
        visible: active
        sourceComponent: Kirigami.UrlButton {
            url: field.value.url
            text: field.value.text || field.value.label || field.value.url
            horizontalAlignment: Text.AlignLeft
            wrapMode: Text.Wrap
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "file"
        visible: active
        sourceComponent: RowLayout {
            Kirigami.Icon { source: "text-x-generic"; implicitWidth: Kirigami.Units.iconSizes.medium; implicitHeight: implicitWidth }
            ColumnLayout {
                spacing: 0
                Layout.fillWidth: true
                QQC2.Label { text: field.value.fileName || ""; elide: Text.ElideMiddle; Layout.fillWidth: true }
                QQC2.Label {
                    text: [field.value.mimeType || "", field.value.size ? Repo.formatBytes(field.value.size) : ""].filter(s => s).join(" · ")
                    font: Kirigami.Theme.smallFont
                    color: Kirigami.Theme.disabledTextColor
                }
            }
            QQC2.Button {
                text: i18nc("@action:button", "Open")
                icon.name: "document-open"
                enabled: !!field.value.url
                onClicked: App.openExternal(field.value.url)
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "map"
        visible: active
        sourceComponent: RowLayout {
            QQC2.Label {
                text: field.value.address || (Number(field.value.latitude).toFixed(5) + ", " + Number(field.value.longitude).toFixed(5))
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            QQC2.Button {
                text: i18nc("@action:button", "Open in Maps")
                icon.name: "mark-location"
                onClicked: App.openExternal("https://www.openstreetmap.org/?mlat=" + field.value.latitude + "&mlon=" + field.value.longitude
                                            + "#map=16/" + field.value.latitude + "/" + field.value.longitude)
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "rating"
        visible: active
        sourceComponent: QQC2.Label {
            text: i18ncp("@info %1 average, %2 count", "%2 (%1 rating)", "%2 (%1 ratings)", field.value.count || 0,
                         Number(field.value.average || 0).toLocaleString(Qt.locale(), "f", 1))
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "price"
        visible: active
        sourceComponent: QQC2.Label {
            text: Number(field.value.incVat !== undefined ? field.value.incVat : field.value.price).toLocaleCurrencyString(Qt.locale())
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "names"
        visible: active
        sourceComponent: QQC2.Label {
            text: field.value.map(v => v.name).join(", ")
            wrapMode: Text.Wrap
        }
    }

    Loader {
        Layout.fillWidth: true
        active: field.kind === "generic"
        visible: active
        sourceComponent: QQC2.Label {
            // A value the app has no renderer for: its readable parts, never raw JSON.
            function describe(v) {
                if (v === null || v === undefined) return "";
                if (Array.isArray(v)) return v.map(describe).filter(s => s !== "").join(", ");
                if (typeof v === "object") {
                    const parts = [];
                    for (const k in v) {
                        if (k === "href" || k === "url" || k === "raw") continue;
                        const d = describe(v[k]);
                        if (d !== "") parts.push(d);
                    }
                    return parts.join(" · ");
                }
                return String(v);
            }
            text: describe(field.value)
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
        }
    }
}
