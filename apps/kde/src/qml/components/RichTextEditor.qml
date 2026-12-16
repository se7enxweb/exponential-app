// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The rich text field editor (spec 9): paragraphs, H2–H4, bold, italic, link, bulleted and numbered lists, quote.
// Written as simple HTML (FieldInput format HTML); pasted HTML keeps only that subset.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

ColumnLayout {
    id: editor

    property string initialHtml
    property string label
    signal edited(string html)

    spacing: 0
    Component.onCompleted: bridge.load(initialHtml)

    RichTextBridge {
        id: bridge
        textDocument: area.textDocument
        cursorPosition: area.cursorPosition
        selectionStart: area.selectionStart
        selectionEnd: area.selectionEnd
        onContentChanged: editor.edited(html())
    }

    QQC2.ToolBar {
        Layout.fillWidth: true
        position: QQC2.ToolBar.Header
        Accessible.name: i18nc("@info accessible", "Formatting")
        contentItem: Flow {
            spacing: 0
            QQC2.ComboBox {
                id: blockStyle
                model: [i18nc("@item:inlistbox", "Paragraph"), i18nc("@item:inlistbox", "Heading 2"),
                        i18nc("@item:inlistbox", "Heading 3"), i18nc("@item:inlistbox", "Heading 4")]
                currentIndex: bridge.headingLevel >= 2 ? Math.min(bridge.headingLevel - 1, 3) : 0
                onActivated: index => bridge.setHeading(index === 0 ? 0 : index + 1)
                Accessible.name: i18nc("@label:listbox", "Text style")
                focusPolicy: Qt.NoFocus
            }
            component FormatButton: QQC2.ToolButton {
                display: QQC2.AbstractButton.IconOnly
                checkable: true
                focusPolicy: Qt.NoFocus
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: text
            }
            FormatButton { icon.name: "format-text-bold"; text: i18nc("@action:button", "Bold"); checked: bridge.bold; onClicked: bridge.toggleBold() }
            FormatButton { icon.name: "format-text-italic"; text: i18nc("@action:button", "Italic"); checked: bridge.italic; onClicked: bridge.toggleItalic() }
            FormatButton { icon.name: "insert-link"; text: i18nc("@action:button", "Link"); checked: bridge.link !== ""; onClicked: linkDialog.open() }
            FormatButton { icon.name: "format-list-unordered"; text: i18nc("@action:button", "Bulleted list"); checked: bridge.listStyle === "bullet"; onClicked: bridge.toggleList("bullet") }
            FormatButton { icon.name: "format-list-ordered"; text: i18nc("@action:button", "Numbered list"); checked: bridge.listStyle === "number"; onClicked: bridge.toggleList("number") }
            FormatButton { icon.name: "format-text-blockquote"; text: i18nc("@action:button", "Quote"); checked: bridge.quote; onClicked: bridge.toggleQuote() }
        }
    }

    QQC2.TextArea {
        id: area
        Layout.fillWidth: true
        Layout.minimumHeight: Kirigami.Units.gridUnit * 8
        textFormat: TextEdit.RichText
        wrapMode: TextEdit.Wrap
        persistentSelection: true
        Accessible.name: editor.label
        Accessible.role: Accessible.EditableText
        onCursorPositionChanged: bridge.updateFormat()
        Keys.onPressed: event => {
            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_B) { bridge.toggleBold(); event.accepted = true; }
                else if (event.key === Qt.Key_I) { bridge.toggleItalic(); event.accepted = true; }
                else if (event.key === Qt.Key_K) { linkDialog.open(); event.accepted = true; }
            }
        }
    }

    Kirigami.PromptDialog {
        id: linkDialog
        title: i18nc("@title:window", "Link")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        onOpened: { urlField.text = bridge.link; urlField.forceActiveFocus(); }
        onAccepted: bridge.setLink(urlField.text)
        QQC2.TextField {
            id: urlField
            placeholderText: "https://"
            Accessible.name: i18nc("@label:textbox", "Address of the link")
            onAccepted: linkDialog.accept()
        }
    }
}
