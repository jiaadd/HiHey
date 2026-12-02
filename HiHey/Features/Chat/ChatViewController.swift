import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import AVKit

@MainActor
final class ChatViewController: BaseViewController, UITableViewDataSource, UITableViewDelegate, PHPickerViewControllerDelegate, AVAudioRecorderDelegate, UITextViewDelegate {
    private var conversation: Row
    private let accountID: String?
    private var messages: [Row] = []
    private let table = UITableView(frame: .zero, style: .plain)
    private let banner = UIStackView()
    private let input = UITextView()
    private let inputPlaceholder = UI.label("Say Hi~", size: 15)
    private let send = UIButton(type: .system)
    private let attachments = UIButton(type: .system)
    private let voiceMessage = UIButton(type: .system)
    private let composerVideo = UIButton(type: .system)
    private let older = UIButton(type: .system)
    private let status = UI.label("Connecting…", size: 12)
    private let peerAvatar = RemoteImageView()
    private let peerTitle = UI.label("Chat", size: 18, weight: .semibold)
    private let peerSubtitle = UI.label("", size: 11)
    private var displayedAvatarID: String?
    private var hasEarlierMessages = false
    private var remarkSaving = false
    private var blockingMember = false
    private var voiceButton: UIButton!
    private var videoButton: UIButton!
    private let profileHeader = UIStackView()
    private var refreshTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private var refreshVisible = false
    private var loading = false
    private var sending = false
    private var mediaBusy = false
    private var fetchedThroughID: String?
    private var pendingText: (String, String)?
    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private let realtime = RealtimeMonitor()
    private var audioPlayer: AVPlayer?

    init(conversation: Row) { self.conversation = conversation; accountID = SessionStore.shared.user?.text("id"); super.init(nibName: nil, bundle: nil); hidesBottomBarWhenPushed = true }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        let wash = PrototypeBackgroundView(frame: .zero); wash.translatesAutoresizingMaskIntoConstraints = false; view.insertSubview(wash, at: 0)
        NSLayoutConstraint.activate([wash.topAnchor.constraint(equalTo: view.topAnchor), wash.bottomAnchor.constraint(equalTo: view.bottomAnchor), wash.leadingAnchor.constraint(equalTo: view.leadingAnchor), wash.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        configureHeader()
        banner.axis = .vertical; banner.spacing = 8
        banner.isHidden = true
        banner.setContentHuggingPriority(.required, for: .vertical)
        input.font = .systemFont(ofSize: 15)
        input.delegate = self
        input.backgroundColor = .clear
        input.textColor = Theme.text
        input.textContainerInset = .init(top: 11, left: 10, bottom: 9, right: 4)
        input.accessibilityLabel = "Message"
        input.heightAnchor.constraint(equalToConstant: 44).isActive = true
        send.setImage(UIImage(systemName: "paperplane.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        send.tintColor = Theme.text
        send.accessibilityLabel = "Send message"
        send.addTarget(self, action: #selector(sendText), for: .touchUpInside)
        send.widthAnchor.constraint(equalToConstant: 36).isActive = true
        attachments.setImage(UIImage(systemName: "photo.fill"), for: .normal)
        attachments.accessibilityLabel = "Attach media"
        attachments.addTarget(self, action: #selector(attach), for: .touchUpInside)
        voiceMessage.setImage(UIImage(systemName: "mic.fill"), for: .normal); voiceMessage.accessibilityLabel = "Record voice message"
        voiceMessage.addTarget(self, action: #selector(recordVoiceMessage), for: .touchUpInside)
        composerVideo.setImage(UIImage(systemName: "video.fill"), for: .normal); composerVideo.accessibilityLabel = "Video call"
        composerVideo.addTarget(self, action: #selector(videoPreview), for: .touchUpInside)
        for button in [voiceMessage, attachments, composerVideo] {
            button.tintColor = Theme.text; button.backgroundColor = UIColor(patternImage: Self.composerGradient()); button.layer.cornerRadius = 22
            NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 44), button.heightAnchor.constraint(equalToConstant: 44)])
        }
        let inputPill = UIStackView(arrangedSubviews: [input, send]); inputPill.alignment = .center; inputPill.backgroundColor = .white; inputPill.layer.cornerRadius = 22
        inputPlaceholder.textColor = Theme.text; inputPlaceholder.isUserInteractionEnabled = false
        inputPlaceholder.translatesAutoresizingMaskIntoConstraints = false; input.addSubview(inputPlaceholder)
        NSLayoutConstraint.activate([inputPlaceholder.leadingAnchor.constraint(equalTo: input.leadingAnchor, constant: 17), inputPlaceholder.centerYAnchor.constraint(equalTo: input.centerYAnchor)])
        let composer = UIStackView(arrangedSubviews: [voiceMessage, inputPill, composerVideo, attachments])
        composer.spacing = 8; composer.alignment = .center
        let composerBackground = UIView(); composerBackground.backgroundColor = .black; composerBackground.layer.cornerRadius = 14; composerBackground.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        composerBackground.translatesAutoresizingMaskIntoConstraints = false; composer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(composerBackground); composerBackground.addSubview(composer)
        let bottomFill = UIView(); bottomFill.backgroundColor = .black; bottomFill.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(bottomFill)
        NSLayoutConstraint.activate([composerBackground.leadingAnchor.constraint(equalTo: view.leadingAnchor), composerBackground.trailingAnchor.constraint(equalTo: view.trailingAnchor), composerBackground.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor), composer.topAnchor.constraint(equalTo: composerBackground.topAnchor, constant: 10), composer.bottomAnchor.constraint(equalTo: composerBackground.bottomAnchor, constant: -10), composer.leadingAnchor.constraint(equalTo: composerBackground.leadingAnchor, constant: 12), composer.trailingAnchor.constraint(equalTo: composerBackground.trailingAnchor, constant: -12), bottomFill.topAnchor.constraint(equalTo: composerBackground.bottomAnchor), bottomFill.leadingAnchor.constraint(equalTo: view.leadingAnchor), bottomFill.trailingAnchor.constraint(equalTo: view.trailingAnchor), bottomFill.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        older.setTitle("Load earlier messages", for: .normal)
        older.isHidden = true
        older.addTarget(self, action: #selector(loadOlder), for: .touchUpInside)
        table.dataSource = self; table.delegate = self
        table.separatorStyle = .none
        table.backgroundColor = .clear
        table.keyboardDismissMode = .interactive
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 70
        table.setContentHuggingPriority(UILayoutPriority(1), for: .vertical)
        status.textAlignment = .center; status.textColor = Theme.muted
        let stack = UI.stack(in: view, spacing: 10, horizontal: 20, top: 0)
        stack.addArrangedSubview(profileHeader)
        let divider = UIView(); divider.backgroundColor = UIColor.black.withAlphaComponent(0.3); divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        stack.addArrangedSubview(divider)
        stack.addArrangedSubview(banner)
        stack.addArrangedSubview(status)
        stack.addArrangedSubview(older)
        stack.addArrangedSubview(table)
        stack.bottomAnchor.constraint(equalTo: composerBackground.topAnchor).isActive = true
        NotificationCenter.default.addObserver(self, selector: #selector(accountChanged), name: .sessionChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .messagesChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .contentChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    private static func composerGradient() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 44, height: 44)).image { renderer in
            let colors = [Theme.paleYellow.cgColor, Theme.lavender.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                renderer.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 44), options: [])
            }
        }
    }
    func textViewDidChange(_ textView: UITextView) { inputPlaceholder.isHidden = !textView.text.isEmpty }
    @objc private func recordVoiceMessage() {
        guard conversation.text("state") == "accepted", !sending, !mediaBusy, !blockingMember else { return }
        if recorder == nil { startRecording() } else { finishRecording() }
    }
    private var peerName: String {
        let remark = conversation.text("remark")
        let name = conversation.object("peer").text("display_name")
        return !remark.isEmpty ? remark : !name.isEmpty ? name : "Community member"
    }
    private func configureHeader() {
        peerAvatar.contentMode = .scaleAspectFill
        peerAvatar.clipsToBounds = true
        peerAvatar.layer.cornerRadius = 26
        peerAvatar.layer.borderWidth = 1
        peerAvatar.layer.borderColor = UIColor.white.cgColor
        peerAvatar.backgroundColor = Theme.purple.withAlphaComponent(0.1)
        peerAvatar.widthAnchor.constraint(equalToConstant: 52).isActive = true
        peerAvatar.heightAnchor.constraint(equalToConstant: 52).isActive = true
        peerTitle.numberOfLines = 1
        peerSubtitle.numberOfLines = 1
        peerSubtitle.textColor = Theme.muted
        let names = UIStackView(arrangedSubviews: [peerTitle, peerSubtitle])
        names.axis = .vertical; names.spacing = 2
        let header = UIStackView(arrangedSubviews: [peerAvatar, names])
        header.spacing = 8; header.alignment = .center
        header.isUserInteractionEnabled = true
        header.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openPeerProfile)))
        header.accessibilityHint = "Opens this member's profile"
        let back = headerButton("chevron.left.circle", label: "Back", action: #selector(closeChat))
        back.setImage(UIImage(named: "NavigationBack"), for: .normal)
        var profileStyle = UIButton.Configuration.filled(); profileStyle.title = "Profile"
        profileStyle.baseBackgroundColor = Theme.color(0x80846F); profileStyle.baseForegroundColor = .white
        profileStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 14); return result }
        profileStyle.cornerStyle = .capsule; profileStyle.contentInsets = .init(top: 6, leading: 16, bottom: 6, trailing: 16)
        let profile = UIButton(configuration: profileStyle); profile.addTarget(self, action: #selector(openPeerProfile), for: .touchUpInside)
        let more = headerButton("ellipsis", label: "Conversation options", action: #selector(options))
        voiceButton = headerButton("phone", label: "Voice call", action: #selector(voicePreview))
        videoButton = headerButton("video", label: "Video call", action: #selector(videoPreview))
        let identity = UIStackView(arrangedSubviews: [back, header, UIView(), profile]); identity.spacing = 10; identity.alignment = .center
        // The original one-row header stays intact. Long-press Profile opens the
        // added conversation features; a normal tap still opens the profile.
        profile.menu = UIMenu(children: [
            UIAction(title: "Voice call", image: UIImage(systemName: "phone")) { [weak self] _ in self?.voicePreview() },
            UIAction(title: "Video call", image: UIImage(systemName: "video")) { [weak self] _ in self?.videoPreview() },
            UIAction(title: "Edit private nickname", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.editRemark() },
            UIAction(title: "Block member", image: UIImage(systemName: "hand.raised"), attributes: .destructive) { [weak self] _ in self?.confirmBlockMember() }
        ])
        profile.accessibilityHint = "Tap to view profile. Touch and hold for calls, private nickname and block."
        profileHeader.axis = .vertical; profileHeader.spacing = 0
        profileHeader.addArrangedSubview(identity)
        profileHeader.heightAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true
        more.isHidden = true
        updateHeader()
    }
    private func headerButton(_ symbol: String, label: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system); button.tintColor = .black
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 24)), for: .normal)
        button.accessibilityLabel = label; button.addTarget(self, action: action, for: .touchUpInside)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 36), button.heightAnchor.constraint(equalToConstant: 36)])
        return button
    }
    @objc private func closeChat() { navigationController?.popViewController(animated: true) }
    private func updateHeader() {
        title = peerName
        peerTitle.text = peerName
        let peer = conversation.object("peer")
        peerSubtitle.text = peer.text("display_name")
        peerSubtitle.isHidden = conversation.text("remark").isEmpty
        let avatarID = peer.text("avatar_media_id")
        if displayedAvatarID != avatarID || peerAvatar.needsImageRetry {
            displayedAvatarID = avatarID
            peerAvatar.load(peer.text("avatar_url"))
        }
        let available = conversation.text("state") == "accepted" && !peer.text("id").isEmpty
        voiceButton?.isEnabled = available; videoButton?.isEnabled = available
    }
    @objc private func openPeerProfile() {
        let id = conversation.object("peer").text("id")
        guard !id.isEmpty else { return }
        navigationController?.pushViewController(ProfileViewController(userID: id), animated: true)
    }
    @objc private func voicePreview() { openCallPreview(video: false) }
    @objc private func videoPreview() { openCallPreview(video: true) }
    private func openCallPreview(video: Bool) {
        guard conversation.text("state") == "accepted", accountID == SessionStore.shared.user?.text("id"), presentedViewController == nil else { return }
        let screen = CallPreviewViewController(video: video, peer: conversation.object("peer"), name: peerName)
        screen.modalPresentationStyle = .fullScreen
        present(screen, animated: true)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        invalidateRefresh()
        refreshVisible = true
        reload()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.fetch()
            }
        }
        Task { [weak self] in
            guard let self else { return }
            await realtime.start(conversationID: conversation.text("id")) { [weak self] in self?.reload() }
        }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        refreshVisible = false
        invalidateRefresh()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        realtime.stop(); audioPlayer?.pause(); audioPlayer = nil
        cancelRecording()
    }
    @objc private func accountChanged() {
        guard accountID != SessionStore.shared.user?.text("id") else { return }
        refreshVisible = false
        invalidateRefresh()
        messages = []; fetchedThroughID = nil; input.text = ""; inputPlaceholder.isHidden = false; pendingText = nil
        table.reloadData(); realtime.stop(); cancelRecording()
        navigationController?.popToRootViewController(animated: false)
    }
    private func invalidateRefresh() {
        refreshGeneration += 1
        refreshTask?.cancel(); refreshTask = nil
        loading = false
    }
    private func acceptsRefresh(_ generation: Int, sessionEpoch: Int) -> Bool {
        generation == refreshGeneration && sessionEpoch == SessionStore.shared.generation && refreshVisible &&
        viewIfLoaded?.window != nil && navigationController?.topViewController === self &&
        UIApplication.shared.applicationState == .active && SessionStore.shared.isSignedIn &&
        accountID == SessionStore.shared.user?.text("id")
    }
    @objc private func reload() { Task { await fetch() } }
    @objc private func loadOlder() { Task { await fetch(olderPage: true) } }
    private func fetch(olderPage: Bool = false) async {
        let generation = refreshGeneration, sessionEpoch = SessionStore.shared.generation
        guard !Task.isCancelled, !loading, acceptsRefresh(generation, sessionEpoch: sessionEpoch) else { return }
        loading = true
        defer { if generation == refreshGeneration { loading = false } }
        do {
            let updated = try await APIClient.shared.call("conversations.get", ["id": conversation.text("id")])
            guard !Task.isCancelled, acceptsRefresh(generation, sessionEpoch: sessionEpoch) else { return }
            let peerChanged = updated.object("peer").text("display_name") != conversation.object("peer").text("display_name") || updated.object("peer").text("avatar_media_id") != conversation.object("peer").text("avatar_media_id") || updated.text("remark") != conversation.text("remark")
            let readChanged = updated.text("peer_last_read_id") != conversation.text("peer_last_read_id")
            conversation = updated
            updateRequestBanner()
            let initialPage = !olderPage && fetchedThroughID == nil
            var payload: Row = ["conversation_id": conversation.text("id"), "limit": 50]
            if olderPage, let first = messages.first { payload["before_id"] = first.text("id") }
            else if let fetchedThroughID { payload["after_id"] = fetchedThroughID }
            let result = try await APIClient.shared.call("messages.list", payload)
            guard !Task.isCancelled, acceptsRefresh(generation, sessionEpoch: sessionEpoch) else { return }
            var incoming = result.rows("items")
            if !olderPage, fetchedThroughID != nil {
                var page = result
                while page.flag("has_more"), let last = incoming.last {
                    payload["after_id"] = last.text("id")
                    page = try await APIClient.shared.call("messages.list", payload)
                    guard !Task.isCancelled, acceptsRefresh(generation, sessionEpoch: sessionEpoch) else { return }
                    let additions = page.rows("items")
                    guard !additions.isEmpty else { break }
                    incoming += additions
                }
            }
            let visibleSharedIDs = Set((table.indexPathsForVisibleRows ?? []).compactMap { index -> String? in
                guard index.row < messages.count, messages[index.row].text("kind") == "video_share" else { return nil }
                return messages[index.row].text("id")
            })
            var sharedAvailabilityChanged = false
            for id in visibleSharedIDs {
                let fresh = try await APIClient.shared.call("messages.get", ["id": id, "conversation_id": conversation.text("id")])
                guard !Task.isCancelled, acceptsRefresh(generation, sessionEpoch: sessionEpoch) else { return }
                if let index = messages.firstIndex(where: { $0.text("id") == id }) {
                    sharedAvailabilityChanged = sharedAvailabilityChanged || messages[index].flag("share_available") != fresh.flag("share_available")
                    messages[index] = fresh
                }
            }
            let wasNearBottom = table.contentOffset.y + table.bounds.height >= table.contentSize.height - 120
            let known = Set(messages.map { $0.text("id") })
            let additions = incoming.filter { !known.contains($0.text("id")) }
            messages = (messages + additions).sorted { (UInt64($0.text("id")) ?? 0) < (UInt64($1.text("id")) ?? 0) }
            if !olderPage, let last = incoming.last { fetchedThroughID = last.text("id") }
            if initialPage || olderPage { hasEarlierMessages = result.flag("has_more") }
            older.isHidden = messages.isEmpty || !hasEarlierMessages
            if !additions.isEmpty || messages.isEmpty || peerChanged || readChanged || sharedAvailabilityChanged {
                table.reloadData()
                if !olderPage && (wasNearBottom || messages.count == additions.count) { scrollToBottom() }
            }
            status.text = ""; status.isHidden = true
            table.backgroundView = messages.isEmpty ? chatEmptyView() : nil
            if let last = messages.last, conversation.text("state") == "accepted", viewIfLoaded?.window != nil,
               navigationController?.topViewController === self, presentedViewController == nil,
               UIApplication.shared.applicationState == .active {
                _ = try await APIClient.shared.call("messages.read", ["conversation_id": conversation.text("id"), "message_id": last.text("id")])
            }
        } catch {
            let requestError = error as NSError
            guard !Task.isCancelled, !(error is CancellationError),
                  !(requestError.domain == NSURLErrorDomain && requestError.code == NSURLErrorCancelled),
                  acceptsRefresh(generation, sessionEpoch: sessionEpoch) else { return }
            status.isHidden = false
            status.text = error.localizedDescription + " Pull back and reopen to retry."
        }
    }
    private func updateRequestBanner() {
        banner.arrangedSubviews.forEach { banner.removeArrangedSubview($0); $0.removeFromSuperview() }
        let state = conversation.text("state")
        let mine = conversation.text("initiator_id") == SessionStore.shared.user?.text("id")
        let accepted = state == "accepted"
        input.isEditable = accepted || (state == "pending" && mine)
        send.isEnabled = input.isEditable && !sending && !mediaBusy && recorder == nil && !blockingMember
        attachments.isEnabled = accepted && !sending && !mediaBusy && !blockingMember
        voiceMessage.isEnabled = accepted && !sending && !mediaBusy && !blockingMember
        composerVideo.isEnabled = accepted && !blockingMember
        voiceMessage.setImage(UIImage(systemName: recorder == nil ? "mic.fill" : "stop.fill"), for: .normal)
        voiceMessage.accessibilityLabel = recorder == nil ? "Record voice message" : "Send voice message"
        if state == "pending" {
            banner.addArrangedSubview(UI.label(mine ? "Send one introduction. You can chat after they accept." : "This person wants to connect. Accept to start chatting.", size: 13))
            if !mine {
                let choices = UIStackView(arrangedSubviews: [UI.button("Accept") { [weak self] in self?.respond(true) }, UI.button("Decline") { [weak self] in self?.respond(false) }])
                choices.spacing = 10; choices.distribution = .fillEqually
                banner.addArrangedSubview(choices)
            }
        } else if !accepted { banner.addArrangedSubview(UI.label("This conversation is unavailable.", size: 13)) }
        banner.isHidden = banner.arrangedSubviews.isEmpty
        updateHeader()
    }
    private func chatEmptyView() -> UIView {
        let image = UIImageView(image: UIImage(systemName: "bubble.left.and.bubble.right"))
        image.tintColor = Theme.purple.withAlphaComponent(0.65)
        image.contentMode = .scaleAspectFit
        image.heightAnchor.constraint(equalToConstant: 52).isActive = true
        let heading = UI.label("A little hello goes a long way", size: 19, weight: .semibold)
        let detail = UI.label("Start your conversation with \(peerName).", size: 14)
        heading.textAlignment = .center; detail.textAlignment = .center; detail.textColor = Theme.muted
        let contents = UIStackView(arrangedSubviews: [image, heading, detail])
        contents.axis = .vertical; contents.spacing = 12; contents.translatesAutoresizingMaskIntoConstraints = false
        let background = UIView(); background.addSubview(contents)
        NSLayoutConstraint.activate([contents.centerYAnchor.constraint(equalTo: background.centerYAnchor), contents.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 20), contents.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -20)])
        return background
    }
    private func respond(_ accept: Bool) {
        Task {
            do {
                conversation = try await APIClient.shared.call("conversations.respond", ["id": conversation.text("id"), "accept": accept])
                updateRequestBanner()
                NotificationCenter.default.post(name: .messagesChanged, object: nil)
                await fetch()
            } catch { showError(error) }
        }
    }
    @objc private func sendText() {
        let text = input.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 4000, !sending, !mediaBusy, recorder == nil else { return }
        let clientID = pendingText?.1 == text ? pendingText!.0 : UUID().uuidString
        pendingText = (clientID, text)
        sendPayload(["client_id": clientID, "kind": "text", "body": text], clearText: true)
    }
    private func sendPayload(_ payload: Row, clearText: Bool = false) {
        guard !sending, accountID == SessionStore.shared.user?.text("id") else { return }
        sending = true; send.isEnabled = false; attachments.isEnabled = false
        var body = payload
        body["conversation_id"] = conversation.text("id")
        Task {
            defer { sending = false; updateRequestBanner() }
            do {
                let message = try await APIClient.shared.call("messages.send", body)
                if clearText {
                    if input.text.trimmingCharacters(in: .whitespacesAndNewlines) == payload.text("body") { input.text = ""; inputPlaceholder.isHidden = false }
                    if pendingText?.0 == payload.text("client_id") { pendingText = nil }
                }
                if !messages.contains(where: { $0.text("id") == message.text("id") }) {
                    messages.append(message)
                    messages.sort { (UInt64($0.text("id")) ?? 0) < (UInt64($1.text("id")) ?? 0) }
                }
                table.reloadData(); scrollToBottom()
                NotificationCenter.default.post(name: .messagesChanged, object: nil)
            } catch {
                let alert = UIAlertController(title: "Message not sent", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Retry", style: .default) { [weak self] _ in self?.sendPayload(payload, clearText: clearText) })
                present(alert, animated: true)
            }
        }
    }
    @objc private func attach() {
        guard conversation.text("state") == "accepted", !sending, !mediaBusy else { return }
        if recorder != nil { finishRecording(); return }
        let sheet = UIAlertController(title: "Send media", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Photo or video", style: .default) { [weak self] _ in
            var config = PHPickerConfiguration(photoLibrary: .shared())
            config.filter = .any(of: [.images, .videos]); config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config); picker.delegate = self
            self?.present(picker, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Record voice message", style: .default) { [weak self] _ in self?.startRecording() })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = attachments
        present(sheet, animated: true)
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        let epoch = SessionStore.shared.generation
        mediaBusy = true
        updateRequestBanner()
        let video = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
        let type = video ? UTType.movie.identifier : UTType.image.identifier
        status.isHidden = false; status.text = "Preparing attachment…"
        Task {
            defer { mediaBusy = false; updateRequestBanner() }
            do {
                let picked: (Data, String) = try await withCheckedThrowingContinuation { continuation in
                    provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                        do {
                            if let error { throw error }
                            guard let url else { throw URLError(.cannotOpenFile) }
                            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                            guard size > 0, size <= 100 * 1024 * 1024 else { throw APIError(code: "invalid_media", message: "Choose a file smaller than 100 MB.") }
                            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? (video ? "video/mp4" : "image/jpeg")
                            continuation.resume(returning: (try Data(contentsOf: url), mime))
                        } catch { continuation.resume(throwing: error) }
                    }
                }
                let payload: Data
                let mime: String
                guard epoch == SessionStore.shared.generation, accountID == SessionStore.shared.user?.text("id") else { throw CancellationError() }
                if video { payload = picked.0; mime = picked.1 }
                else {
                    guard let converted = UIImage(data: picked.0)?.jpegData(compressionQuality: 0.85) else { throw URLError(.cannotDecodeContentData) }
                    payload = converted; mime = "image/jpeg"
                }
                try await uploadAttachment(payload, mime: mime, kind: video ? "video" : "image")
            } catch { status.text = ""; showError(error) }
        }
    }
    private func uploadAttachment(_ data: Data, mime: String, kind: String) async throws {
        guard accountID == SessionStore.shared.user?.text("id"), conversation.text("state") == "accepted" else { throw APIError(code: "request_pending", message: "Accept the message request first.") }
        status.isHidden = false; status.text = "Uploading…"
        let media = try await APIClient.shared.upload(data: data, mimeType: mime, purpose: "chat_\(kind)", conversationID: conversation.text("id"))
        status.text = ""
        sendPayload(["client_id": UUID().uuidString, "kind": kind, "media_id": media.text("id")])
    }
    private func startRecording() {
        let epoch = SessionStore.shared.generation
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] allowed in
            Task { @MainActor in
                guard let self else { return }
                guard epoch == SessionStore.shared.generation, self.view.window != nil else { return }
                guard allowed else { self.showError(APIError(code: "permission_denied", message: "Allow microphone access in Settings to record a voice message.")); return }
                do {
                    try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                    try AVAudioSession.sharedInstance().setActive(true)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
                    self.recordingURL = url
                    let recorder = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue])
                    self.recorder = recorder; recorder.delegate = self
                    guard recorder.record(forDuration: 60) else { throw URLError(.cannotCreateFile) }
                    self.updateRequestBanner()
                    self.status.isHidden = false; self.status.text = "Recording… Tap the microphone to send. Leaving cancels."
                } catch { self.cancelRecording(); self.showError(error) }
            }
        }
    }
    private func finishRecording() {
        guard recorder != nil else { return }
        recorder?.delegate = nil; recorder?.stop(); recorder = nil
        guard let url = recordingURL else { return }
        recordingURL = nil
        mediaBusy = true
        updateRequestBanner()
        Task {
            defer { mediaBusy = false; updateRequestBanner(); try? FileManager.default.removeItem(at: url); try? AVAudioSession.sharedInstance().setActive(false) }
            do { try await uploadAttachment(Data(contentsOf: url), mime: "audio/mp4", kind: "audio") }
            catch { status.text = ""; showError(error) }
        }
    }
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        if flag { finishRecording() } else { cancelRecording() }
    }
    private func cancelRecording() {
        recorder?.delegate = nil; recorder?.stop(); recorder = nil
        if let url = recordingURL { try? FileManager.default.removeItem(at: url) }
        recordingURL = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }
    private func scrollToBottom() {
        guard !messages.isEmpty else { return }
        table.scrollToRow(at: IndexPath(row: messages.count - 1, section: 0), at: .bottom, animated: false)
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { messages.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = messages[indexPath.row]
        let mine = row.text("sender_id") == SessionStore.shared.user?.text("id")
        let cell = (tableView.dequeueReusableCell(withIdentifier: "message") as? ChatMessageCell) ?? ChatMessageCell(style: .default, reuseIdentifier: "message")
        let peerRead = UInt64(conversation.text("peer_last_read_id")) ?? 0
        let messageID = UInt64(row.text("id")) ?? .max
        let read = mine && (row.flag("read") || messageID <= peerRead)
        let body = row.text("kind") == "text" ? row.text("body") : row.text("kind") == "video_share" ? (row.flag("share_available") ? "▶ Shared video" : "Shared video unavailable") : "▶ \(row.text("kind").replacingOccurrences(of: "_", with: " ").capitalized)"
        let currentDate = Self.messageDate(row.text("created_at"))
        let previousDate = indexPath.row > 0 ? Self.messageDate(messages[indexPath.row - 1].text("created_at")) : nil
        let showDate = previousDate == nil || (currentDate?.timeIntervalSince(previousDate!) ?? 301) >= 300
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = currentDate.map { Calendar.current.isDateInToday($0) } == true ? "'Today ·' HH:mm" : "MMM d · HH:mm"
        let dateText = currentDate.map { formatter.string(from: $0) } ?? ""
        cell.configure(body: body,
                       detail: dateText, showDate: showDate, read: read, mine: mine,
                       avatarURL: mine ? SessionStore.shared.user?.text("avatar_url") : conversation.object("peer").text("avatar_url"),
                       name: mine ? "You" : peerName)
        return cell
    }
    private static func messageDate(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter(); parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let row = messages[indexPath.row]
        if row.text("kind") == "video_share" {
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let fresh = try await APIClient.shared.call("messages.get", ["id": row.text("id"), "conversation_id": conversation.text("id")])
                    guard fresh.flag("share_available") else {
                        if let index = messages.firstIndex(where: { $0.text("id") == row.text("id") }) { messages[index] = fresh; table.reloadData() }
                        throw CommunityUI.error("The creator no longer allows this video to be shared.")
                    }
                    navigationController?.pushViewController(VideoDetailViewController(postID: fresh.text("post_id"), fromSharedMessage: true), animated: true)
                } catch { showError(error) }
            }
            return
        }
        guard ["image", "video", "audio"].contains(row.text("kind")) else { return }
        Task {
            do {
                let fresh = try await APIClient.shared.call("messages.get", ["id": row.text("id"), "conversation_id": conversation.text("id")])
                guard let url = URL(string: fresh.text("media_url")), url.scheme == "https" else { throw URLError(.badServerResponse) }
                if row.text("kind") == "image" { navigationController?.pushViewController(ChatImageViewController(url: url), animated: true) }
                else {
                    let player = AVPlayerViewController()
                    player.player = AVPlayer(url: url)
                    present(player, animated: true) { player.player?.play() }
                }
            } catch { showError(error) }
        }
    }
    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let row = messages[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [UIAction(title: "Report", image: UIImage(systemName: "flag")) { _ in
                Task { @MainActor in
                    do { _ = try await APIClient.shared.call("reports.create", ["target_type": "message", "target_id": row.text("id"), "reason": "inappropriate_content"]); self?.status.isHidden = false; self?.status.text = "Report received." }
                    catch { self?.showError(error) }
                }
            }])
        }
    }
    @objc private func options() {
        let sheet = UIAlertController(title: "Conversation", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "View profile", style: .default) { [weak self] _ in self?.openPeerProfile() })
        sheet.addAction(UIAlertAction(title: "Edit private nickname", style: .default) { [weak self] _ in self?.editRemark() })
        sheet.addAction(UIAlertAction(title: "Block member", style: .destructive) { [weak self] _ in
            self?.confirmBlockMember()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItems?.first
        present(sheet, animated: true)
    }
    private func confirmBlockMember() {
        guard !blockingMember else { return }
        let alert = UIAlertController(title: "Block \(peerName)?", message: "You will no longer follow each other or be able to exchange messages. You can unblock them from Settings.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Block", style: .destructive) { [weak self] _ in
            guard let self, !self.blockingMember else { return }
            self.blockingMember = true
            self.updateRequestBanner()
            Task { @MainActor in
                defer { self.blockingMember = false; self.updateRequestBanner() }
                do {
                    _ = try await APIClient.shared.call("relations.block", ["user_id": self.conversation.object("peer").text("id"), "enabled": true])
                    self.messages = []; self.table.reloadData(); self.realtime.stop(); self.cancelRecording()
                    CommunityUI.notify()
                    NotificationCenter.default.post(name: .messagesChanged, object: nil)
                    self.navigationController?.popViewController(animated: true)
                } catch { self.showError(error) }
            }
        })
        present(alert, animated: true)
    }
    private func editRemark() {
        guard !remarkSaving else { return }
        let alert = UIAlertController(title: "Private nickname", message: "Only you can see this name. Up to 40 characters. Leave blank to use their profile name.", preferredStyle: .alert)
        alert.addTextField { field in
            field.text = self.conversation.text("remark")
            field.placeholder = self.conversation.object("peer").text("display_name")
            field.autocapitalizationType = .words
            field.accessibilityLabel = "Private nickname"
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let value = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.unicodeScalars.count <= 40 else { self.showError(APIError(code: "invalid_input", message: "Use no more than 40 characters.")); return }
            self.remarkSaving = true
            Task {
                defer { self.remarkSaving = false }
                do {
                    let updated = try await APIClient.shared.call("conversations.remark", ["id": self.conversation.text("id"), "remark": value])
                    guard self.accountID == SessionStore.shared.user?.text("id") else { return }
                    self.conversation = updated
                    self.updateHeader(); self.table.reloadData()
                    NotificationCenter.default.post(name: .messagesChanged, object: nil)
                } catch { self.showError(error) }
            }
        })
        present(alert, animated: true)
    }
    deinit { refreshTask?.cancel(); NotificationCenter.default.removeObserver(self) }
}

@MainActor
private final class ChatMessageCell: UITableViewCell {
    private let bubble = UIView()
    private let messageLabel = UI.label("", size: 16)
    private let dateLabel = UI.label("", size: 13)
    private var dateHeight: NSLayoutConstraint!
    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        bubble.layer.cornerRadius = 11
        dateLabel.textAlignment = .center; dateLabel.textColor = Theme.color(0x666666)
        [dateLabel, bubble].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview($0) }
        messageLabel.translatesAutoresizingMaskIntoConstraints = false; bubble.addSubview(messageLabel)
        leading = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 1)
        trailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -1)
        dateHeight = dateLabel.heightAnchor.constraint(equalToConstant: 32)
        NSLayoutConstraint.activate([
            dateLabel.topAnchor.constraint(equalTo: contentView.topAnchor), dateLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), dateLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor), dateHeight,
            bubble.topAnchor.constraint(equalTo: dateLabel.bottomAnchor, constant: 10), bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.8),
            messageLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 18), messageLabel.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -18), messageLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12), messageLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12), leading
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func configure(body: String, detail: String, showDate: Bool, read: Bool, mine: Bool, avatarURL: String?, name: String) {
        leading.isActive = !mine; trailing.isActive = mine
        dateHeight.constant = showDate ? 32 : 0; dateLabel.text = showDate ? detail : nil
        messageLabel.text = body
        bubble.layer.maskedCorners = mine ? [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner] : [.layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        bubble.backgroundColor = mine ? .black : .white
        messageLabel.textColor = mine ? .white : Theme.text
        accessibilityLabel = "\(name), \(body), \(detail)" + (read ? ", Read" : "")
        isAccessibilityElement = true
    }
}

@MainActor
private final class ChatImageViewController: BaseViewController {
    private let url: URL
    init(url: URL) { self.url = url; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); title = "Photo"
        let image = RemoteImageView(frame: view.bounds)
        image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        image.contentMode = .scaleAspectFit
        view.addSubview(image); image.load(url.absoluteString)
    }
}
