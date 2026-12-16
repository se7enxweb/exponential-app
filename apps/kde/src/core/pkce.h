// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QByteArray>
#include <QString>

namespace Exp::Pkce {

/** RFC 7636 section 4.1: `length` (43..128) random characters of [A-Za-z0-9-._~]. */
QString generateVerifier(int length = 64);
/** RFC 7636 section 4.2: BASE64URL(SHA256(ASCII(verifier))) without padding. */
QString challengeS256(const QString &verifier);
/** 32 random bytes, base64url without padding (the OAuth state). */
QString generateState();
/** base64url without padding. */
QString base64Url(const QByteArray &bytes);

} // namespace Exp::Pkce
