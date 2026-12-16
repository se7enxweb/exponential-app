// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// One field of E3 through its editor (spec 9, the Core set). Datatypes without an editor show their stored value
// with "Edit on the website" (Generic).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app

ColumnLayout {
    id: fe

    required property var session
    required property int index
    readonly property int row: index
    required property string identifier
    required property string fieldName
    required property string description
    required property string datatype
    required property string editor
    required property bool required
    required property var value
    required property string error
    required property var options
    required property string stored

    spacing: Kirigami.Units.smallSpacing
    Accessible.name: fieldName

    QQC2.Label {
        text: fe.required ? i18nc("@label field name, required", "%1 (required)", fe.fieldName) : fe.fieldName
        font.weight: Font.DemiBold
        wrapMode: Text.Wrap
        Layout.fillWidth: true
        Accessible.role: Accessible.StaticText
    }

    function set(v) { session.setValue(row, v); }

    Loader {
        Layout.fillWidth: true
        sourceComponent: {
            switch (fe.editor) {
            case "text": return textEditor;
            case "email": return textEditor;
            case "textarea": return textAreaEditor;
            case "richtext": return richEditor;
            case "integer": return numberEditor;
            case "float": return numberEditor;
            case "boolean": return boolEditor;
            case "date": return dateEditor;
            case "datetime": return dateEditor;
            case "time": return timeEditor;
            case "url": return urlEditor;
            case "selection": return selectionEditor;
            case "keywords": return keywordEditor;
            case "relation": return relationEditor;
            case "relationlist": return relationEditor;
            case "image": return fileEditor;
            case "file": return fileEditor;
            default: return genericEditor;
            }
        }
    }

    QQC2.Label {
        visible: fe.description !== ""
        text: fe.description
        font: Kirigami.Theme.smallFont
        color: Kirigami.Theme.disabledTextColor
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
    Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: fe.error !== ""
        type: Kirigami.MessageType.Error
        text: App.validationMessage(fe.error)
    }

    Component {
        id: textEditor
        QQC2.TextField {
            text: fe.value || ""
            inputMethodHints: fe.editor === "email" ? Qt.ImhEmailCharactersOnly : Qt.ImhNone
            Accessible.name: fe.fieldName
            Accessible.description: fe.required ? i18nc("@info accessible", "required") : ""
            onTextEdited: fe.set(text)
        }
    }
    Component {
        id: textAreaEditor
        QQC2.TextArea {
            text: fe.value || ""
            wrapMode: TextEdit.Wrap
            Layout.minimumHeight: Kirigami.Units.gridUnit * 5
            Accessible.name: fe.fieldName
            onTextChanged: if (activeFocus) fe.set(text)
        }
    }
    Component {
        id: richEditor
        RichTextEditor {
            initialHtml: fe.value || ""
            label: fe.fieldName
            onEdited: html => fe.set(html)
        }
    }
    Component {
        id: numberEditor
        QQC2.TextField {
            text: fe.value === undefined || fe.value === null ? "" : String(fe.value)
            inputMethodHints: fe.editor === "integer" ? Qt.ImhFormattedNumbersOnly : Qt.ImhFormattedNumbersOnly
            validator: fe.editor === "integer" ? intValidator : null
            Accessible.name: fe.fieldName
            onTextEdited: fe.set(text)
            IntValidator { id: intValidator }
        }
    }
    Component {
        id: boolEditor
        QQC2.Switch {
            checked: fe.value === true
            text: checked ? i18nc("@option:check", "Yes") : i18nc("@option:check", "No")
            Accessible.name: fe.fieldName
            onToggled: fe.set(checked)
        }
    }
    Component {
        id: dateEditor
        RowLayout {
            property date current: fe.value ? new Date(fe.value) : new Date(NaN)
            QQC2.TextField {
                id: dateField
                Layout.fillWidth: true
                placeholderText: Qt.locale().dateFormat(Locale.ShortFormat)
                text: isNaN(parent.current) ? "" : parent.current.toLocaleDateString(Qt.locale(), Locale.ShortFormat)
                Accessible.name: fe.fieldName + " " + i18nc("@info accessible", "date")
                onEditingFinished: {
                    const d = Date.fromLocaleDateString(Qt.locale(), text, Locale.ShortFormat);
                    if (isNaN(d)) return;
                    const base = isNaN(parent.current) ? new Date() : parent.current;
                    d.setHours(fe.editor === "date" ? 0 : base.getHours(), fe.editor === "date" ? 0 : base.getMinutes(), 0, 0);
                    fe.set(d);
                }
            }
            QQC2.TextField {
                visible: fe.editor === "datetime"
                Layout.preferredWidth: Kirigami.Units.gridUnit * 5
                placeholderText: "hh:mm"
                text: isNaN(parent.current) ? "" : parent.current.toLocaleTimeString(Qt.locale(), "hh:mm")
                inputMask: "99:99;_"
                Accessible.name: fe.fieldName + " " + i18nc("@info accessible", "time")
                onEditingFinished: {
                    const parts = text.split(":").map(Number);
                    if (parts.length !== 2 || isNaN(parts[0]) || isNaN(parts[1])) return;
                    const d = isNaN(parent.current) ? new Date() : new Date(parent.current);
                    d.setHours(Math.min(parts[0], 23), Math.min(parts[1], 59), 0, 0);
                    fe.set(d);
                }
            }
            QQC2.Label {
                visible: fe.editor === "datetime"
                text: Qt.formatDateTime(new Date(), "t") // the device time zone, shown (spec 9)
                color: Kirigami.Theme.disabledTextColor
            }
            QQC2.ToolButton {
                icon.name: "edit-clear"
                text: i18nc("@action:button", "Clear date")
                display: QQC2.AbstractButton.IconOnly
                visible: !isNaN(parent.current)
                onClicked: fe.set(null)
            }
        }
    }
    Component {
        id: timeEditor
        QQC2.TextField {
            placeholderText: "hh:mm"
            inputMask: "99:99;_"
            text: fe.value instanceof Date ? Qt.formatTime(fe.value, "hh:mm") : (fe.value ? String(fe.value).substring(0, 5) : "")
            Accessible.name: fe.fieldName
            onEditingFinished: {
                const parts = text.split(":").map(Number);
                if (parts.length === 2 && !isNaN(parts[0]) && !isNaN(parts[1]))
                    fe.set(("0" + Math.min(parts[0], 23)).slice(-2) + ":" + ("0" + Math.min(parts[1], 59)).slice(-2) + ":00");
            }
        }
    }
    Component {
        id: urlEditor
        ColumnLayout {
            QQC2.TextField {
                id: urlInput
                Layout.fillWidth: true
                placeholderText: "https://"
                text: fe.value && fe.value.url ? fe.value.url : ""
                inputMethodHints: Qt.ImhUrlCharactersOnly
                Accessible.name: fe.fieldName + " " + i18nc("@info accessible", "address")
                onTextEdited: fe.set({ url: text, label: labelInput.text })
            }
            QQC2.TextField {
                id: labelInput
                Layout.fillWidth: true
                placeholderText: i18nc("@info:placeholder", "Label (optional)")
                text: fe.value && fe.value.label ? fe.value.label : ""
                Accessible.name: fe.fieldName + " " + i18nc("@info accessible", "label")
                onTextEdited: fe.set({ url: urlInput.text, label: text })
            }
        }
    }
    Component {
        id: selectionEditor
        ColumnLayout {
            // G6: the class contract does not say whether a selection allows several options
            QQC2.ButtonGroup { id: selGroup; exclusive: !multi.checked }
            Repeater {
                model: fe.options || []
                delegate: QQC2.CheckBox {
                    required property var modelData
                    text: modelData.name || String(modelData.id)
                    QQC2.ButtonGroup.group: selGroup
                    checked: (fe.value || []).map(Number).indexOf(Number(modelData.id)) >= 0
                    onToggled: {
                        let v = (fe.value || []).map(Number);
                        if (!multi.checked) v = [];
                        if (checked) { if (v.indexOf(Number(modelData.id)) < 0) v.push(Number(modelData.id)); }
                        else v = v.filter(x => x !== Number(modelData.id));
                        fe.set(v);
                    }
                }
            }
            QQC2.CheckBox {
                id: multi
                text: i18nc("@option:check", "Allow several")
                checked: (fe.value || []).length > 1
                font: Kirigami.Theme.smallFont
            }
        }
    }
    Component {
        id: keywordEditor
        ColumnLayout {
            Flow {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                Repeater {
                    model: fe.value || []
                    delegate: Kirigami.Chip {
                        required property string modelData
                        required property int index
                        text: modelData
                        closable: true
                        checkable: false
                        Accessible.name: i18nc("@action:button %1 keyword", "Remove %1", modelData)
                        onRemoved: { const v = (fe.value || []).slice(); v.splice(index, 1); fe.set(v); }
                    }
                }
            }
            QQC2.TextField {
                Layout.fillWidth: true
                placeholderText: i18nc("@info:placeholder", "Add a keyword and press Enter")
                Accessible.name: i18nc("@label:textbox %1 field", "Add to %1", fe.fieldName)
                onAccepted: {
                    const words = text.split(",").map(s => s.trim()).filter(s => s !== "");
                    if (!words.length) return;
                    fe.set((fe.value || []).concat(words));
                    text = "";
                }
            }
        }
    }
    Component {
        id: relationEditor
        ColumnLayout {
            readonly property var ids: fe.editor === "relation" ? (fe.value ? [fe.value] : []) : (fe.value || [])
            Repeater {
                model: parent.ids
                delegate: RowLayout {
                    required property var modelData
                    required property int index
                    property Query q: Repo.content(Number(modelData))
                    Layout.fillWidth: true
                    Kirigami.Icon { source: "document-open"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                    QQC2.Label { text: q.data ? q.data.name : ("#" + modelData); Layout.fillWidth: true; elide: Text.ElideRight }
                    QQC2.ToolButton {
                        icon.name: "go-up"; display: QQC2.AbstractButton.IconOnly; text: i18nc("@action:button", "Move up")
                        visible: fe.editor === "relationlist" && index > 0
                        onClicked: { const v = fe.value.slice(); const t = v[index - 1]; v[index - 1] = v[index]; v[index] = t; fe.set(v); }
                    }
                    QQC2.ToolButton {
                        icon.name: "list-remove"; display: QQC2.AbstractButton.IconOnly; text: i18nc("@action:button", "Remove")
                        onClicked: {
                            if (fe.editor === "relation") fe.set(null);
                            else { const v = fe.value.slice(); v.splice(index, 1); fe.set(v); }
                        }
                    }
                }
            }
            QQC2.Button {
                text: i18nc("@action:button", "Choose Content…")
                icon.name: "list-add"
                onClicked: picker.open()
            }
            ContentPickerDialog {
                id: picker
                onPicked: contentId => {
                    if (fe.editor === "relation") fe.set(contentId);
                    else if ((fe.value || []).indexOf(contentId) < 0) fe.set((fe.value || []).concat([contentId]));
                }
            }
        }
    }
    Component {
        id: fileEditor
        ColumnLayout {
            property var chosen: ({})
            RowLayout {
                Kirigami.Icon {
                    source: fe.editor === "image" ? "image-x-generic" : "text-x-generic"
                    implicitWidth: Kirigami.Units.iconSizes.medium
                    implicitHeight: implicitWidth
                }
                QQC2.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: parent.parent.chosen.path ? parent.parent.chosen.path.split("/").pop()
                        : (fe.stored ? i18nc("@info", "A file is stored. Choose one to replace it.") : i18nc("@info", "No file"))
                }
                QQC2.Button {
                    text: i18nc("@action:button", "Choose…")
                    icon.name: "document-open"
                    onClicked: fileDialog.open()
                }
            }
            QQC2.TextField {
                visible: fe.editor === "image" && parent.chosen.path !== undefined
                Layout.fillWidth: true
                placeholderText: i18nc("@info:placeholder", "Alternative text (what the image shows)")
                Accessible.name: i18nc("@label:textbox", "Alternative text")
                onTextEdited: { parent.chosen.alt = text; fe.session.setFile(fe.row, parent.chosen); }
            }
            Dialogs.FileDialog {
                id: fileDialog
                nameFilters: fe.editor === "image" ? [i18nc("@item:inlistbox", "Images (*.jpg *.jpeg *.png *.gif *.webp)")] : []
                onAccepted: {
                    const path = Uploads.localPath(selectedFile);
                    parent.chosen = { path: path, name: path.split("/").pop(), alt: "" };
                    fe.session.setFile(fe.row, parent.chosen);
                }
            }
        }
    }
    Component {
        id: genericEditor
        RowLayout {
            QQC2.Label {
                text: fe.stored || i18nc("@info", "(empty)")
                wrapMode: Text.Wrap
                color: Kirigami.Theme.disabledTextColor
                Layout.fillWidth: true
            }
            QQC2.Button {
                text: i18nc("@action:button", "Edit on the Website")
                icon.name: "internet-web-browser"
                visible: fe.session.contentId > 0
                onClicked: App.openExternal(Sites.currentSite.baseUrl + "/content/edit/" + fe.session.contentId)
            }
        }
    }
}
