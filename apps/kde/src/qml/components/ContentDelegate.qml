// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A row of R2/R4: thumbnail, name, class name, modified date, hidden badge for editors, chevron for containers.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

QQC2.ItemDelegate {
    id: row

    property string name
    property string className
    property string modified
    property string thumbnail
    property bool hidden: false
    property bool container: false
    property bool showHidden: Caps.editorAvailable
    property bool current: false

    width: ListView.view ? ListView.view.width : implicitWidth
    highlighted: current
    Accessible.name: [name, className, hidden && showHidden ? i18nc("@info accessible", "hidden") : "",
                      container ? i18nc("@info accessible", "has content below") : ""].filter(s => s !== "").join(", ")
    Accessible.role: Accessible.ListItem

    contentItem: RowLayout {
        spacing: Kirigami.Units.largeSpacing
        Thumbnail {
            source: row.thumbnail
            container: row.container
            Layout.preferredWidth: Kirigami.Units.iconSizes.large + Kirigami.Units.smallSpacing
            Layout.preferredHeight: Kirigami.Units.iconSizes.large + Kirigami.Units.smallSpacing
        }
        ColumnLayout {
            spacing: 0
            Layout.fillWidth: true
            QQC2.Label {
                text: row.name
                elide: Text.ElideRight
                wrapMode: Text.Wrap
                maximumLineCount: 2
                font.weight: Font.Medium
                Layout.fillWidth: true
            }
            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                Layout.fillWidth: true
                QQC2.Label {
                    text: [row.className, row.modified ? Repo.formatDate(row.modified) : ""].filter(s => s !== "").join(" · ")
                    elide: Text.ElideRight
                    font: Kirigami.Theme.smallFont
                    color: Kirigami.Theme.disabledTextColor
                    Layout.fillWidth: true
                }
                Kirigami.Chip {
                    visible: row.hidden && row.showHidden
                    text: i18nc("@info:status", "Hidden")
                    icon.name: "view-hidden"
                    closable: false
                    checkable: false
                    enabled: false
                }
            }
        }
        Kirigami.Icon {
            source: "go-next-symbolic"
            visible: row.container
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: Kirigami.Units.iconSizes.small
            color: Kirigami.Theme.disabledTextColor
        }
    }
}
