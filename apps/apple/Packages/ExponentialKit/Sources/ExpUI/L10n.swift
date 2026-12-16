// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import ExpCore

/// The string catalog of the app (spec section 13): Resources/<lang>.lproj/Localizable.strings, keys named
/// `screen_element_meaning` as in the shared catalog. English and German (formal "Sie"); a language is one more
/// .lproj folder.
public enum L10n {
    public static var bundle: Bundle { .module }

    public static func t(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: .module, value: key, comment: "")
    }

    /// A string with placeholders (%@, %d, %1$@ ...), formatted in the current locale.
    public static func t(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: arguments)
    }

    /// The message of an AppError, with its details where the message has a placeholder.
    public static func message(for error: AppError) -> String {
        switch error {
        case .rateLimited(let seconds?): return t("error_ratelimited_wait_message", seconds)
        case .server(_, let requestID?): return t("error_server_request_message", requestID)
        case .badInput(_, let message) where !message.isEmpty: return message
        case .conflict(let message?) where !message.isEmpty: return t("error_conflict_message") + "\n" + message
        default: return t(error.messageKey)
        }
    }
}
