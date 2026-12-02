import UIKit
import PhotosUI
import UniformTypeIdentifiers
import SafariServices

@MainActor
enum CommunityUI {
    static func label(_ text: String, size: CGFloat = 16, weight: UIFont.Weight = .regular, color: UIColor? = nil) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: size, weight: weight))
        label.textColor = color ?? Theme.text
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    static func button(_ title: String, symbol: String? = nil, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.image = symbol.flatMap { UIImage(systemName: $0) }
        configuration.imagePadding = 7
        configuration.baseBackgroundColor = primary ? .black : Theme.surface
        configuration.baseForegroundColor = primary ? .white : Theme.text
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .init(top: 13, leading: 16, bottom: 13, trailing: 16)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = title
        return button
    }

    static func icon(_ symbol: String, label: String, color: UIColor = .black, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .regular))
        configuration.baseForegroundColor = color
        configuration.contentInsets = .init(top: 10, leading: 10, bottom: 10, trailing: 10)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    static func displayTitle(_ text: String, size: CGFloat = 32) -> UILabel {
        let label = self.label(text, size: size, weight: .bold, color: .black)
        label.font = Theme.displayFont(size: size)
        label.layer.shadowColor = UIColor.white.cgColor
        label.layer.shadowOffset = CGSize(width: -1, height: 2)
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 0
        return label
    }

    static func inset(_ child: UIView, horizontal: CGFloat = 18, vertical: CGFloat = 0) -> UIView {
        let container = UIView()
        child.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: container.topAnchor, constant: vertical),
            child.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -vertical),
            child.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: horizontal),
            child.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -horizontal)
        ])
        return container
    }

    static func stack(_ views: [UIView] = [], axis: NSLayoutConstraint.Axis = .vertical, spacing: CGFloat = 12) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = axis
        stack.spacing = spacing
        stack.alignment = .fill
        return stack
    }

    static func card(_ content: UIView, color: UIColor? = nil) -> UIView {
        let card = UIView()
        card.backgroundColor = color ?? Theme.surface
        card.layer.cornerRadius = 14
        card.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
        ])
        return card
    }

    static func field(_ placeholder: String) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.backgroundColor = Theme.surface
        field.textColor = Theme.text
        field.font = .systemFont(ofSize: 16)
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
        return field
    }

    static func image(_ url: String?, height: CGFloat = 220) -> RemoteImageView {
        let image = RemoteImageView()
        image.backgroundColor = Theme.purple.withAlphaComponent(0.10)
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        image.layer.cornerRadius = 20
        image.heightAnchor.constraint(equalToConstant: height).isActive = true
        image.load(url)
        return image
    }

    static func avatar(_ url: String?, size: CGFloat = 48) -> RemoteImageView {
        let image = self.image(url, height: size)
        image.widthAnchor.constraint(equalToConstant: size).isActive = true
        image.layer.cornerRadius = size / 2
        image.accessibilityLabel = "Profile photo"
        return image
    }

    static func date(_ value: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = parser.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func relativeDate(_ value: String) -> String {
        let parser = ISO8601DateFormatter(); parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = parser.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { return "" }
        let formatter = RelativeDateTimeFormatter(); formatter.locale = Locale(identifier: "en_US"); formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func present(_ sheet: UIAlertController, from owner: UIViewController, source: UIView? = nil) {
        sheet.popoverPresentationController?.sourceView = source ?? owner.view
        sheet.popoverPresentationController?.sourceRect = source?.bounds ?? CGRect(x: owner.view.bounds.midX, y: owner.view.bounds.midY, width: 1, height: 1)
        owner.present(sheet, animated: true)
    }

    static func error(_ message: String) -> Error {
        NSError(domain: "Community", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    static func notify() {
        NotificationCenter.default.post(name: .contentChanged, object: nil)
    }
}

@MainActor
class CommunityScreen: BaseViewController {
    let scrollView = UIScrollView()
    let content = CommunityUI.stack(spacing: 18)
    let refresh = UIRefreshControl()
    var loadTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private let background = PrototypeBackgroundView()
    private var contentLeading: NSLayoutConstraint!
    private var contentTrailing: NSLayoutConstraint!
    private var contentWidth: NSLayoutConstraint!
    private var contentTop: NSLayoutConstraint!
    private var safeTop: NSLayoutConstraint!
    private var fullTop: NSLayoutConstraint!
    private var scrollBottom: NSLayoutConstraint!
    var hidesNavigationBar = false
    private var sessionEpoch = 0
    private(set) var loadGeneration = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        background.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(background)
        NSLayoutConstraint.activate([background.topAnchor.constraint(equalTo: view.topAnchor), background.bottomAnchor.constraint(equalTo: view.bottomAnchor), background.leadingAnchor.constraint(equalTo: view.leadingAnchor), background.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        scrollView.keyboardDismissMode = .interactive
        scrollView.alwaysBounceVertical = true
        scrollView.refreshControl = refresh
        refresh.addTarget(self, action: #selector(refreshRequested), for: .valueChanged)
        view.addSubview(scrollView)
        scrollView.addSubview(content)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        contentLeading = content.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 18)
        contentTrailing = content.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -18)
        contentWidth = content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -36)
        contentTop = content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16)
        safeTop = scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        fullTop = scrollView.topAnchor.constraint(equalTo: view.topAnchor)
        scrollBottom = scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        NSLayoutConstraint.activate([
            safeTop,
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollBottom,
            contentTop, contentLeading, contentTrailing,
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            contentWidth
        ])
        for name in [Notification.Name.sessionChanged, .contentChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                Task { @MainActor in
                    guard let self else { return }
                    if notification.name == .sessionChanged { self.invalidateContent() }
                    if self.viewIfLoaded?.window != nil { self.reload() }
                }
            })
        }
    }

    func configureContent(horizontal: CGFloat = 18, top: CGFloat = 16, fullBleed: Bool = false) {
        loadViewIfNeeded()
        contentLeading.constant = horizontal; contentTrailing.constant = -horizontal; contentWidth.constant = -horizontal * 2
        contentTop.constant = top
        safeTop.isActive = !fullBleed; fullTop.isActive = fullBleed
        scrollView.contentInsetAdjustmentBehavior = fullBleed ? .never : .automatic
    }
    func installBottomAccessory(_ accessory: UIView, horizontal: CGFloat = 18, bottom: CGFloat = 8) {
        loadViewIfNeeded()
        accessory.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(accessory)
        scrollBottom.isActive = false
        scrollBottom = scrollView.bottomAnchor.constraint(equalTo: accessory.topAnchor, constant: -12)
        NSLayoutConstraint.activate([scrollBottom, accessory.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: horizontal), accessory.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -horizontal), accessory.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -bottom)])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(hidesNavigationBar, animated: animated)
        reload()
    }

    @objc private func refreshRequested() { reload() }
    func reload() { refresh.endRefreshing() }
    func invalidateContent() {
        loadGeneration += 1
        loadTask?.cancel()
        clearContent()
    }
    @discardableResult func beginLoad() -> Int {
        loadGeneration += 1
        loadTask?.cancel()
        sessionEpoch = SessionStore.shared.generation
        return loadGeneration
    }
    func accepts(_ generation: Int) -> Bool { generation == loadGeneration && sessionEpoch == SessionStore.shared.generation && !Task.isCancelled }
    func clearContent() {
        for view in content.arrangedSubviews { content.removeArrangedSubview(view); view.removeFromSuperview() }
    }
    func empty(_ title: String, detail: String? = nil, compact: Bool = false) {
        let illustration: UIView
        if title == "Loading…" {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.color = .black; spinner.startAnimating(); illustration = spinner
        } else { illustration = PrototypeEmptyIllustration() }
        illustration.heightAnchor.constraint(equalToConstant: title == "Loading…" ? 44 : 104).isActive = true
        let heading = CommunityUI.label(title, size: 13, weight: .regular)
        heading.textAlignment = .center
        let message = CommunityUI.stack([illustration, heading], spacing: 16)
        message.alignment = .center
        if let detail, title != "No content", title != "No results" {
            let text = CommunityUI.label(detail, size: 13, color: Theme.muted)
            text.textAlignment = .center
            message.addArrangedSubview(text)
        }
        let container = UIView()
        container.addSubview(message); message.translatesAutoresizingMaskIntoConstraints = false
        content.addArrangedSubview(container)
        let fraction: CGFloat = compact ? 0.25 : (title == "No content" || title == "No results" ? 0.86 : 0.68)
        let height = container.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor, multiplier: fraction)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([height, message.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: !compact && (title == "No content" || title == "No results") ? -22 : 0), message.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16), message.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16), message.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor, constant: 32), message.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -32)])
    }
    func failed(_ error: Error) {
        refresh.endRefreshing()
        if error is CancellationError { return }
        clearContent()
        empty("Could not load this page", detail: error.localizedDescription)
        content.addArrangedSubview(CommunityUI.button("Try again", symbol: "arrow.clockwise", primary: true) { [weak self] in self?.reload() })
    }
    func signInPrompt() {
        clearContent()
        empty("Make yourself at home", detail: "Sign in to publish, chat, and keep your community in sync.")
        content.addArrangedSubview(CommunityUI.button("Sign in", primary: true) { [weak self] in
            guard let self else { return }
            self.requireLogin { [weak self] in self?.reload() }
        })
    }
    func push(_ controller: UIViewController) {
        if controller is ReportViewController { present(controller, animated: true) }
        else { navigationController?.pushViewController(controller, animated: true) }
    }
    deinit {
        loadTask?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }
}

@MainActor
final class CommunityPostCard: UIView {
    init(row: Row, showsOpen: Bool = true, showsOptions: Bool = true, action: @escaping (String, UIButton) -> Void) {
        super.init(frame: .zero)
        let author = row.object("author")
        let name = author.text("display_name").isEmpty ? "Member" : author.text("display_name")
        var nameConfiguration = UIButton.Configuration.plain()
        nameConfiguration.title = name
        nameConfiguration.baseForegroundColor = Theme.text
        nameConfiguration.contentInsets = .zero
        nameConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var result = incoming; result.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 14, weight: .medium)); return result
        }
        let profile = UIButton(configuration: nameConfiguration)
        profile.contentHorizontalAlignment = .leading
        profile.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        profile.titleLabel?.lineBreakMode = .byTruncatingTail
        profile.addAction(UIAction { [weak profile] _ in guard let profile else { return }; action("profile", profile) }, for: .touchUpInside)
        let avatar = CommunityUI.avatar(author.text("avatar_url"), size: showsOpen ? 42 : 50)
        avatar.isUserInteractionEnabled = true
        avatar.addGestureRecognizer(CommunityTap { action("profile", profile) })
        let date = CommunityUI.label(CommunityUI.relativeDate(row.text("created_at")), size: 13, color: Theme.color(0xA269DE))
        let identity = CommunityUI.stack([profile, date], spacing: 3)
        let more = CommunityUI.icon("exclamationmark.circle.fill", label: "Post options") { }
        more.addAction(UIAction { [weak more] _ in guard let more else { return }; action("more", more) }, for: .touchUpInside)
        var headingViews: [UIView] = [avatar, identity]
        if !showsOpen, author.text("id") != SessionStore.shared.user?.text("id") {
            let follow = CommunityUI.button(author.flag("following") ? "Following" : "Follow", primary: !author.flag("following")) { }
            follow.configuration?.contentInsets = .init(top: 8, leading: 10, bottom: 8, trailing: 10)
            follow.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 12, weight: .medium); return result }
            follow.addAction(UIAction { [weak follow] _ in guard let follow else { return }; action("follow", follow) }, for: .touchUpInside)
            follow.setContentHuggingPriority(.required, for: .horizontal)
            headingViews.append(follow)
        }
        if showsOptions { headingViews.append(more) }
        let heading = CommunityUI.stack(headingViews, axis: .horizontal, spacing: 10)
        heading.alignment = .center
        more.configuration?.image = UIImage(systemName: "exclamationmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
        more.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let body = CommunityUI.stack(spacing: 12)
        if !row.text("body").isEmpty {
            let caption = CommunityUI.label(row.text("body"), size: 13)
            caption.numberOfLines = showsOpen ? 2 : 0
            if showsOpen {
                caption.isUserInteractionEnabled = true
                caption.addGestureRecognizer(CommunityTap { action("open", profile) })
                caption.accessibilityHint = "Opens the full post"
            }
            body.addArrangedSubview(caption)
        }
        let url = row.text("thumbnail_url").isEmpty ? row.text("media_url") : row.text("thumbnail_url")
        if !url.isEmpty {
            let frame = UIView()
            let image = RemoteImageView()
            image.load(url); image.contentMode = .scaleAspectFill; image.clipsToBounds = true
            image.backgroundColor = Theme.lavender.withAlphaComponent(0.25)
            image.layer.cornerRadius = showsOpen ? 10 : 20
            frame.addSubview(image); image.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([image.topAnchor.constraint(equalTo: frame.topAnchor), image.bottomAnchor.constraint(equalTo: frame.bottomAnchor), image.leadingAnchor.constraint(equalTo: frame.leadingAnchor), image.trailingAnchor.constraint(equalTo: frame.trailingAnchor), frame.heightAnchor.constraint(equalTo: frame.widthAnchor, multiplier: showsOpen ? 2.0 / 3.0 : 0.855)])
            frame.isUserInteractionEnabled = true
            frame.addGestureRecognizer(CommunityTap { action("open", profile) })
            frame.accessibilityLabel = row.text("kind") == "video" ? "Watch video" : "Open post photo"
            frame.accessibilityTraits = .button
            if row.text("kind") == "video" {
                let play = UIImageView(image: UIImage(systemName: "play.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 42)))
                play.tintColor = .white; play.layer.shadowOpacity = 0.2
                play.translatesAutoresizingMaskIntoConstraints = false; frame.addSubview(play)
                NSLayoutConstraint.activate([play.centerXAnchor.constraint(equalTo: frame.centerXAnchor), play.centerYAnchor.constraint(equalTo: frame.centerYAnchor)])
            }
            if showsOpen {
                for (symbol, key, ratio) in [("heart.fill", "like", CGFloat(0)), (row.flag("saved") ? "star.fill" : "star", "save", CGFloat(0.58))] {
                    let control = CommunityUI.icon(symbol, label: key == "like" ? "Like photo" : "Save photo", color: key == "like" ? .white : Theme.color(0x5F5A27)) {}
                    control.addAction(UIAction { [weak control] _ in guard let control else { return }; action(key, control) }, for: .touchUpInside)
                    control.translatesAutoresizingMaskIntoConstraints = false; frame.addSubview(control)
                    NSLayoutConstraint.activate([ratio > 0 ? control.centerXAnchor.constraint(equalTo: frame.centerXAnchor, constant: 20) : control.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: -9), control.bottomAnchor.constraint(equalTo: frame.bottomAnchor, constant: 5)])
                }
            }
            body.addArrangedSubview(frame)
        }
        let actions = CommunityUI.stack(axis: .horizontal, spacing: 8)
        for (name, title, symbol) in [
            ("like", "\(Int(row.number("like_count")))", "heart.fill"),
            ("comments", "\(Int(row.number("comment_count")))", "bubble.left"),
            ("save", "", "star.fill")
        ] {
            var configuration = UIButton.Configuration.plain()
            configuration.title = title; configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: name == "comments" ? 14 : 16))
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: name == "comments" ? 14 : 16)
            configuration.imagePadding = 6
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 13); return result }
            configuration.baseForegroundColor = name == "like" ? Theme.color(0xFF565E) : (name == "save" ? Theme.color(0xFFAC00) : Theme.text)
            configuration.contentInsets = .init(top: 10, leading: 0, bottom: 10, trailing: 0)
            let button = UIButton(configuration: configuration)
            button.contentHorizontalAlignment = .leading
            button.widthAnchor.constraint(equalToConstant: name == "save" ? 44 : 80).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.accessibilityLabel = name == "like" ? "\(row.flag("liked") ? "Unlike" : "Like"), \(title) likes" : (name == "save" ? (row.flag("saved") ? "Remove from saved" : "Save post") : (name == "comments" ? "\(title) comments" : "Share"))
            if name == "share", row.text("kind") == "video", row["allow_sharing"] as? Bool == false {
                button.isEnabled = false; button.accessibilityLabel = "Sharing disabled by the author"
            }
            button.addAction(UIAction { [weak button] _ in guard let button else { return }; action(name, button) }, for: .touchUpInside)
            actions.addArrangedSubview(button)
        }
        actions.addArrangedSubview(UIView())
        body.addArrangedSubview(actions)
        let status = row.text("status")
        if !status.isEmpty && status != "published" { body.addArrangedSubview(CommunityUI.label("Status: \(status)", size: 13, color: Theme.muted)) }
        let insetBody = CommunityUI.inset(body, horizontal: 0)
        let divider = UIView(); divider.backgroundColor = UIColor.black.withAlphaComponent(0.12)
        divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        [heading, insetBody, divider].forEach { addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        let leading: CGFloat = showsOpen ? 50 : 0
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: topAnchor), heading.leadingAnchor.constraint(equalTo: leadingAnchor), heading.trailingAnchor.constraint(equalTo: trailingAnchor),
            insetBody.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 10), insetBody.leadingAnchor.constraint(equalTo: leadingAnchor, constant: leading), insetBody.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.topAnchor.constraint(equalTo: insetBody.bottomAnchor, constant: 6), divider.leadingAnchor.constraint(equalTo: insetBody.leadingAnchor), divider.trailingAnchor.constraint(equalTo: trailingAnchor), divider.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
final class CommunityTap: UITapGestureRecognizer, UIGestureRecognizerDelegate {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(invoke))
        delegate = self
        cancelsTouchesInView = false
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var target = touch.view
        while let current = target, current !== view {
            if current is UIControl { return false }
            target = current.superview
        }
        return true
    }
    @objc private func invoke() { handler() }
}

@MainActor
enum CommunityPostActions {
    static func handle(_ action: String, row: Row, source: UIButton, owner: CommunityScreen, refresh: @escaping () -> Void) {
        let id = row.text("id")
        switch action {
        case "profile": owner.push(ProfileViewController(userID: row.object("author").text("id")))
        case "open":
            if row.text("kind") == "video" { owner.push(VideoDetailViewController(videoID: id)) }
            else { owner.push(CommunityPostDetailViewController(postID: id)) }
        case "comments": owner.push(CommentsViewController(postID: id))
        case "follow":
            owner.requireLogin {
                let epoch = SessionStore.shared.generation
                source.isEnabled = false
                Task { @MainActor [weak owner, weak source] in
                    defer { source?.isEnabled = true }
                    do {
                        _ = try await APIClient.shared.call("relations.follow", ["user_id": row.object("author").text("id"), "enabled": !row.object("author").flag("following")])
                        guard epoch == SessionStore.shared.generation else { return }
                        CommunityUI.notify(); refresh()
                    } catch { if epoch == SessionStore.shared.generation { owner?.showError(error) } }
                }
            }
        case "like", "save":
            owner.requireLogin {
                source.isEnabled = false
                let account = SessionStore.shared.user?.text("id")
                let epoch = SessionStore.shared.generation
                Task { @MainActor [weak owner, weak source] in
                    defer { source?.isEnabled = true }
                    guard epoch == SessionStore.shared.generation else { return }
                    do {
                        _ = try await APIClient.shared.call(action == "like" ? "posts.like" : "posts.save", ["id": id, "enabled": !row.flag(action == "like" ? "liked" : "saved")])
                        guard account == SessionStore.shared.user?.text("id") else { return }
                        CommunityUI.notify()
                        refresh()
                    } catch { owner?.showError(error) }
                }
            }
        case "share":
            guard row.text("kind") != "video" || row["allow_sharing"] as? Bool != false else {
                owner.showError(CommunityUI.error("The author has turned off sharing for this video.")); return
            }
            owner.requireLogin { share(id, owner: owner, source: source) }
        case "more":
            let menu = UIAlertController(title: "Post options", message: nil, preferredStyle: .actionSheet)
            if row.text("kind") != "video" || row["allow_sharing"] as? Bool != false {
                menu.addAction(UIAlertAction(title: "Share", style: .default) { _ in owner.requireLogin { share(id, owner: owner, source: source) } })
            }
            menu.addAction(UIAlertAction(title: "Report", style: .default) { _ in owner.requireLogin { owner.push(ReportViewController(targetType: "post", targetID: id)) } })
            if SessionStore.shared.user?.text("id") == row.object("author").text("id") {
                if row.text("kind") == "video" {
                    let allowed = row["allow_sharing"] as? Bool ?? true
                    menu.addAction(UIAlertAction(title: allowed ? "Turn off sharing" : "Allow sharing", style: .default) { _ in
                        let epoch = SessionStore.shared.generation
                        Task { @MainActor [weak owner] in
                            guard let owner, epoch == SessionStore.shared.generation else { return }
                            do {
                                _ = try await APIClient.shared.call("posts.sharing.update", ["id": id, "enabled": !allowed])
                                guard epoch == SessionStore.shared.generation else { return }
                                CommunityUI.notify(); refresh()
                            } catch { if epoch == SessionStore.shared.generation { owner.showError(error) } }
                        }
                    })
                }
                menu.addAction(UIAlertAction(title: "Delete post", style: .destructive) { _ in
                    let confirmation = UIAlertController(title: "Delete this post?", message: "Published video fees are not refunded when you delete a post.", preferredStyle: .alert)
                    confirmation.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                    confirmation.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
                        let epoch = SessionStore.shared.generation
                        Task { @MainActor [weak owner] in
                            guard epoch == SessionStore.shared.generation else { return }
                            do { _ = try await APIClient.shared.call("posts.delete", ["id": id]); CommunityUI.notify(); refresh() }
                            catch { owner?.showError(error) }
                        }
                    })
                    owner.present(confirmation, animated: true)
                })
            }
            menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            CommunityUI.present(menu, from: owner, source: source)
        default: break
        }
    }

    static func share(_ id: String, owner: CommunityScreen, source: UIView) {
        let menu = UIAlertController(title: "Share video", message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "Send to a friend", style: .default) { _ in
            owner.requireLogin { AppCoordinator.shared.shareVideo(id: id, from: owner) }
        })
        for (title, channel) in [("Copy link", "copy"), ("Share…", "system")] {
            menu.addAction(UIAlertAction(title: title, style: .default) { _ in
                let epoch = SessionStore.shared.generation
                Task { @MainActor [weak owner] in
                    guard let owner, epoch == SessionStore.shared.generation else { return }
                    do {
                        let row = try await APIClient.shared.call("posts.shareLink", ["id": id])
                        guard epoch == SessionStore.shared.generation else { return }
                        guard let url = URL(string: row.text("url")), url.scheme?.lowercased() == "https" else { throw CommunityUI.error("A public share link is not configured for this content.") }
                        if channel == "copy" {
                            UIPasteboard.general.url = url
                            _ = try await APIClient.shared.call("posts.share", ["id": id, "channel": channel, "request_id": UUID().uuidString])
                            guard epoch == SessionStore.shared.generation else { return }
                            let alert = UIAlertController(title: "Link copied", message: nil, preferredStyle: .alert)
                            alert.addAction(UIAlertAction(title: "OK", style: .default))
                            owner.present(alert, animated: true)
                        } else {
                            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                            sheet.popoverPresentationController?.sourceView = source
                            sheet.popoverPresentationController?.sourceRect = source.bounds
                            sheet.completionWithItemsHandler = { [weak owner] _, completed, _, error in
                                guard completed, error == nil else { return }
                                Task { @MainActor in
                                    guard epoch == SessionStore.shared.generation else { return }
                                    do { _ = try await APIClient.shared.call("posts.share", ["id": id, "channel": channel, "request_id": UUID().uuidString]) }
                                    catch { owner?.showError(error) }
                                }
                            }
                            owner.present(sheet, animated: true)
                        }
                    } catch { owner.showError(error) }
                }
            })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        CommunityUI.present(menu, from: owner, source: source)
    }
}

@MainActor
final class CommunityImagePicker: NSObject, PHPickerViewControllerDelegate {
    private var completion: ((Data, UIImage) -> Void)?
    private weak var owner: UIViewController?
    private var selectionEpoch = 0
    func present(from owner: UIViewController, completion: @escaping (Data, UIImage) -> Void) {
        self.completion = completion
        self.owner = owner
        selectionEpoch = SessionStore.shared.generation
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        owner.present(picker, animated: true)
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { completion = nil; return }
        guard provider.canLoadObject(ofClass: UIImage.self) else { (owner as? BaseViewController)?.showError(CommunityUI.error("The selected photo could not be read.")); return }
        let epoch = selectionEpoch
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, error in
            Task { @MainActor in
                guard let self, epoch == SessionStore.shared.generation else { return }
                guard let image = object as? UIImage, image.size.width > 0, image.size.height > 0 else {
                    (self.owner as? BaseViewController)?.showError(error ?? CommunityUI.error("The selected photo could not be read."))
                    self.completion = nil
                    return
                }
                let scale = min(1, 1600 / max(image.size.width, image.size.height))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let renderer = UIGraphicsImageRenderer(size: size)
                let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
                guard let data = resized.jpegData(compressionQuality: 0.85) else { return }
                self.completion?(data, resized)
                self.completion = nil
            }
        }
    }
}
