// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// "Updated …" when the shown answer is older than 5 minutes (spec 8).
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.exponential.app

QQC2.Label {
    property var fetchedAt
    property bool old: false
    property bool offline: false
    visible: (old || offline) && text !== ""
    text: fetchedAt ? (offline ? i18nc("@info:status %1 relative time", "Saved %1", Repo.relativeTime(fetchedAt))
                               : i18nc("@info:status %1 relative time", "Updated %1", Repo.relativeTime(fetchedAt)))
                    : (offline ? i18nc("@info:status", "Saved copy") : "")
    font: Kirigami.Theme.smallFont
    color: Kirigami.Theme.disabledTextColor
}
