import Foundation

typealias Row = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String { self[key] as? String ?? (self[key] as? NSNumber)?.stringValue ?? "" }
    func number(_ key: String) -> Int { (self[key] as? NSNumber)?.intValue ?? Int(text(key)) ?? 0 }
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func rows(_ key: String) -> [Row] { self[key] as? [Row] ?? [] }
    func object(_ key: String) -> Row { self[key] as? Row ?? [:] }
}

struct APIError: LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { message }
    static let configuration = APIError(code: "configuration_required", message: "The service is not configured yet. Please try again later.")
}

enum MediaUploadProgress {
    case preparing
    case uploading(bytesSent: Int64, totalBytes: Int64)
    case verifying(mediaID: String)
}

private final class MediaUploadProgressDelegate: NSObject, URLSessionTaskDelegate {
    private let continuation: AsyncStream<Int64>.Continuation

    init(continuation: AsyncStream<Int64>.Continuation) { self.continuation = continuation }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        continuation.yield(totalBytesSent)
    }

    func finish() { continuation.finish() }
}

@MainActor
final class APIClient {
    static let shared = APIClient()
    let session: URLSession
    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 180
        session = URLSession(configuration: config)
    }

    func call(_ action: String, _ payload: Row = [:]) async throws -> Row {
        try await perform(action, payload, allowRefresh: true)
    }

    func verifySession(accessToken: String) async throws -> Row {
        try await perform("session.get", [:], allowRefresh: false, tokenOverride: accessToken).object("user")
    }

    func revokeSession(accessToken: String) async throws {
        _ = try await perform("auth.logout", [:], allowRefresh: false, tokenOverride: accessToken)
    }

    private func perform(_ action: String, _ payload: Row, allowRefresh: Bool, tokenOverride: String? = nil) async throws -> Row {
        guard let base = AppConfiguration.shared.supabaseURL,
              !AppConfiguration.shared.publishableKey.isEmpty else { throw APIError.configuration }
        let epoch = SessionStore.shared.generation
        var request = URLRequest(url: base.appendingPathComponent("functions/v1/app-api"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue(AppConfiguration.shared.publishableKey, forHTTPHeaderField: "apikey")
        if let token = tokenOverride ?? SessionStore.shared.accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["action": action, "payload": payload])
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard epoch == SessionStore.shared.generation else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let result = (try? JSONSerialization.jsonObject(with: data)) as? Row ?? [:]
        let error = result.object("error")
        if !error.isEmpty {
            if allowRefresh, !action.hasPrefix("auth."), action != "session.get", SessionStore.shared.isSignedIn,
               ["unauthorized", "session_expired", "token_expired"].contains(error.text("code")) {
                try await SessionStore.shared.refresh()
                return try await perform(action, payload, allowRefresh: false)
            }
            throw APIError(code: error.text("code"), message: error.text("message").isEmpty ? "The request could not be completed." : error.text("message"))
        }
        guard (200..<300).contains(http.statusCode), let body = result["data"] as? Row else {
            throw APIError(code: "http_\(http.statusCode)", message: "The service could not complete this request. Please try again.")
        }
        return body
    }

    func list(_ action: String, _ payload: Row = [:]) async throws -> [Row] {
        try await call(action, payload).rows("items")
    }

    func upload(data: Data, mimeType: String, purpose: String, conversationID: String? = nil,
                uploadedMediaID: String? = nil,
                progress: (@MainActor (MediaUploadProgress) -> Void)? = nil) async throws -> Row {
        guard !data.isEmpty, data.count <= 100 * 1024 * 1024 else {
            throw APIError(code: "invalid_media", message: "Choose a file smaller than 100 MB.")
        }
        let epoch = SessionStore.shared.generation
        try Task.checkCancellation()
        let mediaID: String
        if let uploadedMediaID, !uploadedMediaID.isEmpty {
            // The bytes are already in Storage. Retrying verification must not upload again.
            mediaID = uploadedMediaID
        } else {
            progress?(.preparing)
            var payload: Row = ["purpose": purpose, "content_type": mimeType, "byte_count": data.count]
            if let id = conversationID { payload["conversation_id"] = id }
            let prepared = try await call("media.prepare", payload)
            try Task.checkCancellation()
            guard epoch == SessionStore.shared.generation else { throw CancellationError() }
            mediaID = prepared.text("id")
            guard !mediaID.isEmpty, let url = URL(string: prepared.text("upload_url")), url.scheme == "https" else { throw URLError(.badServerResponse) }
            var request = URLRequest(url: url)
            request.httpMethod = prepared.text("upload_method").isEmpty ? "PUT" : prepared.text("upload_method")
            request.setValue(mimeType, forHTTPHeaderField: "Content-Type")
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")

            var createdDelegate: MediaUploadProgressDelegate?
            // One buffered update prevents a slow UI from building an unbounded callback queue.
            let updates = AsyncStream<Int64>(bufferingPolicy: .bufferingNewest(1)) { continuation in
                createdDelegate = MediaUploadProgressDelegate(continuation: continuation)
            }
            guard let delegate = createdDelegate else { throw URLError(.unknown) }
            let totalBytes = Int64(data.count)
            progress?(.uploading(bytesSent: 0, totalBytes: totalBytes))
            let observer = Task { @MainActor in
                var highestPercentage = 0
                for await sent in updates {
                    guard !Task.isCancelled, epoch == SessionStore.shared.generation else { return }
                    let bounded = min(max(sent, 0), totalBytes)
                    let percentage = Int(bounded * 100 / totalBytes)
                    guard percentage > highestPercentage else { continue }
                    highestPercentage = percentage
                    progress?(.uploading(bytesSent: bounded, totalBytes: totalBytes))
                }
            }
            defer { delegate.finish(); observer.cancel() }
            let (_, response) = try await session.upload(for: request, from: data, delegate: delegate)
            delegate.finish()
            await observer.value // Drain byte updates before changing to the verification phase.
            try Task.checkCancellation()
            guard epoch == SessionStore.shared.generation else { throw CancellationError() }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.cannotWriteToFile) }
        }
        try Task.checkCancellation()
        guard epoch == SessionStore.shared.generation else { throw CancellationError() }
        progress?(.verifying(mediaID: mediaID))
        let result = try await call("media.complete", ["id": mediaID])
        try Task.checkCancellation()
        guard epoch == SessionStore.shared.generation else { throw CancellationError() }
        return result
    }
}

extension Notification.Name {
    static let sessionChanged = Notification.Name("YogaSessionChanged")
    static let contentChanged = Notification.Name("YogaContentChanged")
    static let messagesChanged = Notification.Name("YogaMessagesChanged")
}
