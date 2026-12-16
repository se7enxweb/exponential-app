// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Rich text rendered natively (spec 10): the html of a RichText field as Kirigami blocks, no web view. Same-site
// links open in the app, others in the browser. Text follows the reading scale and the user's text size.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

ColumnLayout {
    id: view

    property string html
    readonly property var blocks: Repo.richText(html)
    signal linkActivated(string url)

    spacing: Kirigami.Units.largeSpacing

    component BodyText: QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.RichText
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.06
        lineHeight: 1.35
        HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }

    Repeater {
        model: view.blocks
        // One delegate per block; inline components see modelData (the block).
        delegate: ColumnLayout {
            id: blockItem
            required property var modelData
            readonly property var block: modelData
            Layout.fillWidth: true
            spacing: 0

            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "paragraph"
                visible: active
                sourceComponent: BodyText { text: blockItem.block.html; onLinkActivated: link => view.linkActivated(link) }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "heading"
                visible: active
                sourceComponent: Kirigami.Heading {
                    level: Math.min(Math.max(blockItem.block.level, 1), 4)
                    text: blockItem.block.html
                    textFormat: Text.RichText
                    wrapMode: Text.Wrap
                    Accessible.role: Accessible.Heading
                    onLinkActivated: link => view.linkActivated(link)
                }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "list"
                visible: active
                sourceComponent: ColumnLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Accessible.role: Accessible.List
                    Repeater {
                        model: blockItem.block.items
                        delegate: RowLayout {
                            required property var modelData
                            required property int index
                            Layout.leftMargin: modelData.depth * Kirigami.Units.gridUnit
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing
                            QQC2.Label {
                                text: blockItem.block.ordered && modelData.depth === 0 ? (index + 1) + "." : (modelData.depth > 0 ? "◦" : "•")
                                Layout.alignment: Qt.AlignTop
                                Layout.minimumWidth: Kirigami.Units.gridUnit
                                horizontalAlignment: Text.AlignRight
                                Accessible.ignored: true
                            }
                            BodyText {
                                text: modelData.html
                                onLinkActivated: link => view.linkActivated(link)
                            }
                        }
                    }
                }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "quote"
                visible: active
                sourceComponent: RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Rectangle {
                        Layout.fillHeight: true
                        implicitWidth: Kirigami.Units.smallSpacing
                        radius: width / 2
                        color: App.brandColor
                    }
                    BodyText {
                        text: blockItem.block.html
                        font.italic: true
                        onLinkActivated: link => view.linkActivated(link)
                    }
                }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "pre"
                visible: active
                sourceComponent: QQC2.ScrollView {
                    QQC2.ScrollBar.vertical.policy: QQC2.ScrollBar.AlwaysOff
                    background: Rectangle { color: Kirigami.Theme.alternateBackgroundColor; radius: Kirigami.Units.cornerRadius }
                    QQC2.Label {
                        text: blockItem.block.text
                        textFormat: Text.PlainText
                        font.family: "monospace"
                        padding: Kirigami.Units.largeSpacing
                    }
                }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "table"
                visible: active
                sourceComponent: QQC2.ScrollView {
                    // wide tables scroll sideways (spec 10)
                    QQC2.ScrollBar.vertical.policy: QQC2.ScrollBar.AlwaysOff
                    GridLayout {
                        columns: blockItem.block.rows.length ? blockItem.block.rows[0].length : 1
                        columnSpacing: 0
                        rowSpacing: 0
                        Repeater {
                            model: blockItem.block.rows.reduce((all, r) => all.concat(r), [])
                            delegate: QQC2.Label {
                                required property var modelData
                                text: modelData.html
                                textFormat: Text.RichText
                                font.weight: modelData.header ? Font.DemiBold : Font.Normal
                                padding: Kirigami.Units.smallSpacing * 2
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                                Layout.maximumWidth: Kirigami.Units.gridUnit * 18
                                background: Rectangle {
                                    color: modelData.header ? Kirigami.Theme.alternateBackgroundColor : "transparent"
                                    border.color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.15)
                                    border.width: 1
                                }
                                onLinkActivated: link => view.linkActivated(link)
                            }
                        }
                    }
                }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "image"
                visible: active
                sourceComponent: ColumnLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Image {
                        Layout.fillWidth: true
                        Layout.preferredHeight: status === Image.Ready && implicitWidth > 0 ? width * implicitHeight / implicitWidth : Kirigami.Units.gridUnit * 6
                        source: Repo.image(blockItem.block.src)
                        fillMode: Image.PreserveAspectFit
                        horizontalAlignment: Image.AlignLeft
                        asynchronous: true
                        sourceSize.width: view.width * Screen.devicePixelRatio
                        Accessible.role: Accessible.Graphic
                        Accessible.name: blockItem.block.alt
                        Accessible.ignored: blockItem.block.alt === ""
                    }
                    QQC2.Label {
                        visible: blockItem.block.caption !== ""
                        text: blockItem.block.caption
                        textFormat: Text.RichText
                        wrapMode: Text.Wrap
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.disabledTextColor
                        Layout.fillWidth: true
                    }
                }
            }
            Loader {
                Layout.fillWidth: true
                active: blockItem.block.type === "hr"
                visible: active
                sourceComponent: Kirigami.Separator {}
            }
        }
    }
}
