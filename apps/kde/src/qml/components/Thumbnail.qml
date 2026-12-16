// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import org.kde.kirigami as Kirigami

// A list thumbnail: the image (alias "small") or the class icon. Decorative for screen readers: the row names it.
Rectangle {
    id: thumb
    property string source
    property bool container: false
    implicitWidth: Kirigami.Units.iconSizes.huge
    implicitHeight: Kirigami.Units.iconSizes.huge
    radius: Kirigami.Units.cornerRadius
    color: Kirigami.Theme.alternateBackgroundColor
    clip: true
    Accessible.ignored: true

    Image {
        id: img
        anchors.fill: parent
        source: thumb.source
        sourceSize.width: width * Screen.devicePixelRatio
        sourceSize.height: height * Screen.devicePixelRatio
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: status === Image.Ready
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
    }
    Kirigami.Icon {
        anchors.centerIn: parent
        width: Kirigami.Units.iconSizes.medium
        height: width
        visible: img.status !== Image.Ready
        source: thumb.container ? "folder" : "text-x-generic"
        color: Kirigami.Theme.disabledTextColor
    }
}
