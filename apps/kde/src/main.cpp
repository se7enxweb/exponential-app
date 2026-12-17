// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "app/appcontext.h"
#include "app/services.h"
#include "core/appconfig.h"

#include "expapp-version.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedContext>
#include <KLocalizedString>
#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QNetworkAccessManager>
#include <QNetworkInformation>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QUrl>

#ifndef EXP_APP_ID
#define EXP_APP_ID "earth.exponential.AppKde"
#endif

using namespace Exp;

static QUrl argumentUrl(const QString &arg)
{
    // A deep link keeps its scheme ({urlScheme}:/browse/2); anything else may be a typed address.
    const QUrl url(arg, QUrl::StrictMode);
    return url.isValid() && !url.scheme().isEmpty() ? url : QUrl::fromUserInput(arg);
}

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    // Breeze-native widgets when the platform does not choose a style (Flatpak, other desktops).
    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE"))
        QQuickStyle::setStyle(QStringLiteral("org.kde.desktop"));

    QCoreApplication::setOrganizationName(QStringLiteral("Exponential"));
    QCoreApplication::setOrganizationDomain(QStringLiteral("exponential.earth"));
    AppContext::applyStoredLanguage();
    KLocalizedString::setApplicationDomain("exponential-app-kde");

    const auto &config = AppConfig::builtIn();
    KAboutData about(QStringLiteral("exponential-app-kde"), config.name, QStringLiteral(EXPAPP_VERSION_STRING),
                     i18nc("@info about", "Read, edit and run the content of any Exponential site."), KAboutLicense::GPL_V2,
                     i18nc("@info about", "© 2026 7x and the Exponential contributors"), QString(), config.sourceUrl);
    about.setDesktopFileName(QStringLiteral(EXP_APP_ID));
    about.setOrganizationDomain("exponential.earth");
    about.addAuthor(QStringLiteral("7x"), i18nc("@info:credit", "Development"), QStringLiteral("info@se7enx.com"),
                    QStringLiteral("https://se7enx.com"));
    about.addComponent(QStringLiteral("exponentialcms-client-qt"), i18nc("@info", "Client of the Exponential content API"),
                       QStringLiteral("0.0.2"), QStringLiteral("https://github.com/se7enxweb/exponentialcms-client-qt"),
                       KAboutLicense::LGPL_V2_1);
    about.addComponent(QStringLiteral("QtKeychain"), i18nc("@info", "Secure storage of the sign-in"), QString(),
                       QStringLiteral("https://github.com/frankosterfeld/qtkeychain"), KAboutLicense::BSDL);
    about.addComponent(QStringLiteral("Lucide"), i18nc("@info", "Icon names of the design system"), QString(),
                       QStringLiteral("https://lucide.dev"), KAboutLicense::Custom);
    about.setBugAddress(QByteArray("https://github.com/se7enxweb/exponential-app/issues"));
    about.setHomepage(config.supportUrl);
    KAboutData::setApplicationData(about);
    QGuiApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral(EXP_APP_ID)));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(QStringLiteral("url"), i18nc("@info:shell", "A link to open: %1:/browse/2, or the sign-in answer.", config.urlScheme));
    parser.process(app);
    about.processCommandLine(&parser);

    // One instance: a second start (a deep link, the browser returning from sign-in) is handed to the running one.
    KDBusService service(KDBusService::Unique);

    const auto services = Services::create(config, QStringLiteral(EXP_APP_ID),
                                           QStandardPaths::writableLocation(QStandardPaths::AppDataLocation),
                                           QStandardPaths::writableLocation(QStandardPaths::CacheLocation), &app);
    auto *context = services.app;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    services.registerQml(&engine);
    engine.load(QUrl(QStringLiteral("qrc:/qml/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;

    auto raise = [&engine] {
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst())) {
            window->show();
            window->raise();
            window->requestActivate();
        }
    };
    QObject::connect(&service, &KDBusService::activateRequested, &app, [context, raise](const QStringList &args, const QString &) {
        // args: the executable, then the arguments of the second start
        for (int i = 1; i < args.size(); ++i)
            context->openUrl(argumentUrl(args.at(i)));
        raise();
    });
    for (const auto &arg : parser.positionalArguments())
        context->openUrl(argumentUrl(arg));

    services.flushPendingSaves();
    return app.exec();
}
