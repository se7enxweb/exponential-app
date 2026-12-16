// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.components as Components
import org.exponential.app

// The mark of a site: its initials on the brand color (sites publish no logo through the API yet).
Components.Avatar {
    color: App.brandColor
    initialsMode: Components.Avatar.InitialsMode.UseInitials
    Accessible.ignored: true
}
