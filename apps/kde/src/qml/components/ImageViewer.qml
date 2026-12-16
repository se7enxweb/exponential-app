// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Images larger (spec R3: zoom, swipe through all images of the object): wheel or pinch to zoom, arrows to move.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

QQC2.Popup {
    id: viewer

    property var images: []
    property int index: 0
    readonly property var current: images.length ? images[Math.max(0, Math.min(index, images.length - 1))] : null

    parent: QQC2.Overlay.overlay
    x: 0
    y: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    modal: true
    focus: true
    padding: 0
    background: Rectangle { color: Qt.rgba(0, 0, 0, 0.92) }
    onOpened: { flick.contentWidth = flick.width; flick.contentHeight = flick.height; }

    function show(list, i) {
        images = list;
        index = i;
        open();
    }

    Shortcut { sequence: "Left"; enabled: viewer.opened && viewer.index > 0; onActivated: viewer.index-- }
    Shortcut { sequence: "Right"; enabled: viewer.opened && viewer.index < viewer.images.length - 1; onActivated: viewer.index++ }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: Kirigami.Units.gridUnit * 2
        contentWidth: width
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        PinchArea {
            width: Math.max(flick.contentWidth, flick.width)
            height: Math.max(flick.contentHeight, flick.height)
            property real initialWidth
            property real initialHeight
            onPinchStarted: { initialWidth = flick.contentWidth; initialHeight = flick.contentHeight; }
            onPinchUpdated: pinch => flick.resizeContent(Math.max(flick.width, initialWidth * pinch.scale),
                                                         Math.max(flick.height, initialHeight * pinch.scale), pinch.center)
            Image {
                width: flick.contentWidth
                height: flick.contentHeight
                source: viewer.current ? Repo.image(viewer.current.url) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                Accessible.role: Accessible.Graphic
                Accessible.name: viewer.current ? (viewer.current.alt || "") : ""
                WheelHandler {
                    onWheel: event => {
                        const f = event.angleDelta.y > 0 ? 1.15 : 1 / 1.15;
                        flick.resizeContent(Math.max(flick.width, flick.contentWidth * f), Math.max(flick.height, flick.contentHeight * f),
                                            Qt.point(event.x, event.y));
                    }
                }
            }
        }
    }

    RowLayout {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Kirigami.Units.largeSpacing
        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false
        QQC2.Label {
            visible: viewer.images.length > 1
            text: i18nc("@info %1 of %2", "%1 of %2", viewer.index + 1, viewer.images.length)
            color: "white"
        }
        QQC2.ToolButton { icon.name: "go-previous"; enabled: viewer.index > 0; visible: viewer.images.length > 1; onClicked: viewer.index--; Accessible.name: i18nc("@action:button", "Previous image") }
        QQC2.ToolButton { icon.name: "go-next"; enabled: viewer.index < viewer.images.length - 1; visible: viewer.images.length > 1; onClicked: viewer.index++; Accessible.name: i18nc("@action:button", "Next image") }
        QQC2.ToolButton { icon.name: "window-close"; onClicked: viewer.close(); Accessible.name: i18nc("@action:button", "Close") }
    }

    QQC2.Label {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.margins: Kirigami.Units.largeSpacing
        width: Math.min(implicitWidth, parent.width - Kirigami.Units.gridUnit * 4)
        visible: text !== ""
        text: viewer.current ? (viewer.current.alt || "") : ""
        color: "white"
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
    }
}
