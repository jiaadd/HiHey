import UIKit

@MainActor
final class AppCoordinator: NSObject, UITabBarControllerDelegate {
    static let shared = AppCoordinator()
    private(set) var tabs: UITabBarController = PrototypeTabBarController()
    private var sessionObserver: NSObjectProtocol?
    private var activeUserID: String?
    private var pendingURL: URL?
    private var bootstrapReady = false

    func start(in window: UIWindow) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.titleTextAttributes = [.foregroundColor: Theme.text, .font: UIFont.systemFont(ofSize: 18, weight: .semibold)]
        let back = UIImage(systemName: "chevron.backward.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .regular))
        appearance.setBackIndicatorImage(back, transitionMaskImage: back)
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().tintColor = .black
        tabs.delegate = self
        let controllers: [(UIViewController, String, String)] = [
            (HomeViewController(), "Home", "house"),
            (MessagesViewController(), "Messages", "bubble.left.and.bubble.right"),
            (UIViewController(), "Post", "plus.circle.fill"),
            (CommunityViewController(), "Community", "person.2"),
            (ProfileViewController(isTabRoot: true), "Me", "person.crop.circle")
        ]
        tabs.viewControllers = controllers.map { controller, title, symbol in
            let nav = UINavigationController(rootViewController: controller)
            nav.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), selectedImage: nil)
            controller.navigationItem.backButtonDisplayMode = .minimal
            return nav
        }
        if let prototypeTabs = tabs as? PrototypeTabBarController {
            prototypeTabs.configure { [weak self] index in
                guard let self, let controller = tabs.viewControllers?[index] else { return false }
                return tabBarController(tabs, shouldSelect: controller)
            }
        }
        let startup = StartupViewController()
        window.rootViewController = startup
        window.makeKeyAndVisible()
        sessionObserver = NotificationCenter.default.addObserver(forName: .sessionChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let nextID = SessionStore.shared.user?.text("id")
                if let previousID = self.activeUserID, previousID != nextID {
                    self.tabs.dismiss(animated: false)
                    self.tabs.viewControllers?.compactMap { $0 as? UINavigationController }.forEach { $0.popToRootViewController(animated: false) }
                }
                self.activeUserID = nextID
            }
        }
        // Configuration and session requests are independent. Public links must
        // not hold session restoration behind a second network timeout.
        Task { await AppConfiguration.shared.refresh() }
        restoreSession(in: window, startup: startup)
    }

    private func restoreSession(in window: UIWindow, startup: StartupViewController) {
        startup.showLoading()
        Task {
            await SessionStore.shared.restore()
            if SessionStore.shared.hasPendingRestoration {
                startup.showFailure { [weak self, weak startup, weak window] in
                    guard let self, let startup, let window else { return }
                    self.restoreSession(in: window, startup: startup)
                }
                return
            }
            UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve) {
                window.rootViewController = self.tabs
            } completion: { _ in
                self.presentProfileCompletionIfNeeded(from: self.tabs)
            }
            bootstrapReady = true
            if let url = pendingURL { pendingURL = nil; open(url) }
        }
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        guard let index = tabs.viewControllers?.firstIndex(of: viewController), index == 2 else { return true }
        guard let from = current else { return false }
        protected(from: from) {
            let navigation = UINavigationController(rootViewController: PublishViewController())
            navigation.modalPresentationStyle = .fullScreen
            from.present(navigation, animated: true)
        }
        return false
    }

    var current: UIViewController? {
        var value = (tabs.selectedViewController as? UINavigationController)?.visibleViewController ?? tabs.selectedViewController
        while let presented = value?.presentedViewController { value = (presented as? UINavigationController)?.visibleViewController ?? presented }
        return value
    }

    func protected(from: UIViewController, action: @escaping () -> Void) {
        if !SessionStore.shared.isSignedIn { showLogin(from: from, completion: action) }
        else if SessionStore.shared.needsProfileCompletion { presentProfileCompletionIfNeeded(from: from, completion: action) }
        else { action() }
    }
    private func presentProfileCompletionIfNeeded(from: UIViewController, completion: @escaping () -> Void = {}) {
        guard SessionStore.shared.needsProfileCompletion, from.presentedViewController == nil else { return }
        let profile = EditProfileViewController(profile: SessionStore.shared.user ?? [:], completingProfile: true)
        let navigation = UINavigationController(rootViewController: profile)
        navigation.isModalInPresentation = true
        navigation.modalPresentationStyle = .fullScreen
        profile.onCompleted = { [weak navigation] in navigation?.dismiss(animated: true, completion: completion) }
        from.present(navigation, animated: true)
    }
    func showLogin(from: UIViewController, completion: @escaping () -> Void = {}) {
        guard !(from is LoginViewController) else { return }
        let login = LoginViewController()
        login.onSuccess = completion
        from.present(UINavigationController(rootViewController: login), animated: true)
    }
    func showChat(peerID: String, from: UIViewController) {
        protected(from: from) {
            Task {
                do {
                    let conversation = try await APIClient.shared.call("conversations.open", ["peer_id": peerID])
                    from.navigationController?.pushViewController(ChatViewController(conversation: conversation), animated: true)
                } catch { (from as? BaseViewController)?.showError(error) }
            }
        }
    }
    func openConversation(id: String) {
        tabs.selectedIndex = 1
        guard let nav = tabs.selectedViewController as? UINavigationController else { return }
        protected(from: nav.visibleViewController ?? nav) {
            nav.pushViewController(ChatViewController(conversation: ["id": id]), animated: true)
        }
    }
    func showWallet(from: UIViewController) { protected(from: from) { from.navigationController?.pushViewController(WalletViewController(), animated: true) } }
    func showCheckIn(from: UIViewController) { protected(from: from) { from.navigationController?.pushViewController(CheckInViewController(), animated: true) } }
    func shareVideo(id: String, from: UIViewController) { protected(from: from) { from.present(UINavigationController(rootViewController: ShareConversationViewController(postID: id)), animated: true) } }
    func openVideo(id: String, from: UIViewController, fromSharedMessage: Bool = false) { from.navigationController?.pushViewController(VideoDetailViewController(postID: id, fromSharedMessage: fromSharedMessage), animated: true) }

    func open(_ url: URL) {
        if !bootstrapReady { pendingURL = url; return }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil, components.port == nil,
              url.scheme == "yoga-community" || (url.scheme == "https" && url.host == AppConfiguration.shared.shareBaseURL?.host) else { return }
        let pieces = url.pathComponents.filter { $0 != "/" }
        // Supabase email templates supply TokenHash. Recovery credentials never
        // become the active session and bearer tokens in a URL are not accepted.
        if url.scheme == "yoga-community", url.host == "auth" {
            guard let from = current, pieces.count == 1, let route = pieces.first,
                  ["verify", "reset"].contains(route), components.fragment == nil,
                  let tokens = components.queryItems?.filter({ $0.name == "token_hash" }), tokens.count == 1,
                  let tokenHash = tokens.first?.value, !tokenHash.isEmpty, tokenHash.count <= 512,
                  tokenHash.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return }
            let screen = PasswordRecoveryViewController(mode: route == "verify" ? .verify : .reset, tokenHash: tokenHash)
            from.present(UINavigationController(rootViewController: screen), animated: true)
            return
        }
        var route = url.scheme == "yoga-community" ? (url.host ?? "") : (pieces.first ?? "")
        var id = url.scheme == "yoga-community" ? pieces.first : pieces.dropFirst().first
        if url.scheme == "https", let sharedID = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value {
            route = "post"; id = sharedID
        }
        guard let from = current else { return }
        if ["post", "share"].contains(route), let id, UUID(uuidString: id) != nil {
            openVideo(id: id, from: from, fromSharedMessage: route == "share" || url.scheme == "https")
        }
        if route == "chat", let id, UUID(uuidString: id) != nil { openConversation(id: id) }
    }
}

/// Keeps the original five routes while matching the prototype's fixed black bar.
/// The native tab bar stays hidden, including on newer systems with floating bars.
@MainActor
private final class PrototypeTabBarController: UITabBarController, UINavigationControllerDelegate {
    private let bar = UIView()
    private let items = UIStackView()
    private var buttons: [UIButton] = []
    private var barHeight: NSLayoutConstraint!
    private var requestSelection: ((Int) -> Bool)?
    private var barVisible = true
    private var updatingInsets = false
    private var badgeObservations: [NSKeyValueObservation] = []
    private var badgeLabels: [UILabel] = []
    override var selectedIndex: Int { didSet { updateSelection(); updateVisibility() } }

    func configure(selection: @escaping (Int) -> Bool) {
        requestSelection = selection
        loadViewIfNeeded()
        viewControllers?.compactMap { $0 as? UINavigationController }.forEach { $0.delegate = self }
        badgeObservations = (viewControllers ?? []).map { controller in
            controller.tabBarItem.observe(\.badgeValue, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.updateBadges() }
            }
        }
        updateSelection()
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        tabBar.isHidden = true
        bar.backgroundColor = .black; bar.layer.cornerRadius = 10
        bar.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        items.axis = .horizontal; items.distribution = .fillEqually; items.alignment = .fill
        bar.translatesAutoresizingMaskIntoConstraints = false; items.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar); bar.addSubview(items)
        barHeight = bar.heightAnchor.constraint(equalToConstant: 92)
        NSLayoutConstraint.activate([bar.leadingAnchor.constraint(equalTo: view.leadingAnchor), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor), bar.bottomAnchor.constraint(equalTo: view.bottomAnchor), barHeight, items.topAnchor.constraint(equalTo: bar.topAnchor, constant: 2), items.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 5), items.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -5), items.heightAnchor.constraint(equalToConstant: 56)])
        for (index, title) in ["Home", "Messages", "Post", "Community", "Me"].enumerated() {
            let button = UIButton(type: .system)
            button.tag = index; button.accessibilityLabel = title
            button.addAction(UIAction { [weak self] _ in
                guard let self, requestSelection?(index) ?? true else { return }
                selectedIndex = index
            }, for: .touchUpInside)
            items.addArrangedSubview(button); buttons.append(button)
            let badge = UILabel(); badge.backgroundColor = .systemOrange; badge.textColor = .white
            badge.font = .systemFont(ofSize: 10, weight: .semibold); badge.textAlignment = .center
            badge.layer.cornerRadius = 8; badge.clipsToBounds = true; badge.isHidden = true
            badge.translatesAutoresizingMaskIntoConstraints = false; button.addSubview(badge)
            NSLayoutConstraint.activate([badge.topAnchor.constraint(equalTo: button.topAnchor, constant: 3), badge.leadingAnchor.constraint(equalTo: button.centerXAnchor, constant: 8), badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 16), badge.heightAnchor.constraint(equalToConstant: 16)])
            badgeLabels.append(badge)
        }
        updateSelection()
    }
    private func updateSelection() {
        guard isViewLoaded else { return }
        let symbols = ["house", "bubble.left.and.bubble.right", "paperplane.fill", "square.stack", "person.crop.circle"]
        let assets = ["TabHome", "TabMessages", "TabPost", "TabCommunity", "TabMe"]
        let labels = ["Home", "News", "", "Dynamic", "Me"]
        for (index, button) in buttons.enumerated() {
            let selected = index == selectedIndex
            var configuration = UIButton.Configuration.plain()
            configuration.title = labels[index]; configuration.imagePlacement = .top; configuration.imagePadding = 4
            configuration.baseForegroundColor = .white
            configuration.contentInsets = .init(top: 7, leading: 0, bottom: 6, trailing: 0)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var result = incoming; result.font = UIFont.systemFont(ofSize: 11, weight: .medium); return result
            }
            let assetName = assets[index] + (selected && index != 2 ? "Selected" : "")
            configuration.image = UIImage(named: assetName)?.withRenderingMode(.alwaysOriginal) ?? UIImage(systemName: symbols[index], withConfiguration: UIImage.SymbolConfiguration(pointSize: index == 2 ? 24 : 22, weight: .regular))?.withTintColor(selected || index == 2 ? Theme.purple : .white, renderingMode: .alwaysOriginal)
            if index == 2 && UIImage(named: "TabPost") == nil {
                configuration.background.backgroundColor = .white
                configuration.background.cornerRadius = 18
                configuration.background.backgroundInsets = .init(top: 10, leading: 9, bottom: 12, trailing: 9)
            }
            button.configuration = configuration
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
        updateBadges()
    }
    private func updateBadges() {
        for (index, badge) in badgeLabels.enumerated() {
            let value = viewControllers?[index].tabBarItem.badgeValue ?? ""
            badge.text = value; badge.isHidden = value.isEmpty
            buttons[index].accessibilityValue = value.isEmpty ? nil : "\(value) unread"
        }
    }
    private func updateVisibility() {
        guard isViewLoaded else { return }
        let controller = (selectedViewController as? UINavigationController)?.topViewController ?? selectedViewController
        barVisible = controller?.hidesBottomBarWhenPushed != true
        bar.isHidden = !barVisible
        view.setNeedsLayout()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tabBar.isHidden = true
        let bottom = view.window?.safeAreaInsets.bottom ?? 0
        barHeight.constant = 49 + bottom
        view.bringSubviewToFront(bar)
        guard !updatingInsets else { return }
        updatingInsets = true
        for controller in viewControllers ?? [] {
            let base = controller.view.safeAreaInsets.bottom - controller.additionalSafeAreaInsets.bottom
            let desired = bottom + (barVisible ? 58 : 0)
            let extra = max(0, desired - base)
            if abs(controller.additionalSafeAreaInsets.bottom - extra) > 0.5 {
                controller.additionalSafeAreaInsets.bottom = extra
            }
        }
        updatingInsets = false
    }
    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        guard navigationController === selectedViewController else { return }
        barVisible = !viewController.hidesBottomBarWhenPushed
        bar.isHidden = !barVisible
        view.setNeedsLayout()
    }
    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) { updateVisibility() }
}

/// The launch art remains centered while a real Keychain session is restored.
@MainActor
private final class StartupViewController: BaseViewController {
    private let activity = UIActivityIndicatorView(style: .medium)
    private let caption = UI.label("Finding your flow…", size: 14)
    private var retry: UIButton!
    private var retryAction: (() -> Void)?
    private var feedbackTask: Task<Void, Never>?
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        let logo = UIImageView(image: UIImage(named: "BrandLogo"))
        logo.contentMode = .scaleAspectFit
        logo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logo)
        NSLayoutConstraint.activate([logo.widthAnchor.constraint(equalToConstant: 100), logo.heightAnchor.constraint(equalToConstant: 100), logo.centerXAnchor.constraint(equalTo: view.centerXAnchor), logo.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        activity.color = .black
        activity.accessibilityLabel = "Restoring your session"
        caption.textAlignment = .center; caption.textColor = Theme.muted
        retry = UI.button("Try again", image: "arrow.clockwise") { [weak self] in self?.retryAction?() }
        retry.isHidden = true
        let feedback = UIStackView(arrangedSubviews: [activity, caption, retry])
        feedback.axis = .vertical; feedback.alignment = .center; feedback.spacing = 16
        feedback.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(feedback)
        NSLayoutConstraint.activate([feedback.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 28), feedback.centerXAnchor.constraint(equalTo: view.centerXAnchor), feedback.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24), feedback.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24), feedback.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20)])
        caption.isHidden = true; activity.isHidden = true
    }
    func showLoading() {
        loadViewIfNeeded()
        feedbackTask?.cancel()
        retryAction = nil; retry.isHidden = true
        caption.text = "Finding your flow…"; caption.isHidden = true; activity.isHidden = true
        feedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            caption.isHidden = false; activity.isHidden = false; activity.startAnimating()
        }
    }
    func showFailure(retry action: @escaping () -> Void) {
        feedbackTask?.cancel(); activity.stopAnimating(); activity.isHidden = true
        caption.isHidden = false
        caption.text = "We couldn't reconnect to your account.\nCheck your connection and try again."
        retryAction = action; retry.isHidden = false
    }
    deinit { feedbackTask?.cancel() }
}
