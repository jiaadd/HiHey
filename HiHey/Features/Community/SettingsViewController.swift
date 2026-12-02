import UIKit

@MainActor
final class SettingsViewController: CommunityScreen {
    private var deleting = false
    private var signingOut = false
    private var deleteRequestID = UUID().uuidString
    override func viewDidLoad() { super.viewDidLoad(); title = "Settings"; hidesBottomBarWhenPushed = true; content.spacing = 13; configureContent(horizontal: 24, top: 20) }
    override func invalidateContent() { super.invalidateContent(); deleteRequestID = UUID().uuidString }
    override func reload() {
        guard SessionStore.shared.isSignedIn else { refresh.endRefreshing(); signInPrompt(); return }
        render()
        refresh.endRefreshing()
    }
    private func render() {
        clearContent()
        if AppConfiguration.shared.appleSignInEnabled {
            content.addArrangedSubview(settingRow("Link Apple account") { [weak self] in
                guard let self else { return }; present(UINavigationController(rootViewController: LoginViewController(linkApple: true)), animated: true)
            })
        }
        content.addArrangedSubview(settingRow("Blacklist") { [weak self] in self?.push(RelationsViewController(kind: "blocked")) })
        content.addArrangedSubview(settingRow("Privacy policy") { [weak self] in self?.push(PrivacyPolicyViewController()) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: [
            UIAction(title: "Open-source licenses") { [weak self] _ in self?.push(FontLicenseViewController()) }
        ]))
        if #available(iOS 26.0, *) { navigationItem.rightBarButtonItem?.hidesSharedBackground = true }
        let delete = settingRow(deleting ? "Deleting account…" : "Deletion of account") { [weak self] in self?.confirmDeletion() }
        delete.isEnabled = !deleting; content.addArrangedSubview(delete)
        content.addArrangedSubview(settingRow("Log Out") { [weak self] in self?.logout() })
        let language = CommunityUI.stack([CommunityUI.label("Language", size: 17, weight: .medium), UIView()], axis: .horizontal)
        language.accessibilityLabel = "Language, English"; language.isAccessibilityElement = true
        language.alignment = .center; content.addArrangedSubview(outlinedRow(language))
    }
    private func settingRow(_ title: String, action: @escaping () -> Void) -> UIButton {
        var style = UIButton.Configuration.plain(); style.title = title; style.baseForegroundColor = Theme.text
        style.contentInsets = .init(top: 17, leading: 24, bottom: 17, trailing: 24)
        style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = .systemFont(ofSize: 16, weight: .medium); return result }
        let button = PrototypeCornerButton(configuration: style, primaryAction: UIAction { _ in action() })
        button.prototypeCorners = .allCorners; button.prototypeRadius = 11
        button.contentHorizontalAlignment = .leading; button.backgroundColor = .white; button.layer.cornerRadius = 11
        button.layer.borderWidth = 0.5; button.layer.borderColor = UIColor.black.cgColor; button.heightAnchor.constraint(greaterThanOrEqualToConstant: 61).isActive = true
        return button
    }
    private func outlinedRow(_ line: UIView) -> UIView {
        let row = UIView(); row.backgroundColor = .white; row.layer.cornerRadius = 11; row.layer.borderWidth = 0.5; row.layer.borderColor = UIColor.black.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false; row.addSubview(line)
        NSLayoutConstraint.activate([row.heightAnchor.constraint(greaterThanOrEqualToConstant: 61), line.topAnchor.constraint(equalTo: row.topAnchor, constant: 13), line.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -13), line.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 24), line.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -18)])
        return row
    }
    private func logout() {
        guard !signingOut, !deleting else { return }
        let alert = UIAlertController(title: "Log out?", message: "Your posts and messages remain in your account.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Log out", style: .destructive) { [weak self] _ in
            guard let self, !self.signingOut else { return }
            self.signingOut = true
            self.content.isUserInteractionEnabled = false
            let epoch = SessionStore.shared.generation
            Task { @MainActor in
                defer { self.signingOut = false; self.content.isUserInteractionEnabled = true }
                await SessionStore.shared.logout()
                guard !SessionStore.shared.isSignedIn, SessionStore.shared.generation == epoch + 1 else { return }
                if let warning = SessionStore.shared.lastSignOutWarning {
                    let alert = UIAlertController(title: "Signed out on this device", message: warning, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.navigationController?.popToRootViewController(animated: true) })
                    (AppCoordinator.shared.current ?? self).present(alert, animated: true)
                } else { self.navigationController?.popToRootViewController(animated: true) }
            }
        })
        present(alert, animated: true)
    }
    private func confirmDeletion() {
        guard !deleting else { return }
        let alert = UIAlertController(title: "Delete your account?", message: "Your account, community profile, and associated content will be processed for deletion. Required financial records may be retained. This is different from logging out.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Request deletion", style: .destructive) { [weak self] _ in self?.deleteAccount() })
        present(alert, animated: true)
    }
    private func deleteAccount() {
        guard !deleting else { return }
        deleting = true
        render()
        let account = SessionStore.shared.user?.text("id")
        let epoch = SessionStore.shared.generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { deleting = false; if isViewLoaded && view.window != nil { render() } }
            guard epoch == SessionStore.shared.generation else { return }
            do {
                let result = try await APIClient.shared.call("account.delete", ["request_id": deleteRequestID])
                guard account == SessionStore.shared.user?.text("id") else { return }
                let status = result.text("status")
                if ["completed", "deleted"].contains(status) {
                    await SessionStore.shared.logout()
                    navigationController?.popToRootViewController(animated: true)
                } else {
                    let alert = UIAlertController(title: "Deletion in progress", message: result.text("message").isEmpty ? "The service is processing your account deletion. Retrying uses the same request and will not create another deletion operation." : result.text("message"), preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    present(alert, animated: true)
                }
            } catch { showError(error) }
        }
    }
}

@MainActor
private final class FontLicenseViewController: CommunityScreen {
    override func viewDidLoad() { super.viewDidLoad(); title = "Open-source licenses" }
    override func reload() {
        clearContent()
        content.addArrangedSubview(CommunityUI.label("Merienda · The Merienda Project Authors", size: 19, weight: .semibold))
        if let url = Bundle.main.url(forResource: "OFL-Merienda", withExtension: "txt"), let license = try? String(contentsOf: url, encoding: .utf8) { content.addArrangedSubview(CommunityUI.label(license, size: 14)) }
        content.addArrangedSubview(CommunityUI.label("Lemon · Eduardo Tunni", size: 19, weight: .semibold))
        if let url = Bundle.main.url(forResource: "OFL-Lemon", withExtension: "txt"), let license = try? String(contentsOf: url, encoding: .utf8) { content.addArrangedSubview(CommunityUI.label(license, size: 14)) }
        content.addArrangedSubview(CommunityUI.label("Lobster · The Lobster Project Authors", size: 19, weight: .semibold))
        if let url = Bundle.main.url(forResource: "OFL-Lobster", withExtension: "txt"), let license = try? String(contentsOf: url, encoding: .utf8) {
            content.addArrangedSubview(CommunityUI.label(license, size: 14))
        }
        refresh.endRefreshing()
    }
}
