import Foundation
import Security

private struct Credentials: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: String
}

private enum CredentialVault {
    // External-platform sessions cannot authenticate Supabase accounts.
    static let service = "YogaCommunity.SupabaseSession"
    static func read() -> Data? {
        let query: Row = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                          kSecAttrAccount as String: "current", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess else { return nil }
        return value as? Data
    }
    static func save(_ data: Data) throws {
        let query: Row = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "current"]
        let changes: Row = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let updated = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else {
            throw APIError(code: "keychain_unavailable", message: "Your sign-in could not be securely saved.")
        }
        let item: Row = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                         kSecAttrAccount as String: "current", kSecValueData as String: data,
                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw APIError(code: "keychain_unavailable", message: "Your sign-in could not be securely saved.")
        }
    }
    static func clear() -> Bool {
        let status = SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: "current"] as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

@MainActor
final class SessionStore {
    static let shared = SessionStore()
    private(set) var user: Row?
    private var credentials: Credentials?
    private var refreshTask: Task<Void, Error>?
    private var signingOut = false
    private(set) var generation = 0
    private(set) var lastSignOutWarning: String?
    var accessToken: String? { credentials?.accessToken }
    var isSignedIn: Bool { user != nil && credentials != nil }
    var needsProfileCompletion: Bool { isSignedIn && user?["profile_completed"] as? Bool == false }
    var hasPendingRestoration: Bool { credentials != nil && user == nil }

    private init() {
        if let data = CredentialVault.read() { credentials = try? JSONDecoder().decode(Credentials.self, from: data) }
    }

    func restore() async {
        guard credentials != nil else { return }
        let epoch = generation
        let previousID = user?.text("id")
        do { user = try await APIClient.shared.call("session.get").object("user")
            if user?.text("id").isEmpty != false { user = nil }
        } catch let error as APIError where ["unauthorized", "session_expired", "token_expired"].contains(error.code) {
            guard epoch == generation else { return }
            do { try await refresh() } catch { if epoch == generation { clear() } }
        } catch { if epoch == generation { user = nil } else { return } }
        if previousID != user?.text("id") { NotificationCenter.default.post(name: .sessionChanged, object: nil) }
    }

    func accept(_ result: Row) async throws {
        let expiryFormatter = ISO8601DateFormatter()
        expiryFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let expiry = expiryFormatter.date(from: result.text("expires_at")) ?? ISO8601DateFormatter().date(from: result.text("expires_at"))
        guard !result.text("access_token").isEmpty, !result.text("refresh_token").isEmpty,
              expiry != nil else { throw URLError(.badServerResponse) }
        let previousID = user?.text("id")
        let next = Credentials(accessToken: result.text("access_token"), refreshToken: result.text("refresh_token"), expiresAt: result.text("expires_at"))
        let epoch = generation
        let verified = try await APIClient.shared.verifySession(accessToken: next.accessToken)
        try Task.checkCancellation()
        guard epoch == generation else { throw CancellationError() }
        guard !verified.text("id").isEmpty else { throw URLError(.badServerResponse) }
        try CredentialVault.save(JSONEncoder().encode(next))
        let changedAccount = previousID != verified.text("id")
        if changedAccount { generation += 1 }
        credentials = next
        user = verified
        if changedAccount { NotificationCenter.default.post(name: .sessionChanged, object: nil) }
    }

    func refresh() async throws {
        if let refreshTask { return try await refreshTask.value }
        guard let value = credentials, !value.refreshToken.isEmpty else { throw APIError(code: "unauthorized", message: "Please sign in again.") }
        let task = Task { @MainActor in
            let result = try await APIClient.shared.call("auth.refresh", ["refresh_token": value.refreshToken])
            try await accept(result)
        }
        refreshTask = task
        defer { refreshTask = nil }
        try await task.value
    }

    func updateCurrentProfile(_ profile: Row) {
        guard isSignedIn, var current = user, current.text("id") == profile.text("id") else { return }
        // Profile edits keep the current authentication session and account
        // generation. Authentication fields come only from session validation.
        for key in ["profile_completed", "display_name", "bio", "avatar_media_id", "avatar_url", "cover_media_id", "cover_url", "following_count", "follower_count", "post_count", "private_profile"] {
            if let value = profile[key] { current[key] = value }
        }
        user = current
    }

    func logout() async {
        guard !signingOut, let originalToken = accessToken else { return }
        signingOut = true
        defer { signingOut = false }
        let epoch = generation
        lastSignOutWarning = nil
        do { try await APIClient.shared.revokeSession(accessToken: originalToken) }
        catch { if epoch == generation { lastSignOutWarning = "Signed out on this device. The service could not confirm session revocation." } }
        if epoch == generation { clear() }
    }

    func clear() {
        generation += 1
        credentials = nil
        user = nil
        refreshTask?.cancel()
        refreshTask = nil
        if !CredentialVault.clear() { lastSignOutWarning = "Secure storage could not be cleared. Please retry signing out." }
        NotificationCenter.default.post(name: .sessionChanged, object: nil)
    }
}
