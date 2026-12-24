import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct HTTPRequest: Equatable, Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data?

    init(method: String, url: URL, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

struct HTTPResponse: Equatable, Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data

    var isSuccess: Bool { (200..<300).contains(status) }
}

protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

enum HTTPTransportError: Error, Equatable, LocalizedError {
    case invalidResponse
    case cancelled
    case offline(String?)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "The server returned an invalid response."
        case .cancelled: return "The request was cancelled."
        case .offline(let detail):
            if let detail, !detail.isEmpty { return detail }
            return "Could not reach the server."
        }
    }
}

/// Classifies transport failures so cancellation is never treated as being offline.
enum NetworkFailure {
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let transport = error as? HTTPTransportError, transport == .cancelled { return true }
        if let url = error as? URLError, url.code == .cancelled { return true }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return true }
        if ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError { return true }
        return false
    }

    static func diagnostic(_ error: Error) -> String {
        if let url = error as? URLError {
            return url.localizedDescription
        }
        if let transport = error as? HTTPTransportError {
            return transport.errorDescription ?? "Could not reach the server."
        }
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        return text.isEmpty ? String(describing: error) : text
    }

    static func restError(from error: Error) -> Error {
        if isCancellation(error) { return CancellationError() }
        if case HTTPTransportError.offline(let detail) = error {
            return RESTError.network(detail ?? diagnostic(error))
        }
        if case HTTPTransportError.invalidResponse = error {
            return RESTError.network(HTTPTransportError.invalidResponse.errorDescription)
        }
        if let rest = error as? RESTError, rest.isNetwork { return error }
        if let auth = error as? AuthClientError, auth.isNetwork { return error }
        return RESTError.network(diagnostic(error))
    }

    static func authError(from error: Error) -> Error {
        if isCancellation(error) { return CancellationError() }
        if case HTTPTransportError.offline(let detail) = error {
            return AuthClientError.network(detail ?? diagnostic(error))
        }
        if case HTTPTransportError.invalidResponse = error {
            return AuthClientError.network(HTTPTransportError.invalidResponse.errorDescription)
        }
        if let auth = error as? AuthClientError, auth.isNetwork { return error }
        return AuthClientError.network(diagnostic(error))
    }
}

struct URLSessionTransport: HTTPTransport {
    var session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        do {
            let (data, response) = try await session.data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else { throw HTTPTransportError.invalidResponse }
            var headers: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                if let key = key as? String, let value = value as? String {
                    headers[key] = value
                }
            }
            return HTTPResponse(status: http.statusCode, headers: headers, body: data)
        } catch let error as HTTPTransportError {
            throw error
        } catch {
            if NetworkFailure.isCancellation(error) || Task.isCancelled {
                throw HTTPTransportError.cancelled
            }
            throw HTTPTransportError.offline(NetworkFailure.diagnostic(error))
        }
    }
}

/// In-memory transport for unit tests. Records every request.
final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    struct Stub {
        var matcher: (HTTPRequest) -> Bool
        var response: HTTPResponse
    }

    private let lock = NSLock()
    private var stubs: [Stub] = []
    private(set) var requests: [HTTPRequest] = []
    var fallback: HTTPResponse = HTTPResponse(status: 500, headers: [:], body: Data("{\"message\":\"unstubbed\"}".utf8))

    func enqueue(status: Int, json: Any, matching: @escaping (HTTPRequest) -> Bool = { _ in true }) {
        let body: Data
        if let data = json as? Data {
            body = data
        } else if JSONSerialization.isValidJSONObject(json) {
            body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        } else if let text = json as? String {
            body = Data(text.utf8)
        } else {
            body = Data()
        }
        lock.lock()
        stubs.append(Stub(matcher: matching, response: HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: body)))
        lock.unlock()
    }

    func enqueue(_ response: HTTPResponse, matching: @escaping (HTTPRequest) -> Bool = { _ in true }) {
        lock.lock()
        stubs.append(Stub(matcher: matching, response: response))
        lock.unlock()
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.withLock {
            requests.append(request)
            if let index = stubs.firstIndex(where: { $0.matcher(request) }) {
                return stubs.remove(at: index).response
            }
            return fallback
        }
    }
}
