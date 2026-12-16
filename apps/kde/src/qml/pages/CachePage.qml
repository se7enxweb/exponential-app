// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A5 Cache: the status of the site's caches, and a purge of the whole site, one subtree or named cache tags, always
// after a confirmation that says exactly what is purged.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property Query status: Repo.operation("GET", "/cache/status")
    property string scope: "subtree" // all | subtree | tags
    property int subtree: 0
    property Query subtreeQuery: subtree > 0 ? Repo.location(subtree) : null
    readonly property var tags: scope === "all" ? ["ez-all"]
        : scope === "subtree" ? (subtree > 0 ? ["p" + subtree, "l" + subtree] : [])
        : tagField.text.split(/[\s,]+/).filter(t => /^[a-z][a-z0-9_:-]{0,63}$/.test(t))

    title: i18nc("@title", "Cache")
    function refresh() { status.refresh(); }

    function purge() {
        const body = page.scope === "all" ? { all: true } : { tags: page.tags };
        const q = Repo.operation("POST", "/cache/purge", {}, body);
        q.finished.connect(ok => {
            applicationWindow().showPassiveNotification(ok ? i18nc("@info", "The cache was purged.") : App.errorMessage(q.error), ok ? "short" : "long");
            page.refresh();
        });
    }

    Kirigami.PromptDialog {
        id: confirm
        title: i18nc("@title:window", "Purge the Cache?")
        subtitle: page.scope === "all" ? i18nc("@info", "Every cached page and answer of the site is purged. The site is slower until the cache is warm again.")
            : page.scope === "subtree" ? i18nc("@info %1 name", "Everything cached for “%1” and below it is purged.", page.subtreeQuery && page.subtreeQuery.data ? page.subtreeQuery.data.name : "")
            : i18nc("@info %1 list of tags", "The entries of these cache tags are purged: %1", page.tags.join(", "))
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18nc("@action:button", "Purge")
                icon.name: "edit-clear-all"
                onTriggered: { confirm.close(); page.purge(); }
            },
            Kirigami.Action {
                text: i18nc("@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirm.close()
            }
        ]
    }

    Kirigami.Dialog {
        id: picker
        title: i18nc("@title:window", "Choose a Section")
        preferredWidth: Kirigami.Units.gridUnit * 26
        preferredHeight: Kirigami.Units.gridUnit * 24
        LocationPicker { onChosen: id => { page.subtree = id; picker.close(); } }
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        FeatureOffCard {
            Layout.fillWidth: true
            visible: page.status.error.kind === "disabled" || page.status.error.kind === "notFound"
            set: "cache"
        }

        Kirigami.FormLayout {
            visible: page.status.hasData
            readonly property var d: page.status.data || ({})
            Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18nc("@title:group", "Status") }
            QQC2.Label {
                Kirigami.FormData.label: i18nc("@label", "Page cache:")
                text: parent.d.http ? (parent.d.http.enabled ? i18nc("@info:status", "On") : i18nc("@info:status", "Off")) : "–"
            }
            QQC2.Label {
                Kirigami.FormData.label: i18nc("@label", "Hits and misses:")
                visible: !!parent.d.http && parent.d.http.hits !== undefined
                text: parent.d.http ? i18nc("@info", "%1 hits, %2 misses, %3 stored", parent.d.http.hits, parent.d.http.misses, parent.d.http.stores) : ""
            }
            QQC2.Label {
                Kirigami.FormData.label: i18nc("@label", "API answers:")
                visible: !!parent.d.responses
                text: parent.d.responses ? i18nc("@info %1 count %2 size", "%1 entries, %2", parent.d.responses.entries || 0, Repo.formatBytes(parent.d.responses.bytes || 0)) : ""
            }
        }

        Kirigami.FormLayout {
            visible: !page.status.hasError || page.status.error.kind === "network"
            Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18nc("@title:group", "Purge") }
            QQC2.RadioButton {
                Kirigami.FormData.label: i18nc("@label", "What:")
                text: i18nc("@option:radio", "One section and everything below it")
                checked: page.scope === "subtree"
                onToggled: page.scope = "subtree"
            }
            RowLayout {
                visible: page.scope === "subtree"
                QQC2.Label {
                    text: page.subtreeQuery && page.subtreeQuery.data ? page.subtreeQuery.data.name : i18nc("@info", "No section chosen")
                }
                QQC2.Button { text: i18nc("@action:button", "Choose…"); icon.name: "folder-open"; onClicked: picker.open() }
            }
            QQC2.RadioButton {
                text: i18nc("@option:radio", "Cache tags")
                checked: page.scope === "tags"
                onToggled: page.scope = "tags"
            }
            QQC2.TextField {
                id: tagField
                visible: page.scope === "tags"
                placeholderText: "c329 l331"
                Accessible.name: i18nc("@label:textbox", "Cache tags")
            }
            QQC2.RadioButton {
                text: i18nc("@option:radio", "The whole site")
                checked: page.scope === "all"
                onToggled: page.scope = "all"
            }
            QQC2.Button {
                text: i18nc("@action:button", "Purge…")
                icon.name: "edit-clear-all"
                enabled: page.tags.length > 0
                onClicked: confirm.open()
            }
        }
    }
}
