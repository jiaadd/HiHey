import Foundation

@MainActor
final class AppConfiguration {
    static let shared = AppConfiguration()
    let supabaseURL: URL?
    let publishableKey: String
    // Deferred by the user. Enable only after the provider and revocation flow are ready.
    let appleSignInEnabled = false
    private(set) var shareBaseURL: URL?
    private(set) var privacyURL: URL?

    private init() {
        let values = Bundle.main.infoDictionary ?? [:]
        let endpoint = values["SupabaseURL"] as? String ?? ""
        supabaseURL = endpoint.hasPrefix("https://") ? URL(string: endpoint) : nil
        let key = values["SupabasePublishableKey"] as? String ?? ""
        publishableKey = key.hasPrefix("$(") ? "" : key
        privacyURL = supabaseURL?.appendingPathComponent("functions/v1/privacy")
    }

    func refresh() async {
        guard let config = try? await APIClient.shared.call("app.config") else { return }
        shareBaseURL = https(config.text("share_base_url"))
        if let url = https(config.text("privacy_url")) { privacyURL = url }
    }

    private func https(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}
