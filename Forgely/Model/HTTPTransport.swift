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

enum HTTPTransportError: Error, Equatable {
    case invalidResponse
    case offline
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
            throw HTTPTransportError.offline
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
