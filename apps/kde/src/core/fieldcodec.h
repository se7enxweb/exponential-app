// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QString>
#include <QTimeZone>
#include <QVariant>
#include <QVariantMap>

namespace Exp::FieldCodec {

/**
 * The editor a datatype gets (docs/spec.md section 9). Core: text, textarea, richtext, integer, float, boolean, date,
 * datetime, time, email, url, image, file, selection, relation, relationlist, keywords. Everything else: generic
 * (read-only + "Edit on the website"). hidden: never shown (ezuser, ezpassword).
 */
QString editorFor(const QString &datatype);
bool isCore(const QString &datatype);

/**
 * The value an editor holds, written in the datatype's string format as a GraphQL FieldInput
 * ({identifier, value, format?}). Editor values: text/number as QString or number, boolean as bool, date/datetime as
 * QDateTime (time zone of the device), time as QTime, url as {url, label}, selection as a list of option ids,
 * relation as an object id, relationlist as a list of object ids, keywords as a list of strings, richtext as HTML.
 */
QVariantMap encode(const QString &identifier, const QString &datatype, const QVariant &editorValue);
QString encodeValue(const QString &datatype, const QVariant &editorValue);

/** The reverse: the stored string of a field (GraphQL formFields.value) as an editor value. */
QVariant decode(const QString &datatype, const QString &stored, const QTimeZone &zone = QTimeZone::systemTimeZone());

/** Local validation before a save; an empty string when the value is acceptable. Keys of the messages, see ui. */
QString validate(const QString &datatype, const QVariant &editorValue, bool required);

} // namespace Exp::FieldCodec
