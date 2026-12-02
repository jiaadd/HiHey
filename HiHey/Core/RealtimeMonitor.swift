import Foundation

/// Invalidation only. The authorized history API remains the source of truth.
@MainActor
final class RealtimeMonitor {
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var renewalTask: Task<Void, Never>?
    private var generation = 0
    func start(conversationID: String, onChange: @escaping () -> Void) async {
        stop()
        let epoch = generation
        let account = SessionStore.shared.generation
        guard let base = AppConfiguration.shared.supabaseURL,
              let ticket = try? await APIClient.shared.call("realtime.ticket", ["conversation_id": conversationID]),
              !ticket.text("access_token").isEmpty, !ticket.text("channel").isEmpty else { return }
        guard epoch == generation, account == SessionStore.shared.generation, !Task.isCancelled else { return }
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        components?.scheme = "wss"
        components?.path = "/realtime/v1/websocket"
        components?.queryItems = [URLQueryItem(name: "apikey", value: AppConfiguration.shared.publishableKey), URLQueryItem(name: "vsn", value: "1.0.0")]
        guard let url = components?.url else { return }
        let ws = APIClient.shared.session.webSocketTask(with: url)
        socket = ws
        ws.resume()
        let topic = "realtime:\(ticket.text("channel"))"
        let join: Row = ["topic": topic, "event": "phx_join", "ref": "1", "payload": ["access_token": ticket.text("access_token"), "config": ["private": true, "broadcast": ["ack": false, "self": false]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: join), let string = String(data: data, encoding: .utf8) else { return }
        try? await ws.send(.string(string))
        guard epoch == generation, !Task.isCancelled else { return }
        receiveTask = Task {
            while !Task.isCancelled {
                do {
                    let received = try await ws.receive()
                    let data: Data
                    switch received { case .string(let text): data = Data(text.utf8); case .data(let value): data = value; @unknown default: continue }
                    let event = ((try? JSONSerialization.jsonObject(with: data)) as? Row)?.text("event")
                    if event == "broadcast" || event == "postgres_changes" { onChange() }
                } catch { return }
            }
        }
        heartbeatTask = Task {
            var ref = 2
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard !Task.isCancelled else { return }
                ref += 1
                let heartbeat = "{\"topic\":\"phoenix\",\"event\":\"heartbeat\",\"payload\":{},\"ref\":\"\(ref)\"}"
                do { try await ws.send(.string(heartbeat)) } catch { return }
            }
        }
        renewalTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            guard !Task.isCancelled else { return }
            Task { @MainActor [weak self] in await self?.start(conversationID: conversationID, onChange: onChange) }
        }
    }
    func stop() {
        generation += 1
        receiveTask?.cancel(); heartbeatTask?.cancel()
        renewalTask?.cancel(); renewalTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        receiveTask = nil; heartbeatTask = nil; socket = nil
    }
}
