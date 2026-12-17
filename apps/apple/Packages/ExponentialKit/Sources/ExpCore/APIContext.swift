// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ExponentialClient

/// A configuration of the generated client that sends its requests through an HTTPTransport, so the generated
/// operations, the hand-written ones and the tests share one transport (a mock kernel in tests).
public final class TransportAPIConfiguration: ExponentialClientAPIConfiguration, @unchecked Sendable {
    let session: TransportURLSession

    public init(basePath: String, headers: [String: String], transport: HTTPTransport, responseQueue: DispatchQueue) {
        session = TransportURLSession(transport: transport)
        super.init(basePath: basePath, customHeaders: headers, requestBuilderFactory: TransportRequestBuilderFactory(),
                   apiResponseQueue: responseQueue)
    }
}

final class TransportRequestBuilderFactory: RequestBuilderFactory {
    func getNonDecodableBuilder<T>() -> RequestBuilder<T>.Type { TransportRequestBuilder<T>.self }
    func getBuilder<T: Decodable>() -> RequestBuilder<T>.Type { TransportDecodableRequestBuilder<T>.self }
}

final class TransportRequestBuilder<T>: URLSessionRequestBuilder<T>, @unchecked Sendable {
    override func createURLSession() -> URLSessionProtocol {
        (apiConfiguration as? TransportAPIConfiguration)?.session ?? super.createURLSession()
    }
}

final class TransportDecodableRequestBuilder<T: Decodable>: URLSessionDecodableRequestBuilder<T>, @unchecked Sendable {
    override func createURLSession() -> URLSessionProtocol {
        (apiConfiguration as? TransportAPIConfiguration)?.session ?? super.createURLSession()
    }
}

final class TransportURLSession: URLSessionProtocol, @unchecked Sendable {
    let transport: HTTPTransport

    init(transport: HTTPTransport) {
        self.transport = transport
    }

    func dataTaskFromProtocol(with request: URLRequest,
                              completionHandler: @escaping @Sendable (Data?, URLResponse?, (any Error)?) -> Void) -> URLSessionDataTaskProtocol {
        TransportDataTask(request: request, transport: transport, completion: completionHandler)
    }
}

final class TransportDataTask: URLSessionDataTaskProtocol, @unchecked Sendable {
    private static let counter = Counter()
    let taskIdentifier: Int
    let progress = Progress(totalUnitCount: 1)
    private let request: URLRequest
    private let transport: HTTPTransport
    private let completion: @Sendable (Data?, URLResponse?, (any Error)?) -> Void
    private var task: Task<Void, Never>?

    init(request: URLRequest, transport: HTTPTransport, completion: @escaping @Sendable (Data?, URLResponse?, (any Error)?) -> Void) {
        self.request = request
        self.transport = transport
        self.completion = completion
        taskIdentifier = Self.counter.next()
    }

    func resume() {
        let request = request, transport = transport, completion = completion, progress = progress
        task = Task {
            do {
                let (data, response) = try await transport.send(request)
                progress.completedUnitCount = 1
                completion(data, response, nil)
            } catch {
                completion(nil, nil, error)
            }
        }
    }

    func cancel() {
        task?.cancel()
    }

    final class Counter: @unchecked Sendable {
        private var value = 0
        private let lock = NSLock()
        func next() -> Int {
            lock.lock(); defer { lock.unlock() }
            value += 1
            return value
        }
    }
}

/// A site, its session and its transport: everything a generated operation needs, with the bearer token and one
/// repeat after a refresh when the first answer is 401.
public struct APIContext: Sendable {
    public let site: SiteDescriptor
    let session: SessionManager
    let transport: HTTPTransport
    let responseQueue: DispatchQueue

    public init(site: SiteDescriptor, session: SessionManager, transport: HTTPTransport,
                responseQueue: DispatchQueue = DispatchQueue(label: "earth.exponential.app.api", qos: .userInitiated, attributes: .concurrent)) {
        self.site = site
        self.session = session
        self.transport = transport
        self.responseQueue = responseQueue
    }

    public func configuration(bearer: String?) -> ExponentialClientAPIConfiguration {
        var headers = ["Accept": "application/json", "Accept-Language": Locale.preferredLanguages.prefix(3).joined(separator: ",")]
        if let bearer { headers["Authorization"] = "Bearer \(bearer)" }
        if let siteaccess = site.siteaccess { headers["X-Siteaccess"] = siteaccess }
        return TransportAPIConfiguration(basePath: site.apiBasePath, headers: headers, transport: transport, responseQueue: responseQueue)
    }

    /// Runs a generated operation; errors arrive as AppError. Writes are repeated only after a 401 (the request was
    /// refused before anything happened), never after any other error.
    public func call<T>(_ operation: (ExponentialClientAPIConfiguration) async throws -> T) async throws -> T {
        let bearer = await session.bearer(for: site)
        do {
            return try await operation(configuration(bearer: bearer))
        } catch {
            if case ErrorResponse.error(401, _, _, _) = error, bearer != nil {
                let fresh = await session.bearer(for: site, forceRefresh: true)
                do {
                    return try await operation(configuration(bearer: fresh))
                } catch {
                    throw AppError.from(error)
                }
            }
            throw AppError.from(error)
        }
    }
}
