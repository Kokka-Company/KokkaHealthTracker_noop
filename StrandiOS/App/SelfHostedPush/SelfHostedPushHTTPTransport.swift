#if os(iOS)
import Foundation
import WhoopStore

/// URLSession adapter for the push protocol. Ephemeral (no cookies, cache or credential store), never
/// follows a redirect (so the bearer token is never forwarded), reads at most 16 KiB + 1 of any response,
/// and maps transport errors to safe categories only — no error text, URL or body is surfaced.
final class SelfHostedPushHTTPTransport: NSObject, PushTransport, URLSessionTaskDelegate, @unchecked Sendable {
    private let url: URL
    private let token: String
    private var session: URLSession!

    init(url: URL, token: String) {
        self.url = url
        self.token = token
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.waitsForConnectivity = false
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    /// Break the session → delegate retain cycle once the run is over.
    func close() { session.finishTasksAndInvalidate() }

    func capabilities() async throws -> PushHTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(PushProtocol.version, forHTTPHeaderField: "NOOP-Push-Accept-Version")
        return try await send(request)
    }

    /// Identity encoding (permitted by the protocol for non-Android senders); URLSession supplies the
    /// explicit Content-Length for an in-memory body.
    func post(_ batch: PushBatch) async throws -> PushHTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-ndjson; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = batch.body
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> PushHTTPResponse {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw PushFailure.network }
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count > PushProtocol.maxResponseBytes { break }
            }
            bytes.task.cancel()
            return PushHTTPResponse(status: http.statusCode, body: body)
        } catch let failure as PushFailure {
            throw failure
        } catch let error as URLError {
            throw Self.category(error)
        } catch {
            throw PushFailure.network
        }
    }

    static func category(_ error: URLError) -> PushFailure {
        switch error.code {
        case .cannotFindHost, .dnsLookupFailed:
            return .dns
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
            return .tls
        case .timedOut:
            return .timeout
        default:
            return .network
        }
    }

    // Never follow a redirect: the 3xx itself is returned and surfaces as "HTTP 3xx".
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif
