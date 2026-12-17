// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import ExpCore

enum Fixture {
    /// Recorded answers of https://demo.exponential.earth (read-only, anonymous), see Fixtures/README.md.
    static func data(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
                                "missing fixture \(name)")
        return try Data(contentsOf: url)
    }

    /// The root of the exponential-app repository (for config/ and design/).
    static var repositoryRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<7 { url.deleteLastPathComponent() }
        return url
    }
}

/// A transport that answers from a list of canned responses and records the requests.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    struct Canned {
        var status: Int
        var body: Data
        var headers: [String: String] = [:]
    }

    private let lock = NSLock()
    private var queue: [Result<Canned, Error>]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [Result<Canned, Error>]) {
        queue = responses
    }

    convenience init(json: String, status: Int = 200, headers: [String: String] = [:]) {
        self.init([.success(Canned(status: status, body: Data(json.utf8), headers: headers))])
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // OAuth discovery is not part of a canned conversation: an older kernel without the metadata document
        let path = request.url?.path ?? ""
        if path.hasPrefix("/.well-known/") || path.hasSuffix("/oauth/metadata") {
            return (Data(#"{"error_message":"Not Found"}"#.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!)
        }
        let next = record(request)
        let canned = try next.get()
        let response = HTTPURLResponse(url: request.url!, statusCode: canned.status, httpVersion: "HTTP/1.1", headerFields: canned.headers)!
        return (canned.body, response)
    }

    private func record(_ request: URLRequest) -> Result<Canned, Error> {
        lock.lock(); defer { lock.unlock() }
        requests.append(request)
        return queue.isEmpty ? .failure(URLError(.notConnectedToInternet)) : queue.removeFirst()
    }

    var lastRequest: URLRequest? { lock.lock(); defer { lock.unlock() }; return requests.last }

    static func formFields(_ request: URLRequest?) -> [String: String] {
        guard let body = request?.httpBody, let text = String(data: body, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            result[parts[0].removingPercentEncoding ?? parts[0]] = parts[1].removingPercentEncoding ?? parts[1]
        }
        return result
    }
}

let demoSite = SiteDescriptor(id: "demo", name: "Exponential Demo", baseURL: URL(string: "https://demo.exponential.earth")!)

/// A clock the tests move by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: Double

    init(_ seconds: Double = 0) { self.seconds = seconds }

    func tick() -> Date {
        lock.lock(); defer { lock.unlock() }
        seconds += 1
        return Date(timeIntervalSince1970: seconds)
    }
}
