import UIKit
import AVKit

@MainActor
private func commentComposer(field: UITextField, send: UIButton) -> UIView {
    let composer = UIView(); composer.backgroundColor = .black; composer.layer.cornerRadius = 28
    field.borderStyle = .none; field.backgroundColor = .clear; field.textColor = .white
    field.attributedPlaceholder = NSAttributedString(string: "Write a comment…", attributes: [.foregroundColor: UIColor(white: 0.7, alpha: 1)])
    field.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 15))
    field.adjustsFontForContentSizeCategory = true; field.returnKeyType = .send
    send.configuration?.baseBackgroundColor = Theme.paleYellow; send.configuration?.baseForegroundColor = .black
    let gradient = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 64)).image { renderer in
        let colors = [Theme.paleYellow.cgColor, Theme.lavender.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            renderer.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
        }
    }.resizableImage(withCapInsets: .zero, resizingMode: .stretch)
    send.configuration?.background.image = gradient
    send.configuration?.background.cornerRadius = 24
    send.configuration?.contentInsets = .init(top: 11, leading: 18, bottom: 11, trailing: 18)
    send.setContentHuggingPriority(.required, for: .horizontal)
    let row = CommunityUI.stack([field, send], axis: .horizontal, spacing: 8); row.alignment = .center
    composer.addSubview(row); row.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -7), row.topAnchor.constraint(equalTo: composer.topAnchor, constant: 7), row.bottomAnchor.constraint(equalTo: composer.bottomAnchor, constant: -7), composer.heightAnchor.constraint(greaterThanOrEqualToConstant: 58)])
    return composer
}

@MainActor
private func commentRow(_ row: Row, profile: @escaping () -> Void, options: @escaping () -> Void) -> UIView {
    let author = row.object("author")
    let avatar = CommunityUI.avatar(author.text("avatar_url"), size: 36)
    avatar.isUserInteractionEnabled = true; avatar.addGestureRecognizer(CommunityTap(profile))
    let name = CommunityUI.label(author.text("display_name").isEmpty ? "Member" : author.text("display_name"), size: 12, weight: .semibold)
    let caption = CommunityUI.label(row.text("body"), size: 14)
    let text = CommunityUI.stack([name, caption], spacing: 4)
    if row.text("status") == "pending_review" {
        text.addArrangedSubview(CommunityUI.label("Pending review · Visible to you", size: 12, color: Theme.muted))
    }
    let more = CommunityUI.icon("ellipsis", label: "Comment options", action: options)
    let body = CommunityUI.stack([avatar, text, more], axis: .horizontal, spacing: 10); body.alignment = .center
    let card = CommunityUI.inset(body, horizontal: 10, vertical: 10)
    card.backgroundColor = Theme.color(0xE6E6E6); card.layer.cornerRadius = 28
    return card
}

@MainActor
private func presentCommentOptions(_ row: Row, from controller: CommunityScreen, deleted: @escaping () -> Void) {
    controller.requireLogin { [weak controller] in
        guard let controller, UUID(uuidString: row.text("id")) != nil else { return }
        let own = row.object("author").text("id").lowercased() == SessionStore.shared.user?.text("id").lowercased()
        let menu = UIAlertController(title: "Comment", message: nil, preferredStyle: .actionSheet)
        if own {
            menu.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak controller] _ in
                let epoch = SessionStore.shared.generation
                Task { @MainActor [weak controller] in
                    do {
                        _ = try await APIClient.shared.call("comments.delete", ["id": row.text("id")])
                        guard epoch == SessionStore.shared.generation else { return }
                        CommunityUI.notify(); deleted()
                    } catch { if epoch == SessionStore.shared.generation { controller?.showError(error) } }
                }
            })
        } else {
            menu.addAction(UIAlertAction(title: "Report comment", style: .default) { [weak controller] _ in
                controller?.push(ReportViewController(targetType: "comment", targetID: row.text("id")))
            })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        CommunityUI.present(menu, from: controller)
    }
}

@MainActor
private func confirmCommentSubmission(_ row: Row, from controller: UIViewController) {
    guard controller.presentedViewController == nil else { return }
    let title: String
    let message: String
    switch row.text("status") {
    case "pending_review":
        title = "Submitted for review"
        message = "Your comment is saved. It is visible to you and the review team until it is approved."
    case "hidden":
        title = "Comment hidden"
        message = "Your previous submission is currently hidden from the community."
    case "deleted":
        title = "Comment deleted"
        message = "Your previous submission was deleted. You can write a new comment."
    default: return
    }
    let confirmation = UIAlertController(title: title, message: message, preferredStyle: .alert)
    confirmation.addAction(UIAlertAction(title: "OK", style: .default))
    controller.present(confirmation, animated: true)
}

@MainActor
class CommunityPostDetailViewController: CommunityScreen, UITextFieldDelegate {
    var postID: String
    private var sharedOpen: Bool
    private var playerController: AVPlayerViewController?
    private var suggestedVideos: [String] = []
    private var videoIndex = -1
    private var videoCursor: String?
    private var switching = false
    private var switchTask: Task<Void, Never>?
    private var resumeSeconds: Double = 0
    private var loadedPostID: String?
    private var playbackObservation: NSKeyValueObservation?
    private var playbackFailureObserver: NSObjectProtocol?
    private var playbackRefreshAttempts = 0
    private var foregroundObserver: NSObjectProtocol?
    private let field = CommunityUI.field("Write a comment…")
    private var sendButton: UIButton!
    private var sending = false
    private var postIsPublished = false
    private var requestID = UUID().uuidString
    private var requestBody = ""
    private var sendTask: Task<Void, Never>?

    init(postID: String, fromSharedMessage: Bool = false) {
        self.postID = postID; sharedOpen = fromSharedMessage
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "chevron.left.circle"), primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            if self.navigationController?.viewControllers.first === self { self.dismiss(animated: true) }
            else { self.navigationController?.popViewController(animated: true) }
        })
        navigationItem.leftBarButtonItem?.accessibilityLabel = "Back"
        field.delegate = self
        sendButton = CommunityUI.button("SEND") { [weak self] in self?.sendComment() }
        installBottomAccessory(commentComposer(field: field, send: sendButton))
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.sharedOpen, self.viewIfLoaded?.window != nil else { return }
                self.reload()
            }
        }
    }
    override func reload() {
        let generation = beginLoad()
        if loadedPostID == postID, let seconds = playerController?.player?.currentTime().seconds, seconds.isFinite { resumeSeconds = seconds }
        else if loadedPostID != postID { resumeSeconds = 0 }
        stopPlayer(); clearContent(); empty("Loading…")
        postIsPublished = false
        updateComposerAvailability()
        let id = postID
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let action = sharedOpen ? (SessionStore.shared.isSignedIn ? "posts.sharedGet" : "posts.publicShare") : "posts.get"
                let row = try await APIClient.shared.call(action, ["id": id])
                guard accepts(generation), postID == id else { return }
                render(row)
                updateComposerAvailability()
                guard postIsPublished else { return }
                do {
                    let response = try await APIClient.shared.call("comments.list", ["post_id": id])
                    guard accepts(generation), postID == id else { return }
                    appendComments(response.rows("items"), total: row.number("comment_count"))
                } catch {
                    guard accepts(generation) else { return }
                    content.addArrangedSubview(CommunityUI.label("Comments could not refresh.", size: 13, color: Theme.muted))
                    content.addArrangedSubview(CommunityUI.button("Try comments again") { [weak self] in self?.push(CommentsViewController(postID: id)) })
                }
                if row.text("kind") == "video" && suggestedVideos.isEmpty {
                    let response = try? await APIClient.shared.call("feed.list", ["kind": "video", "filter": "popular"])
                    guard accepts(generation) else { return }
                    suggestedVideos = response?.rows("items").map { $0.text("id") } ?? []
                    videoCursor = response?.text("next_cursor"); videoIndex = suggestedVideos.firstIndex(of: id) ?? -1
                }
            } catch { if accepts(generation) { failed(error) } }
        }
    }
    override func invalidateContent() {
        stopPlayer(); switchTask?.cancel(); sendTask?.cancel()
        suggestedVideos = []; videoIndex = -1; resumeSeconds = 0; loadedPostID = nil
        field.text = ""; requestBody = ""; requestID = UUID().uuidString; sending = false
        postIsPublished = false; updateComposerAvailability()
        super.invalidateContent()
    }
    private func render(_ row: Row) {
        clearContent()
        let video = row.text("kind") == "video"
        postIsPublished = row.text("status") == "published"
        title = video ? "Short video" : nil
        let more = CommunityUI.icon("ellipsis.circle", label: "Post options") { }
        more.addAction(UIAction { [weak self, weak more] _ in
            guard let self, let more else { return }
            CommunityPostActions.handle("more", row: row, source: more, owner: self) { [weak self] in self?.reload() }
        }, for: .touchUpInside)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: more)
        if #available(iOS 26.0, *) { navigationItem.rightBarButtonItem?.hidesSharedBackground = true }
        if !postIsPublished { content.addArrangedSubview(unpublishedStatus(row.text("status"))) }
        if video, let url = URL(string: row.text("media_url")), url.scheme?.lowercased() == "https" {
            let controller = AVPlayerViewController()
            let item = AVPlayerItem(url: url); controller.player = AVPlayer(playerItem: item); controller.videoGravity = .resizeAspect
            addChild(controller)
            let container = UIView(); container.backgroundColor = .black; container.layer.cornerRadius = 20; container.clipsToBounds = true
            container.addSubview(controller.view); controller.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([controller.view.topAnchor.constraint(equalTo: container.topAnchor), controller.view.bottomAnchor.constraint(equalTo: container.bottomAnchor), controller.view.leadingAnchor.constraint(equalTo: container.leadingAnchor), controller.view.trailingAnchor.constraint(equalTo: container.trailingAnchor), container.heightAnchor.constraint(equalTo: container.widthAnchor, multiplier: 1.35)])
            controller.didMove(toParent: self); playerController = controller; loadedPostID = postID
            if resumeSeconds > 0 { controller.player?.seek(to: CMTime(seconds: resumeSeconds, preferredTimescale: 600)) }
            playbackObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                guard item.status == .failed else { return }
                Task { @MainActor in guard self?.playerController?.player?.currentItem === item else { return }; self?.recoverPlayback(item.error) }
            }
            playbackFailureObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] notification in
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                Task { @MainActor in guard self?.playerController?.player?.currentItem === item else { return }; self?.recoverPlayback(error) }
            }
            content.addArrangedSubview(container)
            if postIsPublished {
                let up = UISwipeGestureRecognizer(target: self, action: #selector(nextVideo)); up.direction = .up
                let down = UISwipeGestureRecognizer(target: self, action: #selector(previousVideo)); down.direction = .down
                container.addGestureRecognizer(up); container.addGestureRecognizer(down)
                let navigation = CommunityUI.stack([
                    CommunityUI.button("Previous", symbol: "chevron.up") { [weak self] in self?.switchVideo(offset: -1) },
                    CommunityUI.button("Next", symbol: "chevron.down") { [weak self] in self?.switchVideo(offset: 1) }
                ], axis: .horizontal, spacing: 4)
                navigation.distribution = .fillEqually
                for button in navigation.arrangedSubviews.compactMap({ $0 as? UIButton }) { button.configuration?.baseBackgroundColor = Theme.paleYellow; button.configuration?.contentInsets = .init(top: 10, leading: 6, bottom: 10, trailing: 6) }
                content.addArrangedSubview(navigation)
            }
            controller.player?.play()
        } else if video { empty("Video unavailable", detail: "Pull to refresh its secure playback link.") }
        var displayRow = row
        if video { displayRow["media_url"] = ""; displayRow["thumbnail_url"] = "" }
        guard postIsPublished else {
            content.addArrangedSubview(unpublishedPreview(displayRow))
            return
        }
        content.addArrangedSubview(CommunityPostCard(row: displayRow, showsOpen: false, showsOptions: false) { [weak self] action, button in
            guard let self, self.postIsPublished else { return }
            CommunityPostActions.handle(action, row: row, source: button, owner: self) { [weak self] in self?.reload() }
        })
    }
    private func updateComposerAvailability() {
        let enabled = postIsPublished && !sending
        field.isEnabled = enabled; sendButton?.isEnabled = enabled
        let placeholder = postIsPublished ? "Write a comment…" : "Comments available after publication"
        field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor(white: 0.7, alpha: 1)])
        if !enabled { field.resignFirstResponder() }
    }
    private func unpublishedStatus(_ status: String) -> UIView {
        let heading: String
        let detail: String
        switch status {
        case "pending_review":
            heading = "Under review"
            detail = "Your post is waiting for review and is not visible in the community yet."
        case "draft":
            heading = "Processing your post"
            detail = "Your post is still being prepared and has not been published."
        case "rejected":
            heading = "Not approved"
            detail = "This post was not approved for the community."
        case "hidden":
            heading = "Post hidden"
            detail = "This post is currently hidden from the community."
        default:
            heading = "Not published"
            detail = "This post is not currently available in the community."
        }
        let message = CommunityUI.label(detail + " Comments, likes, saves and sharing are unavailable until it is published.", size: 13, color: Theme.muted)
        let refresh = CommunityUI.button("Refresh status", symbol: "arrow.clockwise") { [weak self] in self?.reload() }
        let stack = CommunityUI.stack([CommunityUI.label(heading, size: 18, weight: .semibold), message, refresh], spacing: 10)
        let panel = CommunityUI.inset(stack, horizontal: 14, vertical: 14)
        panel.backgroundColor = Theme.lavender.withAlphaComponent(0.35); panel.layer.cornerRadius = 16
        return panel
    }
    private func unpublishedPreview(_ row: Row) -> UIView {
        let author = row.object("author")
        let name = author.text("display_name").isEmpty ? "Member" : author.text("display_name")
        let identity = CommunityUI.stack([CommunityUI.label(name, size: 16, weight: .semibold), CommunityUI.label(CommunityUI.relativeDate(row.text("created_at")), size: 12, color: Theme.muted)], spacing: 3)
        let heading = CommunityUI.stack([CommunityUI.avatar(author.text("avatar_url"), size: 50), identity], axis: .horizontal, spacing: 10)
        heading.alignment = .center
        let preview = CommunityUI.stack([heading], spacing: 12)
        if !row.text("body").isEmpty { preview.addArrangedSubview(CommunityUI.label(row.text("body"), size: 14)) }
        let url = row.text("thumbnail_url").isEmpty ? row.text("media_url") : row.text("thumbnail_url")
        if !url.isEmpty {
            let image = RemoteImageView(); image.load(url); image.contentMode = .scaleAspectFill; image.clipsToBounds = true; image.layer.cornerRadius = 20
            image.heightAnchor.constraint(equalTo: image.widthAnchor, multiplier: 0.68).isActive = true
            preview.addArrangedSubview(image)
        }
        return preview
    }
    private func appendComments(_ rows: [Row], total: Int) {
        content.addArrangedSubview(CommunityUI.label("Comments", size: 18, weight: .semibold))
        if rows.isEmpty { content.addArrangedSubview(CommunityUI.label("No comments yet. Start the conversation.", size: 14, color: Theme.muted)) }
        for row in rows.prefix(5) {
            content.addArrangedSubview(commentRow(row, profile: { [weak self] in self?.push(ProfileViewController(userID: row.object("author").text("id"))) }, options: { [weak self] in
                guard let self else { return }
                presentCommentOptions(row, from: self) { [weak self] in self?.reload() }
            }))
        }
        if total > 5 { content.addArrangedSubview(CommunityUI.button("View all \(total) comments") { [weak self] in guard let self else { return }; push(CommentsViewController(postID: postID)) }) }
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { sendComment(); return false }
    private func sendComment() {
        guard postIsPublished, !sending else { return }
        let body = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        requireLogin { [weak self] in
            guard let self, self.postIsPublished, !self.sending else { return }
            if requestBody != body { requestBody = body; requestID = UUID().uuidString }
            let epoch = SessionStore.shared.generation; let id = postID; let request = requestID
            sending = true; field.isEnabled = false; sendButton.isEnabled = false; sendButton.configuration?.showsActivityIndicator = true
            sendTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer { if epoch == SessionStore.shared.generation { sending = false; updateComposerAvailability(); sendButton.configuration?.showsActivityIndicator = false } }
                do {
                    let result = try await APIClient.shared.call("comments.create", ["post_id": id, "body": body, "request_id": request])
                    guard epoch == SessionStore.shared.generation, postID == id else { return }
                    guard UUID(uuidString: result.text("id")) != nil,
                          UUID(uuidString: result.text("post_id")) == UUID(uuidString: id),
                          ["pending_review", "published", "hidden", "deleted"].contains(result.text("status")) else {
                        throw CommunityUI.error("Your comment's review status was not confirmed. Retry to check the same submission.")
                    }
                    field.text = ""; requestBody = ""; requestID = UUID().uuidString
                    field.resignFirstResponder(); CommunityUI.notify(); reload()
                    confirmCommentSubmission(result, from: self)
                } catch { if epoch == SessionStore.shared.generation { showError(error) } }
            }
        }
    }
    @objc private func nextVideo() { switchVideo(offset: 1) }
    @objc private func previousVideo() { switchVideo(offset: -1) }
    private func switchVideo(offset: Int) {
        guard postIsPublished, !switching else { return }
        switching = true
        let epoch = SessionStore.shared.generation
        switchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { switching = false }
            var target = videoIndex + offset
            if target >= suggestedVideos.count, let cursor = videoCursor, !cursor.isEmpty {
                do {
                    let response = try await APIClient.shared.call("feed.list", ["kind": "video", "filter": "popular", "cursor": cursor])
                    guard epoch == SessionStore.shared.generation, !Task.isCancelled else { return }
                    suggestedVideos.append(contentsOf: response.rows("items").map { $0.text("id") }); videoCursor = response.text("next_cursor")
                } catch { if epoch == SessionStore.shared.generation { showError(error) }; return }
            }
            if videoIndex == -1 && offset == 1 { target = 0 }
            guard epoch == SessionStore.shared.generation, !Task.isCancelled, suggestedVideos.indices.contains(target) else { return }
            videoIndex = target; postID = suggestedVideos[target]; sharedOpen = false; playbackRefreshAttempts = 0
            field.text = ""; requestBody = ""; requestID = UUID().uuidString
            scrollView.setContentOffset(.zero, animated: false); reload()
        }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); playerController?.player?.pause() }
    private func stopPlayer() {
        playbackObservation = nil
        if let playbackFailureObserver { NotificationCenter.default.removeObserver(playbackFailureObserver) }; playbackFailureObserver = nil
        playerController?.player?.pause(); playerController?.player?.replaceCurrentItem(with: nil)
        playerController?.willMove(toParent: nil); playerController?.view.removeFromSuperview(); playerController?.removeFromParent(); playerController = nil
    }
    private func recoverPlayback(_ error: Error?) {
        guard viewIfLoaded?.window != nil else { return }
        if playbackRefreshAttempts == 0 { playbackRefreshAttempts = 1; reload() }
        else {
            content.addArrangedSubview(CommunityUI.button("Reload playback", symbol: "arrow.clockwise", primary: true) { [weak self] in self?.playbackRefreshAttempts = 0; self?.reload() })
            showError(error ?? CommunityUI.error("This video could not be played. Reload to request a fresh playback link."))
        }
    }
    deinit {
        switchTask?.cancel(); sendTask?.cancel()
        if let playbackFailureObserver { NotificationCenter.default.removeObserver(playbackFailureObserver) }
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
    }
}

@MainActor
final class VideoDetailViewController: CommunityPostDetailViewController {
    init(videoID: String) { super.init(postID: videoID) }
    override init(postID: String, fromSharedMessage: Bool = false) { super.init(postID: postID, fromSharedMessage: fromSharedMessage) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
final class CommentsViewController: CommunityScreen, UITextFieldDelegate {
    private let postID: String
    private let field = CommunityUI.field("Write a comment…")
    private var sendButton: UIButton!
    private var rows: [Row] = []
    private var nextCursor: String?
    private var requestID = UUID().uuidString
    private var requestBody = ""
    private var sending = false
    private var sendTask: Task<Void, Never>?
    init(postID: String) { self.postID = postID; super.init(nibName: nil, bundle: nil); title = "Comments"; hidesBottomBarWhenPushed = true }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); field.delegate = self
        sendButton = CommunityUI.button("SEND") { [weak self] in self?.send() }
        installBottomAccessory(commentComposer(field: field, send: sendButton))
    }
    override func invalidateContent() {
        super.invalidateContent(); sendTask?.cancel(); rows = []; field.text = ""; requestID = UUID().uuidString; requestBody = ""; sending = false
        field.isEnabled = true; sendButton?.isEnabled = true; sendButton?.configuration?.showsActivityIndicator = false
    }
    override func reload() { load(append: false) }
    private func load(append: Bool) {
        let generation = beginLoad(); var payload: Row = ["post_id": postID]
        if append, let nextCursor { payload["cursor"] = nextCursor }
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let response = try await APIClient.shared.call("comments.list", payload)
                guard accepts(generation) else { return }
                rows = append ? rows + response.rows("items") : response.rows("items")
                nextCursor = response.text("next_cursor").isEmpty ? nil : response.text("next_cursor"); render()
            } catch { if accepts(generation) { failed(error) } }
        }
    }
    private func render() {
        clearContent()
        if rows.isEmpty { empty("No content", detail: "Share a kind thought or ask a question.") }
        for row in rows {
            content.addArrangedSubview(commentRow(row, profile: { [weak self] in self?.push(ProfileViewController(userID: row.object("author").text("id"))) }, options: { [weak self] in
                guard let self else { return }
                presentCommentOptions(row, from: self) { [weak self] in self?.reload() }
            }))
        }
        if nextCursor != nil { content.addArrangedSubview(CommunityUI.button("Load more") { [weak self] in self?.load(append: true) }) }
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { send(); return false }
    private func send() {
        guard !sending else { return }
        let body = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines); guard !body.isEmpty else { return }
        requireLogin { [weak self] in
            guard let self else { return }
            if requestBody != body { requestID = UUID().uuidString; requestBody = body }
            sending = true; field.isEnabled = false; sendButton.isEnabled = false; sendButton.configuration?.showsActivityIndicator = true
            let epoch = SessionStore.shared.generation; let request = requestID
            sendTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer { if epoch == SessionStore.shared.generation { sending = false; field.isEnabled = true; sendButton.isEnabled = true; sendButton.configuration?.showsActivityIndicator = false } }
                do {
                    let result = try await APIClient.shared.call("comments.create", ["post_id": postID, "body": body, "request_id": request])
                    guard epoch == SessionStore.shared.generation else { return }
                    guard UUID(uuidString: result.text("id")) != nil,
                          UUID(uuidString: result.text("post_id")) == UUID(uuidString: postID),
                          ["pending_review", "published", "hidden", "deleted"].contains(result.text("status")) else {
                        throw CommunityUI.error("Your comment's review status was not confirmed. Retry to check the same submission.")
                    }
                    field.text = ""; requestBody = ""; requestID = UUID().uuidString; field.resignFirstResponder(); CommunityUI.notify(); reload()
                    confirmCommentSubmission(result, from: self)
                } catch { if epoch == SessionStore.shared.generation { showError(error) } }
            }
        }
    }
    deinit { sendTask?.cancel() }
}

@MainActor
final class ReportViewController: BaseViewController {
    private let targetType: String
    private let targetID: String
    private let details = UITextView()
    private var detailsGroup: UIStackView?
    private let reasons = [("Pornographic content", "abuse"), ("Language violence", "abuse"), ("Religious discrimination", "abuse"), ("Content error", "other"), ("Gender discrimination", "abuse")]
    private var selected = 0
    private var reasonButtons: [UIButton] = []
    private var submitButton: UIButton!
    private var closeButton: UIButton!
    private var submitting = false
    private var task: Task<Void, Never>?
    private var sessionObserver: NSObjectProtocol?
    init(targetType: String, targetID: String, details: String = "") {
        self.targetType = targetType; self.targetID = targetID
        super.init(nibName: nil, bundle: nil)
        self.details.text = details
        modalPresentationStyle = .overFullScreen; modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        closeButton = UIButton(type: .custom)
        closeButton.accessibilityLabel = "Close report"
        closeButton.addAction(UIAction { [weak self] _ in self?.closeReport() }, for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(closeButton)
        NSLayoutConstraint.activate([closeButton.topAnchor.constraint(equalTo: view.topAnchor), closeButton.bottomAnchor.constraint(equalTo: view.bottomAnchor), closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor), closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        let panel = ReportPanelView(); panel.layer.cornerRadius = 22; panel.clipsToBounds = true
        let stack = CommunityUI.stack(spacing: 8)
        let heading = CommunityUI.label("Report Type", size: 18, weight: .semibold); heading.textAlignment = .center
        stack.addArrangedSubview(heading); stack.setCustomSpacing(14, after: heading)
        for (index, reason) in reasons.enumerated() {
            let button = CommunityUI.button(reason.0) { [weak self] in
                guard let self else { return }; selected = index; confirmReason()
            }
            button.heightAnchor.constraint(equalToConstant: 40).isActive = true
            button.configuration?.cornerStyle = .fixed
            button.configuration?.background.cornerRadius = 10
            button.configuration?.contentInsets = .init(top: 4, leading: 6, bottom: 4, trailing: 6)
            button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 16, weight: .regular); return result }
            stack.addArrangedSubview(button); reasonButtons.append(button)
        }
        // The reference presents only categories. The real confirmation and
        // optional details appear after selection, before any backend write.
        submitButton = CommunityUI.button("Submit report", primary: true) { [weak self] in self?.submit() }
        let inner = CommunityUI.inset(stack, horizontal: 23, vertical: 12); panel.addSubview(inner); inner.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([inner.topAnchor.constraint(equalTo: panel.topAnchor), inner.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12), inner.leadingAnchor.constraint(equalTo: panel.leadingAnchor), inner.trailingAnchor.constraint(equalTo: panel.trailingAnchor)])
        panel.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(panel)
        let width = panel.widthAnchor.constraint(equalToConstant: 300); width.priority = .defaultHigh
        NSLayoutConstraint.activate([panel.centerXAnchor.constraint(equalTo: view.centerXAnchor), panel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 52), width, panel.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -48)])
        updateReasons(); view.accessibilityViewIsModal = true
        let account = SessionStore.shared.user?.text("id")
        sessionObserver = NotificationCenter.default.addObserver(forName: .sessionChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in guard account != SessionStore.shared.user?.text("id") else { return }; self?.task?.cancel(); self?.dismiss(animated: false) }
        }
    }
    private func updateReasons() {
        for button in reasonButtons {
            button.configuration?.baseBackgroundColor = Theme.color(0xA3A895)
            button.configuration?.baseForegroundColor = .white
        }
    }
    private func closeReport() {
        if let navigation = navigationController, navigation.viewControllers.first !== self {
            navigation.popViewController(animated: true)
        } else { dismiss(animated: true) }
    }
    private func confirmReason() {
        guard !submitting else { return }
        let confirmation = UIAlertController(title: reasons[selected].0, message: "Add details for the review team (optional).", preferredStyle: .alert)
        confirmation.addTextField { [weak self] field in field.placeholder = "Additional details"; field.text = self?.details.text; field.autocapitalizationType = .sentences }
        confirmation.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        confirmation.addAction(UIAlertAction(title: "Submit report", style: .default) { [weak self, weak confirmation] _ in
            self?.details.text = confirmation?.textFields?.first?.text ?? ""; self?.submit()
        })
        present(confirmation, animated: true)
    }
    private func submit() {
        guard !submitting else { return }
        requireLogin { [weak self] in
            guard let self else { return }
            submitting = true; view.endEditing(true)
            reasonButtons.forEach { $0.isEnabled = false }; submitButton.isEnabled = false; closeButton.isEnabled = false; submitButton.configuration?.showsActivityIndicator = true
            let epoch = SessionStore.shared.generation; let reason = reasons[selected]
            let detail = "Category: \(reason.0)\n\(details.text ?? "")"
            task = Task { @MainActor [weak self] in
                guard let self else { return }
                defer { submitting = false; reasonButtons.forEach { $0.isEnabled = true }; submitButton.isEnabled = true; closeButton.isEnabled = true; submitButton.configuration?.showsActivityIndicator = false }
                do {
                    _ = try await APIClient.shared.call("reports.create", ["target_type": targetType, "target_id": targetID, "reason": reason.1, "details": detail])
                    guard epoch == SessionStore.shared.generation else { return }
                    let confirmation = UIAlertController(title: "Report received", message: "Your report has been saved for review.", preferredStyle: .alert)
                    confirmation.addAction(UIAlertAction(title: "Done", style: .default) { [weak self] _ in self?.closeReport() }); present(confirmation, animated: true)
                } catch { if epoch == SessionStore.shared.generation { showError(error) } }
            }
        }
    }
    deinit { task?.cancel(); if let sessionObserver { NotificationCenter.default.removeObserver(sessionObserver) } }
}

/// The gradient is the view's backing layer so UIKit always sizes it with the
/// actual panel, including its first modal layout and expanded details.
@MainActor
final class ReportPanelView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    init() {
        super.init(frame: .zero)
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [Theme.color(0xF4FDCB).cgColor, UIColor.white.cgColor]
        gradient.locations = [0, 1]
        gradient.startPoint = .zero; gradient.endPoint = CGPoint(x: 0.5, y: 1)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
