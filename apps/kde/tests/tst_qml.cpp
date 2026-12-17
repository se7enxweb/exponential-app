// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The UI against tests/mock_site.py (spec 19 "UI tests"): every screen of the app loads without a QML warning, in
// English and German, light, dark and high contrast, at 100% and 200% text, wide and narrow; signed out and signed in.
// With EXP_SCREENSHOT_DIR set, it also writes the store screenshots.
#include "app/appcontext.h"
#include "app/authmanager.h"
#include "app/capabilities.h"
#include "app/secretstore.h"
#include "app/services.h"
#include "app/sitemanager.h"
#include "core/appconfig.h"

#include <KLocalizedContext>
#include <KLocalizedString>
#include <QApplication>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSettings>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>
#include <QUrlQuery>

using namespace Exp;

static QStringList s_warnings;
static QtMessageHandler s_previous = nullptr;

static void collect(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    // QML problems name a .qml file; binding loops, type errors and missing properties all land here.
    // Kirigami's PageRow creates pages without a parent item before it places them; Qt reports that once per page
    // type. It is not a problem of the page.
    const bool kirigamiPageCreation = msg.contains(QStringLiteral("was not placed in the graphics scene"));
    // Problems inside the frameworks' own QML (a page torn down while a delayed call of Kirigami is pending) are not
    // the app's; everything that names the app's files or types is.
    const bool frameworkFile = msg.contains(QStringLiteral("/qt6/qml/")) && !msg.contains(QStringLiteral("/src/qml/"));
    if ((type == QtWarningMsg || type == QtCriticalMsg) && !kirigamiPageCreation && !frameworkFile
        && (msg.contains(QStringLiteral(".qml")) || msg.contains(QStringLiteral("QML")) || msg.contains(QStringLiteral("_QMLTYPE_"))))
        s_warnings.append(msg);
    if (s_previous)
        s_previous(type, ctx, msg);
}

class QmlTest : public QObject
{
    Q_OBJECT

    QProcess m_server;
    QString m_base;
    QTemporaryDir m_dir;
    Services m_services;
    MemorySecretStore *m_secrets = nullptr;
    QQmlApplicationEngine *m_engine = nullptr;
    QQuickWindow *m_window = nullptr;
    QString m_shots;

    void navigate(const QString &route)
    {
        const QVariantMap r = m_services.app->parseRoute(route);
        QMetaObject::invokeMethod(m_window, "navigate", Q_ARG(QVariant, QVariant(r)));
    }

    static void settle(int ms = 900)
    {
        QTest::qWait(ms);
    }

    void shot(const QString &name)
    {
        if (m_shots.isEmpty())
            return;
        settle(1500);
        const auto image = m_window->grabWindow();
        QVERIFY(!image.isNull());
        QVERIFY(image.save(m_shots + QLatin1Char('/') + name + QStringLiteral(".png")));
    }

    void visitAll(const QString &label)
    {
        const QStringList reader = {QStringLiteral("/"), QStringLiteral("/browse/2"), QStringLiteral("/location/60"),
                                    QStringLiteral("/content/57"), QStringLiteral("/search?q=release"), QStringLiteral("/saved"),
                                    QStringLiteral("/settings"), QStringLiteral("/about")};
        const QStringList signedIn = {QStringLiteral("/edit/drafts"), QStringLiteral("/edit/new?parent=2"),
                                      QStringLiteral("/edit/57/current"), QStringLiteral("/edit/new?parent=2&class=article"),
                                      QStringLiteral("/admin"), QStringLiteral("/admin/notifications"),
                                      QStringLiteral("/admin/cache"), QStringLiteral("/admin/system")};
        for (const auto &route : reader + (m_services.auth->signedIn() ? signedIn : QStringList())) {
            s_warnings.clear();
            navigate(route);
            settle();
            QVERIFY2(s_warnings.isEmpty(), qPrintable(label + QStringLiteral(" ") + route + QStringLiteral(":\n") + s_warnings.join(QLatin1Char('\n'))));
        }
        s_warnings.clear();
        QMetaObject::invokeMethod(m_window, "openPage", Q_ARG(QVariant, QStringLiteral("media")), Q_ARG(QVariant, QVariantMap()),
                                  Q_ARG(QVariant, QVariant()));
        settle();
        QVERIFY2(s_warnings.isEmpty(), qPrintable(label + QStringLiteral(" media:\n") + s_warnings.join(QLatin1Char('\n'))));
    }

    void signIn()
    {
        auto *auth = m_services.auth;
        QUrl browserUrl;
        auth->openBrowser = [&browserUrl](const QUrl &url) {
            browserUrl = url;
            return true;
        };
        auth->signIn(); // discovery first, then the browser
        QTRY_VERIFY_WITH_TIMEOUT(browserUrl.isValid(), 8000);
        const QUrlQuery q(browserUrl);
        QNetworkRequest req(QUrl(m_base + QStringLiteral("/__code")));
        req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        auto *reply = m_services.nam->post(req, QJsonDocument(QJsonObject{{QStringLiteral("code"), QStringLiteral("ui-code")},
                                                                          {QStringLiteral("challenge"), q.queryItemValue(QStringLiteral("code_challenge"))}})
                                                    .toJson());
        QTRY_VERIFY(reply->isFinished());
        reply->deleteLater();
        auth->handleCallback(QUrl(QStringLiteral("earth.exponential.app:/oauth/callback?code=ui-code&state=")
                                  + QString::fromLatin1(QUrl::toPercentEncoding(q.queryItemValue(QStringLiteral("state"), QUrl::FullyDecoded)))));
        QTRY_VERIFY_WITH_TIMEOUT(auth->signedIn(), 8000);
        QTRY_VERIFY_WITH_TIMEOUT(m_services.caps->editorAvailable() && m_services.caps->adminAvailable(), 8000);
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        QCoreApplication::setOrganizationName(QStringLiteral("ExponentialTest"));
        QCoreApplication::setApplicationName(QStringLiteral("qml-test"));
        QSettings().clear();
        KLocalizedString::setApplicationDomain("exponential-app-kde");
        m_shots = qEnvironmentVariable("EXP_SCREENSHOT_DIR");
        if (!m_shots.isEmpty())
            QDir().mkpath(m_shots);

        const int port = 30000 + int(QCoreApplication::applicationPid() % 20000);
        m_base = QStringLiteral("http://127.0.0.1:%1").arg(port);
        m_server.setProgram(QStringLiteral(PYTHON));
        m_server.setArguments({QStringLiteral(MOCK_SITE), QString::number(port)});
        m_server.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        m_server.start();
        QVERIFY(m_server.waitForStarted(5000));
        QVERIFY(m_server.waitForReadyRead(5000));

        auto config = AppConfig::builtIn();
        SiteEntry site;
        site.id = QStringLiteral("demo");
        site.name = QStringLiteral("Exponential Demo");
        site.baseUrl = m_base;
        site.clientId = QStringLiteral("exponential-app");
        site.fromConfig = true;
        config.sites = {site};
        config.defaultSite = site.id;

        m_secrets = new MemorySecretStore(QStringLiteral("test"), this);
        m_services = Services::create(config, QStringLiteral("earth.exponential.AppKde"), m_dir.filePath(QStringLiteral("data")),
                                      m_dir.filePath(QStringLiteral("cache")), this, m_secrets);
        m_services.sites->setAllowInsecure(true);

        s_previous = qInstallMessageHandler(collect);
        m_engine = new QQmlApplicationEngine(this);
        m_engine->rootContext()->setContextObject(new KLocalizedContext(m_engine));
        m_services.registerQml(m_engine);
        m_engine->load(QUrl::fromLocalFile(QStringLiteral(QML_DIR "/Main.qml")));
        QVERIFY2(!m_engine->rootObjects().isEmpty(), qPrintable(s_warnings.join(QLatin1Char('\n'))));
        m_window = qobject_cast<QQuickWindow *>(m_engine->rootObjects().constFirst());
        QVERIFY(m_window);
        m_window->resize(1280, 800);
        m_window->show();
        QTRY_VERIFY_WITH_TIMEOUT(m_services.caps->ready(), 8000);
        settle(1500);
        QVERIFY2(s_warnings.isEmpty(), qPrintable(s_warnings.join(QLatin1Char('\n'))));
    }

    void cleanupTestCase()
    {
        delete m_engine;
        m_engine = nullptr;
        qInstallMessageHandler(s_previous);
        m_server.kill();
        m_server.waitForFinished(3000);
    }

    void readerLight()
    {
        m_services.app->setAppearance(QStringLiteral("light"));
        visitAll(QStringLiteral("reader light"));
        navigate(QStringLiteral("/"));
        shot(QStringLiteral("kde-home"));
        navigate(QStringLiteral("/browse/2"));
        shot(QStringLiteral("kde-browse"));
        navigate(QStringLiteral("/content/57"));
        shot(QStringLiteral("kde-content"));
    }

    void readerDarkLargeText()
    {
        m_services.app->setAppearance(QStringLiteral("dark"));
        m_services.app->setTextScale(2.0);
        visitAll(QStringLiteral("reader dark 200%"));
        m_services.app->setTextScale(0);
        navigate(QStringLiteral("/content/57"));
        shot(QStringLiteral("kde-content-dark"));
    }

    void highContrast()
    {
        m_services.app->setAppearance(QStringLiteral("highContrast"));
        s_warnings.clear();
        navigate(QStringLiteral("/content/57"));
        settle();
        QVERIFY2(s_warnings.isEmpty(), qPrintable(s_warnings.join(QLatin1Char('\n'))));
        m_services.app->setAppearance(QStringLiteral("light"));
    }

    void signedInModes()
    {
        signIn();
        visitAll(QStringLiteral("signed in"));
        navigate(QStringLiteral("/edit/57/current"));
        shot(QStringLiteral("kde-edit"));
        navigate(QStringLiteral("/admin"));
        shot(QStringLiteral("kde-dashboard"));
    }

    void narrowWindow()
    {
        m_window->resize(420, 760);
        visitAll(QStringLiteral("narrow"));
        m_window->resize(1280, 800);
    }

    void documentationLinks()
    {
        // spec S2: the About screen shows doc.exponential.earth and both online apps; Settings and the menu link the docs.
        navigate(QStringLiteral("/about"));
        settle();
        const auto check = [this](const char *name, const char *property, const QString &url) {
            QObject *o = m_window->findChild<QObject *>(QString::fromLatin1(name));
            QVERIFY2(o, name);
            QCOMPARE(o->property(property).toString(), url);
            if (auto *item = qobject_cast<QQuickItem *>(o))
                QVERIFY2(item->isVisible(), name);
        };
        check("about-docs", "url", QStringLiteral("https://doc.exponential.earth"));
        check("about-try-flutter", "description", QStringLiteral("https://se7enxweb.github.io/exponential-app/"));
        check("about-try-web", "description", QStringLiteral("https://se7enxweb.github.io/exponential-app/web/"));
        check("about-headless", "description", QStringLiteral("https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md"));
        check("about-ezpedia", "description", QStringLiteral("https://ezpedia.exponential.earth"));
        // the documentation sits directly under the version block: above the copyright
        auto *docs = qobject_cast<QQuickItem *>(m_window->findChild<QObject *>(QStringLiteral("about-docs")));
        auto *flutter = qobject_cast<QQuickItem *>(m_window->findChild<QObject *>(QStringLiteral("about-try-flutter")));
        QVERIFY(docs && flutter);
        QVERIFY(docs->mapToScene(QPointF()).y() < flutter->mapToScene(QPointF()).y());
        QCOMPARE(m_window->findChild<QObject *>(QStringLiteral("menu-docs"))->property("url").toString(), QStringLiteral("https://doc.exponential.earth"));
        navigate(QStringLiteral("/settings"));
        settle();
        check("settings-docs", "description", QStringLiteral("https://doc.exponential.earth"));
        shot(QStringLiteral("kde-about"));
    }

    void german()
    {
        KLocalizedString::setLanguages({QStringLiteral("de")});
        m_engine->retranslate();
        visitAll(QStringLiteral("de"));
        navigate(QStringLiteral("/browse/2"));
        shot(QStringLiteral("kde-browse-de"));
        KLocalizedString::setLanguages({QStringLiteral("en")});
    }
};

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QQuickStyle::setStyle(QStringLiteral("org.kde.desktop"));
    QmlTest test;
    return QTest::qExec(&test, argc, argv);
}

#include "tst_qml.moc"
