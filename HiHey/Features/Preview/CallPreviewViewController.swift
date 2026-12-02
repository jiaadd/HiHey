import UIKit
import AVFoundation

/// Requests real device permissions while keeping the call itself display-only.
/// No capture, recording, audio session or RTC is started.
@MainActor
final class CallPreviewViewController: BaseViewController {
    private let video: Bool
    private let peer: Row
    private let displayName: String
    private let accountID = SessionStore.shared.user?.text("id")
    private let gradient = CAGradientLayer()
    private let backgroundPortrait = RemoteImageView()
    private weak var ownPortrait: RemoteImageView?
    private weak var peerPortrait: RemoteImageView?
    private var profileTask: Task<Void, Never>?
    private let permissionStatus = UI.label("", size: 12)
    private let permissionButton = UIButton(type: .system)
    private weak var microphoneControl: UIButton?
    private var permissionRequestInFlight = false
    private var waitingPermissionName: String?
    private var permissionGeneration = 0
    private var displayVisible = false
    private var backgrounded = false
    private var closed = false
    private var speakerSelected = true
    private var microphoneSelected = true

    init(video: Bool, peer: Row = [:], name: String? = nil) {
        self.video = video; self.peer = peer
        displayName = name ?? (peer.text("display_name").isEmpty ? "Community member" : peer.text("display_name"))
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.color(0x342542)
        backgroundPortrait.contentMode = .scaleAspectFill; backgroundPortrait.clipsToBounds = true
        backgroundPortrait.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(backgroundPortrait)
        NSLayoutConstraint.activate([backgroundPortrait.topAnchor.constraint(equalTo: view.topAnchor), backgroundPortrait.bottomAnchor.constraint(equalTo: view.bottomAnchor), backgroundPortrait.leadingAnchor.constraint(equalTo: view.leadingAnchor), backgroundPortrait.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        setBackground(peer)
        let shade = UIView(); shade.isUserInteractionEnabled = false; shade.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(shade)
        gradient.colors = [UIColor.black.withAlphaComponent(0.28).cgColor, UIColor.black.withAlphaComponent(video ? 0.03 : 0.42).cgColor, UIColor.black.withAlphaComponent(0.94).cgColor]
        gradient.locations = [0, 0.50, 1]; shade.layer.addSublayer(gradient)
        NSLayoutConstraint.activate([shade.topAnchor.constraint(equalTo: view.topAnchor), shade.bottomAnchor.constraint(equalTo: view.bottomAnchor), shade.leadingAnchor.constraint(equalTo: view.leadingAnchor), shade.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        let back = roundControl("chevron.left", label: "End call", color: UIColor.black.withAlphaComponent(0.12), size: 22) { [weak self] in self?.closePreview() }
        back.layer.borderWidth = 1; back.layer.borderColor = UIColor.white.cgColor
        let heading = UI.label(displayName, size: 16, weight: .semibold); heading.textColor = .white; heading.textAlignment = .center; heading.numberOfLines = 1
        let info = roundControl("ellipsis", label: "Call options", color: UIColor.black.withAlphaComponent(0.12), size: 22) { [weak self] in self?.showCallOptions() }
        info.layer.borderWidth = 1; info.layer.borderColor = UIColor.white.cgColor
        let header = UIStackView(arrangedSubviews: [back, heading, info]); header.alignment = .center; header.spacing = 16
        header.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(header)
        NSLayoutConstraint.activate([header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8), header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20), header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20)])
        if video {
            let own = UIView(); own.clipsToBounds = true; own.layer.cornerRadius = 20; own.backgroundColor = Theme.color(0xDDD3E7)
            own.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(own)
            let photo = RemoteImageView(); photo.contentMode = .scaleAspectFill; photo.clipsToBounds = true
            photo.load(SessionStore.shared.user?.text("avatar_url")); photo.translatesAutoresizingMaskIntoConstraints = false; own.addSubview(photo); ownPortrait = photo
            let label = UI.label("You", size: 12, weight: .medium); label.textColor = .white; label.textAlignment = .center; label.backgroundColor = UIColor.black.withAlphaComponent(0.35)
            label.translatesAutoresizingMaskIntoConstraints = false; own.addSubview(label)
            NSLayoutConstraint.activate([own.topAnchor.constraint(equalTo: view.topAnchor, constant: 168), own.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -34), own.widthAnchor.constraint(equalToConstant: 120), own.heightAnchor.constraint(equalToConstant: 180), photo.topAnchor.constraint(equalTo: own.topAnchor), photo.bottomAnchor.constraint(equalTo: own.bottomAnchor), photo.leadingAnchor.constraint(equalTo: own.leadingAnchor), photo.trailingAnchor.constraint(equalTo: own.trailingAnchor), label.leadingAnchor.constraint(equalTo: own.leadingAnchor), label.trailingAnchor.constraint(equalTo: own.trailingAnchor), label.bottomAnchor.constraint(equalTo: own.bottomAnchor), label.heightAnchor.constraint(equalToConstant: 28)])
        } else {
            let avatar = CommunityUI.avatar(peer.text("avatar_url"), size: 100); avatar.layer.borderWidth = 0; avatar.layer.borderColor = UIColor.white.withAlphaComponent(0.7).cgColor; peerPortrait = avatar
            let name = UI.label(displayName, size: 16, weight: .semibold); name.textColor = .white; name.textAlignment = .center
            let dots = UIStackView(); dots.spacing = 8
            for index in 0..<3 {
                let dot = UIView(); dot.backgroundColor = UIColor.white.withAlphaComponent(index == 2 ? 1 : 0.5); dot.layer.cornerRadius = 5
                NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 10), dot.heightAnchor.constraint(equalToConstant: 10)])
                dots.addArrangedSubview(dot)
            }
            let person = UIStackView(arrangedSubviews: [avatar, name, dots]); person.axis = .vertical; person.spacing = 12; person.alignment = .center
            person.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(person)
            NSLayoutConstraint.activate([person.centerXAnchor.constraint(equalTo: view.centerXAnchor), person.topAnchor.constraint(equalTo: view.topAnchor, constant: 150), person.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 20), person.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20)])
        }
        let speaker = roundControl("speaker.wave.2.fill", label: "Speaker", color: UIColor.white.withAlphaComponent(0.32)) {}
        speaker.addAction(UIAction { [weak self, weak speaker] _ in guard let self else { return }; speakerSelected.toggle(); speaker?.setImage(UIImage(systemName: speakerSelected ? "speaker.wave.2.fill" : "speaker.slash.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 25)), for: .normal); speaker?.accessibilityValue = speakerSelected ? "On" : "Off" }, for: .touchUpInside)
        let end = roundControl("phone.down.fill", label: "End call", color: Theme.color(0xFF4748)) { [weak self] in self?.closePreview() }
        let mic = roundControl("mic.fill", label: "Microphone", color: UIColor.white.withAlphaComponent(0.32)) {}
        microphoneControl = mic
        mic.addAction(UIAction { [weak self, weak mic] _ in guard let self else { return }; microphoneSelected.toggle(); mic?.setImage(UIImage(systemName: microphoneSelected ? "mic.fill" : "mic.slash.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 25)), for: .normal); mic?.accessibilityValue = microphoneSelected ? "On" : "Off" }, for: .touchUpInside)
        let controls = UIStackView(arrangedSubviews: [speaker, end, mic]); controls.spacing = 62; controls.alignment = .center
        permissionStatus.textColor = .white; permissionStatus.textAlignment = .center
        permissionStatus.accessibilityIdentifier = "callPreview.permissions"
        var permissionStyle = UIButton.Configuration.filled()
        permissionStyle.baseForegroundColor = .white
        permissionStyle.baseBackgroundColor = UIColor.white.withAlphaComponent(0.22)
        permissionStyle.cornerStyle = .capsule
        permissionStyle.contentInsets = .init(top: 10, leading: 20, bottom: 10, trailing: 20)
        permissionButton.configuration = permissionStyle
        permissionButton.accessibilityIdentifier = "callPreview.permissionAction"
        permissionButton.addTarget(self, action: #selector(permissionAction), for: .touchUpInside)
        permissionButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let footer = UIStackView(arrangedSubviews: [permissionStatus, permissionButton, controls]); footer.axis = .vertical; footer.spacing = 14; footer.alignment = .center
        footer.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(footer)
        NSLayoutConstraint.activate([footer.centerXAnchor.constraint(equalTo: view.centerXAnchor), footer.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -32), permissionStatus.widthAnchor.constraint(equalTo: footer.widthAnchor), footer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -64)])
        NotificationCenter.default.addObserver(self, selector: #selector(accountChanged), name: .sessionChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(permissionForeground), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(permissionBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        updatePermissionDisplay()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        displayVisible = true
        refreshPermissions(requestIfNeeded: true)
        profileTask?.cancel()
        profileTask = Task { [weak self] in
            guard let self else { return }
            if video, let own = try? await APIClient.shared.call("profile.self"), !Task.isCancelled, accountID == SessionStore.shared.user?.text("id") { ownPortrait?.load(own.text("avatar_url")) }
            if !peer.text("id").isEmpty, let updated = try? await APIClient.shared.call("profile.get", ["id": peer.text("id")]), !Task.isCancelled, accountID == SessionStore.shared.user?.text("id") {
                setBackground(updated); peerPortrait?.load(updated.text("avatar_url"))
            }
        }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        displayVisible = false
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); gradient.frame = view.bounds }
    private func setBackground(_ profile: Row) {
        let url = profile.text("cover_url").isEmpty ? profile.text("avatar_url") : profile.text("cover_url")
        backgroundPortrait.isHidden = url.isEmpty
        if !url.isEmpty { backgroundPortrait.load(url) }
    }
    private func roundControl(_ symbol: String, label: String, color: UIColor, size: CGFloat = 50, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system); button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size == 50 ? 18 : 12)), for: .normal)
        button.tintColor = .white; button.backgroundColor = color; button.layer.cornerRadius = size == 50 ? 25 : 11; button.accessibilityLabel = label
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: size), button.heightAnchor.constraint(equalToConstant: size)])
        return button
    }
    private func showCallOptions() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Permissions", style: .default) { [weak self] _ in self?.permissionAction() })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.maxX - 44, y: view.safeAreaInsets.top + 32, width: 1, height: 1)
        present(sheet, animated: true)
    }
    private var requiredPermissions: [(name: String, mediaType: AVMediaType)] {
        video ? [("Camera", .video), ("Microphone", .audio)] : [("Microphone", .audio)]
    }
    private var canUpdatePermissions: Bool {
        !closed && displayVisible && !backgrounded && viewIfLoaded?.window != nil &&
        UIApplication.shared.applicationState == .active && SessionStore.shared.isSignedIn &&
        accountID == SessionStore.shared.user?.text("id")
    }
    private func updatePermissionDisplay() {
        let states = requiredPermissions.map { (name: $0.name, status: AVCaptureDevice.authorizationStatus(for: $0.mediaType)) }
        let unavailable = states.filter { $0.status == .denied || $0.status == .restricted }
        permissionStatus.text = unavailable.isEmpty ? nil : "Allow \(unavailable.map { $0.name.lowercased() }.joined(separator: " and ")) access."
        permissionStatus.isHidden = unavailable.isEmpty
        let pending = states.filter { $0.status == .notDetermined }
        let denied = states.contains { $0.status == .denied }
        permissionButton.isHidden = pending.isEmpty && !denied
        permissionButton.isEnabled = !permissionRequestInFlight
        permissionButton.configuration?.title = permissionRequestInFlight ? "Waiting for permission…" : !pending.isEmpty ? "Allow \(pending.map { $0.name.lowercased() }.joined(separator: " and "))" : "Open Settings"
        let microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        microphoneControl?.isEnabled = microphoneAllowed
        microphoneControl?.alpha = microphoneAllowed ? 1 : 0.45
        microphoneControl?.accessibilityHint = microphoneAllowed ? "Toggle microphone." : "Allow microphone access using the permission action."
    }
    private func refreshPermissions(requestIfNeeded: Bool) {
        guard canUpdatePermissions else { return }
        updatePermissionDisplay()
        guard requestIfNeeded, !permissionRequestInFlight, presentedViewController == nil,
              let permission = requiredPermissions.first(where: { AVCaptureDevice.authorizationStatus(for: $0.mediaType) == .notDetermined }) else { return }
        permissionRequestInFlight = true
        waitingPermissionName = permission.name
        updatePermissionDisplay()
        let generation = permissionGeneration
        // Apple's completion can arrive on any queue, after backgrounding or
        // closing. The system prompt itself is not cancellable.
        AVCaptureDevice.requestAccess(for: permission.mediaType) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.closed, generation == self.permissionGeneration,
                      self.accountID == SessionStore.shared.user?.text("id") else { return }
                self.permissionRequestInFlight = false
                self.waitingPermissionName = nil
                // A video preview asks for both permissions, even if the first
                // is denied. A background callback waits for the next foreground.
                self.refreshPermissions(requestIfNeeded: true)
            }
        }
    }
    @objc private func permissionAction() {
        guard canUpdatePermissions, !permissionRequestInFlight else { return }
        if requiredPermissions.contains(where: { AVCaptureDevice.authorizationStatus(for: $0.mediaType) == .notDetermined }) {
            refreshPermissions(requestIfNeeded: true)
        } else if requiredPermissions.contains(where: { AVCaptureDevice.authorizationStatus(for: $0.mediaType) == .denied }),
                  let settings = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(settings, options: [:]) { [weak self] opened in
                Task { @MainActor [weak self] in
                    guard let self, !opened, self.canUpdatePermissions else { return }
                    self.showError(APIError(code: "settings_unavailable", message: "Settings could not be opened. Open the Settings app and allow the missing permissions for this app."))
                }
            }
        }
    }
    @objc private func permissionForeground() {
        backgrounded = false
        refreshPermissions(requestIfNeeded: true)
    }
    @objc private func permissionBackground() { backgrounded = true }
    @objc private func accountChanged() { if accountID != SessionStore.shared.user?.text("id") { closePreview() } }
    @objc private func closePreview() {
        guard !closed else { return }
        closed = true; displayVisible = false; permissionGeneration += 1
        profileTask?.cancel()
        if presentingViewController != nil { dismiss(animated: true) } else { navigationController?.popViewController(animated: true) }
    }
    deinit { profileTask?.cancel(); NotificationCenter.default.removeObserver(self) }
}
