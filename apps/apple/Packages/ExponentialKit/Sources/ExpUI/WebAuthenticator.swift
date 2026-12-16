// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import Foundation
#if canImport(AuthenticationServices)
import AuthenticationServices
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum WebAuthenticationError: Error, Equatable {
    case cancelled
    case failed
}

/// Opens the sign-in page of the site in the system browser and returns the callback URL (spec section 6: never an
/// embedded web view).
public protocol WebAuthenticating: Sendable {
    @MainActor func authenticate(url: URL, callbackScheme: String) async throws -> URL
}

#if canImport(AuthenticationServices)
/// ASWebAuthenticationSession: the system's own sign-in sheet, which shares cookies with Safari so a person already
/// signed in on the site only confirms.
@MainActor
public final class SystemWebAuthenticator: NSObject, WebAuthenticating, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    public override init() {}

    public func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: WebAuthenticationError.cancelled)
                } else {
                    continuation.resume(throwing: WebAuthenticationError.failed)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                continuation.resume(throwing: WebAuthenticationError.failed)
            }
        }
    }

    public nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if canImport(UIKit)
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first ?? ASPresentationAnchor()
            #else
            return NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? ASPresentationAnchor()
            #endif
        }
    }
}
#endif
#endif
