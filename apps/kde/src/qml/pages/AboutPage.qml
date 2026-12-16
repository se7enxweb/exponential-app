// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// S2 About (spec section 4): program, version, copyright, license (full text), credits, support, extending, building
// your own, links. Every value comes from the build info or the white-label configuration.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import org.exponential.app

FormCard.FormCardPage {
    id: page

    readonly property var info: App.buildInfo
    title: i18nc("@title %1 app name", "About %1", App.name)

    // 1. Program
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.smallSpacing
        Image {
            source: "qrc:/brand/mark.svg"
            sourceSize.width: Kirigami.Units.iconSizes.enormous
            sourceSize.height: Kirigami.Units.iconSizes.enormous
            Layout.alignment: Qt.AlignHCenter
            Accessible.ignored: true
        }
        Kirigami.Heading {
            level: 1
            text: App.name
            Layout.alignment: Qt.AlignHCenter
            Accessible.role: Accessible.Heading
        }
        QQC2.Label {
            text: i18nc("@info about", "Built on the Exponential App")
            color: Kirigami.Theme.disabledTextColor
            Layout.alignment: Qt.AlignHCenter
        }
    }

    // 2. Version
    FormCard.FormHeader { title: i18nc("@title:group", "Version") }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: App.versionSummary
            Accessible.name: App.versionSummary.split("\n").join(". ")
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "edit-copy"
            text: i18nc("@action:button", "Copy")
            onClicked: {
                App.copyToClipboard(App.versionSummary);
                applicationWindow().showPassiveNotification(i18nc("@info", "Copied."));
            }
        }
    }

    // 3. Documentation (owner: directly under the version, doc.exponential.earth first and most prominent)
    FormCard.FormHeader { title: i18nc("@title:group", "Documentation") }
    FormCard.FormCard {
        FormCard.AbstractFormDelegate {
            id: docsLink
            objectName: "about-docs"
            readonly property string url: App.support.docsUrl
            Accessible.name: i18nc("@action:button", "doc.exponential.earth — Documentation") + ", " + url
            Accessible.role: Accessible.Link
            onClicked: App.openExternal(url)
            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: "documentation"
                    color: App.brandColor
                    implicitWidth: Kirigami.Units.iconSizes.medium
                    implicitHeight: implicitWidth
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    QQC2.Label {
                        text: i18nc("@action:button", "doc.exponential.earth — Documentation")
                        font.weight: Font.Bold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        color: App.brandColor
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    QQC2.Label {
                        text: docsLink.url
                        color: Kirigami.Theme.disabledTextColor
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }
                Kirigami.Icon { source: "open-link"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
            }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate { objectName: "about-headless"; icon.name: "documentation"; text: i18nc("@action:button", "Headless contract guide"); description: App.support.headlessGuideUrl; onClicked: App.openExternal(description) }
        FormCard.FormButtonDelegate { objectName: "about-oauth"; icon.name: "documentation"; text: i18nc("@action:button", "OAuth for apps guide"); description: App.support.oauthGuideUrl; onClicked: App.openExternal(description) }
        FormCard.FormButtonDelegate { objectName: "about-ezpedia"; icon.name: "documentation"; text: "eZpedia"; description: App.support.wikiUrl; onClicked: App.openExternal(description) }
        FormCard.FormButtonDelegate { objectName: "about-website"; icon.name: "internet-web-browser"; text: "exponential.earth"; description: App.support.websiteUrl; onClicked: App.openExternal(description) }
    }

    // 4. Try it online
    FormCard.FormHeader { title: i18nc("@title:group", "Try it online") }
    FormCard.FormCard {
        FormCard.FormButtonDelegate { objectName: "about-try-flutter"; icon.name: "internet-web-browser"; text: i18nc("@action:button", "Flutter web app"); description: App.support.flutterWebUrl; onClicked: App.openExternal(description) }
        FormCard.FormButtonDelegate { objectName: "about-try-web"; icon.name: "internet-web-browser"; text: i18nc("@action:button", "Web app"); description: App.support.webAppUrl; onClicked: App.openExternal(description) }
        FormCard.FormButtonDelegate { objectName: "about-try-web-about"; icon.name: "help-about"; text: i18nc("@action:button", "About the web app"); description: App.support.webAppAboutUrl; onClicked: App.openExternal(description) }
    }

    // 5. Copyright, 6. License
    FormCard.FormHeader { title: i18nc("@title:group", "Copyright and License") }
    FormCard.FormCard {
        FormCard.FormTextDelegate { text: App.copyright }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "license"
            text: i18nc("@action:button", "GNU General Public License v2.0 or later (GPL-2.0-or-later)")
            onClicked: licenseDialog.open()
        }
    }

    // 7. Credits
    FormCard.FormHeader { title: i18nc("@title:group", "Credits") }
    FormCard.FormCard {
        FormCard.FormTextDelegate { text: "7x"; description: i18nc("@info", "Development") }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextDelegate {
            text: i18nc("@info", "Contributors")
            description: (page.info.contributors || []).join(", ")
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextDelegate { text: i18nc("@info", "The Exponential community") }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextDelegate {
            text: i18nc("@info", "Open-source components")
            description: "Qt (LGPL-3.0), KDE Frameworks: Kirigami, Kirigami Addons, KI18n, KCoreAddons, KDBusAddons, KColorScheme, KConfig (LGPL-2.0-or-later), "
                         + "QtKeychain (BSD-3-Clause), exponentialcms-client-qt (MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later), "
                         + "Breeze icons (LGPL-3.0), SQLite (public domain)"
        }
    }

    // 8. Support
    FormCard.FormHeader { title: i18nc("@title:group", "Support") }
    FormCard.FormCard {
        FormCard.FormButtonDelegate { icon.name: "internet-services"; text: i18nc("@action:button", "Forum"); description: App.support.forumUrl; onClicked: App.openExternal(App.support.forumUrl) }
        FormCard.FormButtonDelegate { icon.name: "documentation"; text: "eZpedia"; description: App.support.wikiUrl; onClicked: App.openExternal(App.support.wikiUrl) }
        FormCard.FormButtonDelegate { icon.name: "tools-report-bug"; text: i18nc("@action:button", "Report an Issue"); description: App.support.issuesUrl; onClicked: App.openExternal(App.support.issuesUrl) }
        FormCard.FormButtonDelegate { icon.name: "help-contents"; text: i18nc("@action:button", "Commercial Support by 7x"); description: App.support.commercialUrl; onClicked: App.openExternal(App.support.commercialUrl) }
    }

    // 9. Extending, 10. Build your own
    FormCard.FormHeader { title: i18nc("@title:group", "Extending and Building Your Own") }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: i18nc("@info", "White-label configuration")
            description: i18nc("@info", "Name, colors, sites and features come from config/app.config.json; build with -DEXP_APP_CONFIG=<file> and -DEXP_APP_ID=<id>.")
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextDelegate {
            text: i18nc("@info", "Field editors")
            description: i18nc("@info", "A datatype gets its editor in apps/kde/src/core/fieldcodec.cpp (editorFor) and apps/kde/src/qml/components/FieldEditor.qml.")
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextDelegate {
            text: i18nc("@info", "Client libraries")
            description: "exponentialcms-client-qt (C++/Qt), exponentialcms-client-vala, exponentialcms_client (Dart), Swift, Kotlin, TypeScript"
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "vcs-normal"
            text: i18nc("@action:button", "Source Code and Build Instructions")
            description: App.sourceUrl
            onClicked: App.openExternal(App.sourceUrl + "/tree/main/apps/kde")
        }
    }

    // 11. Links
    FormCard.FormHeader { title: i18nc("@title:group", "Links") }
    FormCard.FormCard {
        FormCard.FormButtonDelegate { icon.name: "internet-web-browser"; text: "exponential.earth"; onClicked: App.openExternal(App.support.websiteUrl) }
        FormCard.FormButtonDelegate { icon.name: "documentation"; text: "doc.exponential.earth"; onClicked: App.openExternal(App.support.docsUrl) }
    }

    Kirigami.Dialog {
        id: licenseDialog
        title: "GPL-2.0-or-later"
        preferredWidth: Kirigami.Units.gridUnit * 36
        preferredHeight: Kirigami.Units.gridUnit * 36
        standardButtons: Kirigami.Dialog.Close
        QQC2.TextArea {
            readOnly: true
            text: App.licenseText
            font.family: "monospace"
            wrapMode: TextEdit.Wrap
            Accessible.name: i18nc("@info accessible", "License text")
        }
    }
}
