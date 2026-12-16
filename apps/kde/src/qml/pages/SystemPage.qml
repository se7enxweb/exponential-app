// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A6 System: the health checks, the versions and schema hash, the feature sets switched on, the siteaccess and its
// languages, and a diagnostic summary to copy (no secrets, no personal data).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.exponential.app
import "../components"

Kirigami.ScrollablePage {
    id: page

    property Query health: (Caps.sets.indexOf("health") >= 0) ? Repo.operation("GET", "/health/status") : null
    readonly property var h: health && health.data ? health.data : null

    title: i18nc("@title", "System")
    function refresh() { if (health) health.refresh(); Caps.refresh(); }

    actions: [
        Kirigami.Action {
            icon.name: "edit-copy"
            text: i18nc("@action:button", "Copy Diagnostic Summary")
            onTriggered: {
                App.copyToClipboard(Caps.diagnosticSummary());
                applicationWindow().showPassiveNotification(i18nc("@info", "Copied."));
            }
        },
        Kirigami.Action {
            icon.name: "view-refresh"
            text: i18nc("@action:button", "Refresh")
            displayHint: Kirigami.DisplayHint.IconOnly
            onTriggered: page.refresh()
        }
    ]

    Kirigami.FormLayout {
        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18nc("@title:group", "Health") }
        Repeater {
            model: page.h && page.h.checks ? page.h.checks : []
            delegate: RowLayout {
                required property var modelData
                Kirigami.FormData.label: modelData.name + ":"
                Kirigami.Icon {
                    source: modelData.ok ? "dialog-ok" : "dialog-error"
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: implicitWidth
                    Accessible.ignored: true
                }
                QQC2.Label {
                    text: (modelData.ok ? i18nc("@info:status", "OK") : i18nc("@info:status", "Failing"))
                          + (modelData.ms !== undefined ? " · " + i18nc("@info milliseconds", "%1 ms", Number(modelData.ms).toLocaleString(Qt.locale(), "f", 1)) : "")
                          + (modelData.message ? " · " + modelData.message : "")
                    color: modelData.ok ? Kirigami.Theme.textColor : Kirigami.Theme.negativeTextColor
                }
            }
        }
        QQC2.Label {
            visible: !(Caps.sets.indexOf("health") >= 0)
            Kirigami.FormData.label: i18nc("@label", "Checks:")
            text: i18nc("@info", "Not switched on for this site (EnabledSetList[]=health)")
            color: Kirigami.Theme.disabledTextColor
        }
        QQC2.Label {
            visible: page.health !== null && page.health.hasError
            Kirigami.FormData.label: i18nc("@label", "Checks:")
            text: page.health ? App.errorMessage(page.health.error) : ""
            wrapMode: Text.Wrap
        }
        QQC2.Label {
            visible: !!(page.h && page.h.queue)
            Kirigami.FormData.label: i18nc("@label", "Job queue:")
            text: page.h && page.h.queue ? i18ncp("@info", "%1 worker", "%1 workers", page.h.queue.workers || 0) : ""
        }
        QQC2.Label {
            visible: !!(page.h && page.h.search)
            Kirigami.FormData.label: i18nc("@label", "Search engine:")
            text: page.h && page.h.search ? page.h.search.engine : ""
        }

        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18nc("@title:group", "Versions") }
        QQC2.Label { Kirigami.FormData.label: i18nc("@label", "Exponential:"); text: Caps.version.kernel || "–" }
        QQC2.Label { Kirigami.FormData.label: i18nc("@label", "Content API:"); text: Caps.version.api ? String(Caps.version.api) : "–" }
        QQC2.Label { Kirigami.FormData.label: i18nc("@label", "Schema hash:"); text: Caps.version.schemaHash || "–"; font.family: "monospace" }
        QQC2.Label { Kirigami.FormData.label: i18nc("@label", "PHP:"); visible: !!(page.h && page.h.php); text: page.h ? (page.h.php || "") : "" }

        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18nc("@title:group", "This Site") }
        QQC2.Label { Kirigami.FormData.label: i18nc("@label", "Siteaccess:"); text: Caps.siteaccess.name || Caps.version.siteaccess || "–" }
        QQC2.Label {
            Kirigami.FormData.label: i18nc("@label", "Languages:")
            text: (Caps.translations || []).map(t => t.name || t.code).join(", ") || ((Caps.siteaccess.languages || []).join(", ") || "–")
            wrapMode: Text.Wrap
        }
        QQC2.Label { Kirigami.FormData.label: i18nc("@label", "GraphQL:"); text: Caps.graphql ? i18nc("@info:status", "On") : i18nc("@info:status", "Off") }
        Flow {
            Kirigami.FormData.label: i18nc("@label", "Feature sets:")
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: Caps.sets
                delegate: Kirigami.Chip { required property string modelData; text: modelData; closable: false; checkable: false }
            }
            QQC2.Label { visible: Caps.sets.length === 0; text: i18nc("@info", "None"); color: Kirigami.Theme.disabledTextColor }
        }
    }
}
