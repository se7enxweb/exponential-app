// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A screen whose operations the site does not offer explains which setting would switch them on (spec 15),
// instead of showing a broken screen.
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.PlaceholderMessage {
    property string set
    icon.name: "preferences-other"
    text: i18nc("@info:placeholder", "Not switched on for this site")
    explanation: i18nc("@info %1 is a setting line", "The site administrator can switch this on with the setting %1 in rest.ini, [ApiOperationSettings].", "EnabledSetList[]=" + set)
}
