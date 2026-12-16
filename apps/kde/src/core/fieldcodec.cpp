// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "fieldcodec.h"

#include <QDateTime>
#include <QHash>
#include <QLocale>
#include <QRegularExpression>
#include <QTime>
#include <QUrl>

namespace Exp::FieldCodec {

namespace {

const QHash<QString, QString> &editors()
{
    static const QHash<QString, QString> map = {
        {QStringLiteral("ezstring"), QStringLiteral("text")},
        {QStringLiteral("eztext"), QStringLiteral("textarea")},
        {QStringLiteral("ezxmltext"), QStringLiteral("richtext")},
        {QStringLiteral("ezrichtext"), QStringLiteral("richtext")},
        {QStringLiteral("ezinteger"), QStringLiteral("integer")},
        {QStringLiteral("ezfloat"), QStringLiteral("float")},
        {QStringLiteral("ezboolean"), QStringLiteral("boolean")},
        {QStringLiteral("ezdate"), QStringLiteral("date")},
        {QStringLiteral("ezdatetime"), QStringLiteral("datetime")},
        {QStringLiteral("eztime"), QStringLiteral("time")},
        {QStringLiteral("ezemail"), QStringLiteral("email")},
        {QStringLiteral("ezurl"), QStringLiteral("url")},
        {QStringLiteral("ezimage"), QStringLiteral("image")},
        {QStringLiteral("ezbinaryfile"), QStringLiteral("file")},
        {QStringLiteral("ezselection"), QStringLiteral("selection")},
        {QStringLiteral("ezobjectrelation"), QStringLiteral("relation")},
        {QStringLiteral("ezobjectrelationlist"), QStringLiteral("relationlist")},
        {QStringLiteral("ezkeyword"), QStringLiteral("keywords")},
        {QStringLiteral("ezuser"), QStringLiteral("hidden")},
        {QStringLiteral("ezpassword"), QStringLiteral("hidden")},
    };
    return map;
}

QString joinIds(const QVariant &v, QChar sep)
{
    QStringList ids;
    for (const auto &item : v.toList()) {
        bool ok = false;
        const auto n = item.toLongLong(&ok);
        if (ok && n > 0)
            ids.append(QString::number(n));
    }
    return ids.join(sep);
}

QVariantList splitIds(const QString &s, QChar sep)
{
    QVariantList out;
    for (const auto &part : s.split(sep, Qt::SkipEmptyParts)) {
        bool ok = false;
        const auto n = part.trimmed().toLongLong(&ok);
        if (ok)
            out.append(n);
    }
    return out;
}

} // namespace

QString editorFor(const QString &datatype)
{
    return editors().value(datatype, QStringLiteral("generic"));
}

bool isCore(const QString &datatype)
{
    const auto e = editorFor(datatype);
    return e != QStringLiteral("generic") && e != QStringLiteral("hidden");
}

QString encodeValue(const QString &datatype, const QVariant &v)
{
    const auto editor = editorFor(datatype);
    if (editor == QStringLiteral("boolean"))
        return v.toBool() ? QStringLiteral("1") : QStringLiteral("0");
    if (editor == QStringLiteral("integer")) {
        bool ok = false;
        const auto n = v.toString().trimmed().toLongLong(&ok);
        return ok ? QString::number(n) : QString();
    }
    if (editor == QStringLiteral("float")) {
        if (v.typeId() == QMetaType::Double || v.typeId() == QMetaType::Float || v.typeId() == QMetaType::Int)
            return QString::number(v.toDouble(), 'g', 15);
        // Typed text: the locale's decimal separator or a dot.
        bool ok = false;
        const auto text = v.toString().trimmed();
        double d = QLocale().toDouble(text, &ok);
        if (!ok)
            d = QLocale::c().toDouble(text, &ok);
        return ok ? QString::number(d, 'g', 15) : QString();
    }
    if (editor == QStringLiteral("date") || editor == QStringLiteral("datetime")) {
        const auto dt = v.toDateTime();
        if (!dt.isValid())
            return QString();
        if (editor == QStringLiteral("date")) {
            // ezdate stores the date at midnight of the device time zone.
            return QString::number(QDateTime(dt.date(), QTime(0, 0), dt.timeZone()).toSecsSinceEpoch());
        }
        return QString::number(dt.toSecsSinceEpoch());
    }
    if (editor == QStringLiteral("time")) {
        const auto t = v.toTime();
        return t.isValid() ? QString::number(t.msecsSinceStartOfDay() / 1000) : QString();
    }
    if (editor == QStringLiteral("url")) {
        const auto m = v.toMap();
        const auto url = m.value(QStringLiteral("url")).toString().trimmed();
        const auto label = m.value(QStringLiteral("label")).toString().trimmed();
        if (url.isEmpty())
            return QString();
        return label.isEmpty() ? url : url + QLatin1Char('|') + label;
    }
    if (editor == QStringLiteral("selection"))
        return joinIds(v, QLatin1Char('-'));
    if (editor == QStringLiteral("relation")) {
        const auto n = v.toLongLong();
        return n > 0 ? QString::number(n) : QString();
    }
    if (editor == QStringLiteral("relationlist"))
        return joinIds(v, QLatin1Char('-'));
    if (editor == QStringLiteral("keywords")) {
        QStringList words;
        for (const auto &w : v.toStringList()) {
            const auto t = w.trimmed();
            if (!t.isEmpty() && !words.contains(t))
                words.append(t);
        }
        return words.join(QStringLiteral(", "));
    }
    // text, textarea, email, richtext (HTML), image/file alt text or name
    return v.toString();
}

QVariantMap encode(const QString &identifier, const QString &datatype, const QVariant &editorValue)
{
    QVariantMap input{{QStringLiteral("identifier"), identifier}, {QStringLiteral("value"), encodeValue(datatype, editorValue)}};
    if (editorFor(datatype) == QStringLiteral("richtext"))
        input.insert(QStringLiteral("format"), QStringLiteral("HTML"));
    return input;
}

QVariant decode(const QString &datatype, const QString &stored, const QTimeZone &zone)
{
    const auto editor = editorFor(datatype);
    if (editor == QStringLiteral("boolean"))
        return stored == QStringLiteral("1") || stored == QStringLiteral("true");
    if (editor == QStringLiteral("date") || editor == QStringLiteral("datetime")) {
        bool ok = false;
        const auto ts = stored.toLongLong(&ok);
        if (!ok || ts == 0)
            return QVariant();
        return QDateTime::fromSecsSinceEpoch(ts, zone);
    }
    if (editor == QStringLiteral("time")) {
        bool ok = false;
        const auto s = stored.toInt(&ok);
        return ok && !stored.isEmpty() ? QVariant(QTime::fromMSecsSinceStartOfDay((s % 86400) * 1000)) : QVariant();
    }
    if (editor == QStringLiteral("url")) {
        const auto bar = stored.indexOf(QLatin1Char('|'));
        return QVariantMap{{QStringLiteral("url"), bar < 0 ? stored : stored.left(bar)},
                           {QStringLiteral("label"), bar < 0 ? QString() : stored.mid(bar + 1)}};
    }
    if (editor == QStringLiteral("selection") || editor == QStringLiteral("relationlist"))
        return splitIds(stored, QLatin1Char('-'));
    if (editor == QStringLiteral("relation")) {
        bool ok = false;
        const auto n = stored.toLongLong(&ok);
        return ok ? QVariant(n) : QVariant();
    }
    if (editor == QStringLiteral("keywords")) {
        QStringList words;
        for (const auto &w : stored.split(QLatin1Char(','), Qt::SkipEmptyParts))
            words.append(w.trimmed());
        return words;
    }
    return stored;
}

QString validate(const QString &datatype, const QVariant &v, bool required)
{
    const auto editor = editorFor(datatype);
    const auto encoded = encodeValue(datatype, v);
    if (editor == QStringLiteral("boolean"))
        return QString(); // a switch always has a value
    if ((editor == QStringLiteral("integer") || editor == QStringLiteral("float")) && encoded.isEmpty()
        && !v.toString().trimmed().isEmpty())
        return QStringLiteral("number");
    if (required && encoded.isEmpty() && editor != QStringLiteral("image") && editor != QStringLiteral("file"))
        return QStringLiteral("required");
    if (encoded.isEmpty())
        return QString();
    if (editor == QStringLiteral("email")) {
        static const QRegularExpression email(QStringLiteral("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$"));
        if (!email.match(encoded).hasMatch())
            return QStringLiteral("email");
    }
    if (editor == QStringLiteral("url")) {
        const QUrl url(v.toMap().value(QStringLiteral("url")).toString().trimmed(), QUrl::StrictMode);
        if (!url.isValid() || url.scheme().isEmpty())
            return QStringLiteral("url");
    }
    return QString();
}

} // namespace Exp::FieldCodec
