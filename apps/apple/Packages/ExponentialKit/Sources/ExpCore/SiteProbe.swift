// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ExponentialClient

/// Adding a site (spec section 7): `GET {url}/api/content/v1/version` must answer JSON with `api`. The failures are
/// told apart, because each one asks something different of the person.
public enum SiteProbeResult: Equatable, Sendable {
    case ok(name: String, kernel: String, siteaccess: String)
    /// No answer at all.
    case unreachable
    /// An answer, but not from Exponential's content API.
    case notExponential
    /// Exponential, with the content API switched off for this siteaccess (404 DISABLED).
    case apiDisabled
    /// Exponential without /version: older than 6.0.15.
    case tooOld
    /// The address is not usable (not https).
    case invalidAddress
}

public struct SiteProbe: Sendable {
    let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func probe(_ input: String, allowHTTP: Bool = false) async -> (SiteProbeResult, URL?) {
        guard let base = SiteDescriptor.normalizedBaseURL(from: input, allowHTTP: allowHTTP) else { return (.invalidAddress, nil) }
        let site = SiteDescriptor(id: "probe", name: "", baseURL: base)
        var request = URLRequest(url: URL(string: site.apiBasePath + "/version")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            return (.unreachable, base)
        }
        return (Self.classify(status: response.statusCode, body: data, headers: (response.allHeaderFields as? [String: String]) ?? [:]), base)
    }

    static func classify(status: Int, body: Data, headers: [String: String]) -> SiteProbeResult {
        let json = try? JSONDecoder().decode(JSONValue.self, from: body)
        let poweredBy = headers.value(forHeader: "X-Powered-By")?.lowercased().contains("exponential") == true
            || headers.value(forHeader: "X-Exponential-Schema") != nil
        if status == 200, let json, json["api"]?.asInt != nil {
            return .ok(name: "", kernel: json["kernel"]?.stringValue ?? "", siteaccess: json["siteaccess"]?.stringValue ?? "")
        }
        if let code = json?["code"]?.stringValue?.lowercased(), code == "disabled" { return .apiDisabled }
        if status == 404 || status == 410 {
            // The REST layer of an older kernel answers {"error_message":...}; a plain 404 page is not Exponential.
            if poweredBy || json?["error_message"] != nil { return .tooOld }
            return .notExponential
        }
        if status == 403, poweredBy { return .apiDisabled }
        return poweredBy ? .tooOld : .notExponential
    }
}
