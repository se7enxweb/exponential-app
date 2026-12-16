// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// One round trip per Core datatype of docs/spec.md section 9: editor value -> string format -> editor value.
#include "core/fieldcodec.h"

#include <QDateTime>
#include <QLocale>
#include <QTest>

using namespace Exp;

class FieldCodecTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void editors()
    {
        QCOMPARE(FieldCodec::editorFor(QStringLiteral("ezstring")), QStringLiteral("text"));
        QCOMPARE(FieldCodec::editorFor(QStringLiteral("ezxmltext")), QStringLiteral("richtext"));
        QCOMPARE(FieldCodec::editorFor(QStringLiteral("ezobjectrelationlist")), QStringLiteral("relationlist"));
        QCOMPARE(FieldCodec::editorFor(QStringLiteral("ezuser")), QStringLiteral("hidden"));
        QCOMPARE(FieldCodec::editorFor(QStringLiteral("ezmatrix")), QStringLiteral("generic"));
        QVERIFY(FieldCodec::isCore(QStringLiteral("ezkeyword")));
        QVERIFY(!FieldCodec::isCore(QStringLiteral("ezpassword")));
        QVERIFY(!FieldCodec::isCore(QStringLiteral("ezgmaplocation")));
        for (const char *dt : {"ezstring", "eztext", "ezxmltext", "ezinteger", "ezfloat", "ezboolean", "ezdate", "ezdatetime",
                               "eztime", "ezemail", "ezurl", "ezimage", "ezbinaryfile", "ezselection", "ezobjectrelation",
                               "ezobjectrelationlist", "ezkeyword"})
            QVERIFY2(FieldCodec::isCore(QString::fromLatin1(dt)), dt);
    }

    void roundTrip_data()
    {
        QTest::addColumn<QString>("datatype");
        QTest::addColumn<QVariant>("editorValue");
        QTest::addColumn<QString>("stored");
        const auto zone = QTimeZone("Europe/Berlin");
        QTest::newRow("ezstring") << "ezstring" << QVariant(QStringLiteral("Hello")) << "Hello";
        QTest::newRow("eztext") << "eztext" << QVariant(QStringLiteral("Line 1\nLine 2")) << "Line 1\nLine 2";
        QTest::newRow("ezxmltext") << "ezxmltext" << QVariant(QStringLiteral("<p><b>Bold</b></p>")) << "<p><b>Bold</b></p>";
        QTest::newRow("ezinteger") << "ezinteger" << QVariant(QStringLiteral("42")) << "42";
        QTest::newRow("ezfloat") << "ezfloat" << QVariant(3.5) << "3.5";
        QTest::newRow("ezboolean on") << "ezboolean" << QVariant(true) << "1";
        QTest::newRow("ezboolean off") << "ezboolean" << QVariant(false) << "0";
        QTest::newRow("ezdatetime") << "ezdatetime" << QVariant(QDateTime(QDate(2026, 12, 24), QTime(18, 30), zone)) << "1798133400";
        QTest::newRow("ezdate") << "ezdate" << QVariant(QDateTime(QDate(2026, 12, 24), QTime(0, 0), zone)) << "1798066800";
        QTest::newRow("eztime") << "eztime" << QVariant(QTime(14, 30)) << "52200";
        QTest::newRow("ezemail") << "ezemail" << QVariant(QStringLiteral("a@b.example")) << "a@b.example";
        QTest::newRow("ezurl label") << "ezurl" << QVariant(QVariantMap{{QStringLiteral("url"), QStringLiteral("https://x.example")},
                                                                        {QStringLiteral("label"), QStringLiteral("X")}})
                                     << "https://x.example|X";
        QTest::newRow("ezurl plain") << "ezurl" << QVariant(QVariantMap{{QStringLiteral("url"), QStringLiteral("https://x.example")},
                                                                        {QStringLiteral("label"), QString()}})
                                     << "https://x.example";
        QTest::newRow("ezselection") << "ezselection" << QVariant(QVariantList{1, 3}) << "1-3";
        QTest::newRow("ezobjectrelation") << "ezobjectrelation" << QVariant(qint64(57)) << "57";
        QTest::newRow("ezobjectrelationlist") << "ezobjectrelationlist" << QVariant(QVariantList{qint64(57), qint64(58), qint64(59)})
                                              << "57-58-59";
        QTest::newRow("ezkeyword") << "ezkeyword" << QVariant(QStringList{QStringLiteral("a"), QStringLiteral("b"), QStringLiteral("c")})
                                   << "a, b, c";
    }
    void roundTrip()
    {
        QFETCH(QString, datatype);
        QFETCH(QVariant, editorValue);
        QFETCH(QString, stored);
        QCOMPARE(FieldCodec::encodeValue(datatype, editorValue), stored);
        const auto back = FieldCodec::decode(datatype, stored, QTimeZone("Europe/Berlin"));
        QCOMPARE(FieldCodec::encodeValue(datatype, back), stored);
    }

    void fieldInput()
    {
        const auto rich = FieldCodec::encode(QStringLiteral("body"), QStringLiteral("ezxmltext"), QStringLiteral("<p>x</p>"));
        QCOMPARE(rich.value(QStringLiteral("format")).toString(), QStringLiteral("HTML"));
        QCOMPARE(rich.value(QStringLiteral("identifier")).toString(), QStringLiteral("body"));
        const auto plain = FieldCodec::encode(QStringLiteral("title"), QStringLiteral("ezstring"), QStringLiteral("T"));
        QVERIFY(!plain.contains(QStringLiteral("format")));
    }

    void floatInput()
    {
        QLocale::setDefault(QLocale(QLocale::German));
        QCOMPARE(FieldCodec::encodeValue(QStringLiteral("ezfloat"), QStringLiteral("3,25")), QStringLiteral("3.25"));
        QCOMPARE(FieldCodec::encodeValue(QStringLiteral("ezfloat"), QStringLiteral("3.25")), QStringLiteral("3.25"));
        QLocale::setDefault(QLocale::c());
        QCOMPARE(FieldCodec::encodeValue(QStringLiteral("ezfloat"), QStringLiteral("abc")), QString());
    }

    void keywordsAreCleaned()
    {
        QCOMPARE(FieldCodec::encodeValue(QStringLiteral("ezkeyword"), QStringList{QStringLiteral(" a "), QString(), QStringLiteral("a"), QStringLiteral("b")}),
                 QStringLiteral("a, b"));
    }

    void validation()
    {
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezstring"), QString(), true), QStringLiteral("required"));
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezstring"), QString(), false), QString());
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezinteger"), QStringLiteral("4x"), false), QStringLiteral("number"));
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezinteger"), QStringLiteral("4"), true), QString());
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezemail"), QStringLiteral("nope"), false), QStringLiteral("email"));
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezemail"), QStringLiteral("a@b.example"), true), QString());
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezurl"), QVariantMap{{QStringLiteral("url"), QStringLiteral("not a url")}}, false),
                 QStringLiteral("url"));
        QCOMPARE(FieldCodec::validate(QStringLiteral("ezboolean"), false, true), QString());
    }
};

QTEST_GUILESS_MAIN(FieldCodecTest)
#include "tst_fieldcodec.moc"
