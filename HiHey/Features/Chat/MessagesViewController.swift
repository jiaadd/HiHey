import UIKit

@MainActor
final class MessagesViewController: BaseViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private let segment = UISegmentedControl(items: ["Chats", "Requests"])
    private let status = UI.label("")
    private var conversations: [Row] = []
    private var timerTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var loadGeneration = 0
    private var loading = false
    private var nextCursor: String?
    private let avatarStrip = UIScrollView()
    private let recentPeople = UIStackView()
    private var recentPeopleIDs: [String] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Messages"
        let wash = PrototypeBackgroundView(frame: .zero); wash.translatesAutoresizingMaskIntoConstraints = false; view.insertSubview(wash, at: 0)
        NSLayoutConstraint.activate([wash.topAnchor.constraint(equalTo: view.topAnchor), wash.bottomAnchor.constraint(equalTo: view.bottomAnchor), wash.leadingAnchor.constraint(equalTo: view.leadingAnchor), wash.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        segment.selectedSegmentIndex = 0
        segment.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 74
        table.register(ConversationListCell.self, forCellReuseIdentifier: ConversationListCell.reuseID)
        table.setContentHuggingPriority(.init(1), for: .vertical)
        table.setContentCompressionResistancePriority(.init(1), for: .vertical)
        status.font = .systemFont(ofSize: 13)
        status.textColor = Theme.muted
        status.isHidden = true
        status.setContentHuggingPriority(.required, for: .vertical)
        table.refreshControl = UIRefreshControl()
        table.refreshControl?.addTarget(self, action: #selector(reload), for: .valueChanged)
        let stack = UI.stack(in: view, spacing: 12, horizontal: 14, top: 0)
        let heading = CommunityUI.displayTitle("Chat", size: 40)
        let friends = UIButton(type: .system); friends.setImage(UIImage(systemName: "paintbrush.pointed.fill"), for: .normal); friends.tintColor = .black
        friends.backgroundColor = UIColor.white.withAlphaComponent(0.45); friends.layer.cornerRadius = 12; friends.layer.borderWidth = 0.5; friends.layer.borderColor = UIColor.black.cgColor
        friends.accessibilityLabel = "Message options"
        friends.showsMenuAsPrimaryAction = true
        friends.menu = UIMenu(children: [
            UIAction(title: "Friends", image: UIImage(systemName: "person.2")) { [weak self] _ in guard let self else { return }; requireLogin { self.navigationController?.pushViewController(RelationsViewController(kind: "friends"), animated: true) } },
            UIAction(title: "Chats", image: UIImage(systemName: "bubble.left")) { [weak self] _ in self?.segment.selectedSegmentIndex = 0; self?.segmentChanged() },
            UIAction(title: "Message requests", image: UIImage(systemName: "envelope")) { [weak self] _ in self?.segment.selectedSegmentIndex = 1; self?.segmentChanged() }
        ])
        NSLayoutConstraint.activate([friends.widthAnchor.constraint(equalToConstant: 26), friends.heightAnchor.constraint(equalToConstant: 26)])
        let headingRow = UIStackView(arrangedSubviews: [heading, UIView(), friends]); headingRow.alignment = .center
        headingRow.heightAnchor.constraint(equalToConstant: 49).isActive = true
        stack.addArrangedSubview(headingRow)
        avatarStrip.showsHorizontalScrollIndicator = false; avatarStrip.heightAnchor.constraint(equalToConstant: 78).isActive = true; avatarStrip.isHidden = true
        recentPeople.axis = .horizontal; recentPeople.spacing = 14; recentPeople.alignment = .center; recentPeople.translatesAutoresizingMaskIntoConstraints = false; avatarStrip.addSubview(recentPeople)
        NSLayoutConstraint.activate([recentPeople.topAnchor.constraint(equalTo: avatarStrip.contentLayoutGuide.topAnchor, constant: 5), recentPeople.bottomAnchor.constraint(equalTo: avatarStrip.contentLayoutGuide.bottomAnchor, constant: -5), recentPeople.leadingAnchor.constraint(equalTo: avatarStrip.contentLayoutGuide.leadingAnchor), recentPeople.trailingAnchor.constraint(equalTo: avatarStrip.contentLayoutGuide.trailingAnchor), recentPeople.heightAnchor.constraint(equalTo: avatarStrip.frameLayoutGuide.heightAnchor, constant: -10)])
        stack.addArrangedSubview(avatarStrip)
        segment.isHidden = true
        stack.addArrangedSubview(segment)
        let divider = UIView(); divider.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        stack.addArrangedSubview(divider)
        table.contentInset.top = 12
        stack.addArrangedSubview(status)
        stack.addArrangedSubview(table)
        stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor).isActive = true
        NotificationCenter.default.addObserver(self, selector: #selector(sessionChanged), name: .sessionChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshVisibleContent), name: .messagesChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshVisibleContent), name: .contentChanged, object: nil)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        reload()
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.fetch(showError: false)
            }
        }
    }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); navigationController?.setNavigationBarHidden(false, animated: animated) }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); timerTask?.cancel(); timerTask = nil }
    @objc private func sessionChanged() {
        conversations = []
        nextCursor = nil
        renderRecentPeople()
        navigationController?.tabBarItem.badgeValue = nil
        table.reloadData()
        reload()
    }
    @objc private func segmentChanged() {
        conversations = []
        nextCursor = nil
        renderRecentPeople()
        table.reloadData()
        reload()
    }
    @objc private func refreshVisibleContent() {
        if viewIfLoaded?.window != nil { reload() }
    }
    @objc private func reload() {
        loadGeneration += 1
        loadTask?.cancel()
        loading = false
        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.fetch(showError: true)
        }
    }
    private func setStatus(_ text: String?) {
        status.text = text
        status.isHidden = text?.isEmpty != false
    }
    private func renderRecentPeople() {
        let rows = segment.selectedSegmentIndex == 0 ? Array(conversations.prefix(8)) : []
        let ids = rows.map { $0.text("id") + ":" + $0.object("peer").text("avatar_media_id") + ":" + $0.text("remark") + ":" + $0.object("peer").text("display_name") }
        avatarStrip.isHidden = rows.isEmpty
        guard ids != recentPeopleIDs else { return }; recentPeopleIDs = ids
        recentPeople.arrangedSubviews.forEach { recentPeople.removeArrangedSubview($0); $0.removeFromSuperview() }
        for row in rows {
            let peer = row.object("peer"), avatar = CommunityUI.avatar(row.object("peer").text("avatar_url"), size: 56)
            avatar.layer.borderWidth = 2; avatar.layer.borderColor = UIColor.white.cgColor; avatar.isUserInteractionEnabled = true; avatar.isAccessibilityElement = true; avatar.accessibilityTraits = .button
            avatar.accessibilityLabel = row.text("remark").isEmpty ? peer.text("display_name") : row.text("remark")
            avatar.addGestureRecognizer(CommunityTap { [weak self] in self?.navigationController?.pushViewController(ChatViewController(conversation: row), animated: true) })
            recentPeople.addArrangedSubview(avatar)
        }
    }
    private func renderEmptyState(isLoading: Bool = false, failed: Bool = false) {
        guard conversations.isEmpty else { table.backgroundView = nil; return }
        if !SessionStore.shared.isSignedIn {
            table.backgroundView = ConversationPlaceholderView(symbol: "bubble.left.and.bubble.right.fill", title: "Find your people", detail: "Sign in to share a little of your day and start a conversation.", actionTitle: "Sign in") { [weak self] in self?.signIn() }
        } else if failed {
            table.backgroundView = ConversationPlaceholderView(symbol: "wifi.exclamationmark", title: "Could not load messages", detail: "Check your connection and try again.", actionTitle: "Try again") { [weak self] in self?.reload() }
        } else if isLoading {
            table.backgroundView = ConversationPlaceholderView(symbol: "bubble.left.and.bubble.right", title: "Loading conversations", detail: "Getting your latest messages…", isLoading: true)
        } else {
            let requests = segment.selectedSegmentIndex == 1
            table.backgroundView = ConversationPlaceholderView(symbol: requests ? "envelope.open.fill" : "bubble.left.and.bubble.right.fill", title: requests ? "No requests yet" : "A little hello goes a long way", detail: requests ? "New messages from people you have not chatted with will appear here." : "Explore the community, open a member’s profile and say hello.", actionTitle: "Explore community") { [weak self] in self?.tabBarController?.selectedIndex = 3 }
        }
    }
    private func fetch(showError: Bool, more: Bool = false) async {
        guard !loading, !Task.isCancelled else { return }
        guard !more || nextCursor != nil else { return }
        guard SessionStore.shared.isSignedIn else {
            conversations = []
            nextCursor = nil
            table.reloadData()
            setStatus(nil)
            renderEmptyState()
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Sign in", style: .plain, target: self, action: #selector(signIn))
            table.refreshControl?.endRefreshing()
            return
        }
        navigationItem.rightBarButtonItem = nil
        loading = true
        let selectedSegment = segment.selectedSegmentIndex
        let generation = loadGeneration
        let accountGeneration = SessionStore.shared.generation
        func acceptsResult() -> Bool {
            !Task.isCancelled && generation == loadGeneration && accountGeneration == SessionStore.shared.generation && selectedSegment == segment.selectedSegmentIndex
        }
        if conversations.isEmpty { setStatus(nil); renderEmptyState(isLoading: true) }
        defer {
            if generation == loadGeneration { loading = false; table.refreshControl?.endRefreshing() }
        }
        do {
            var payload: Row = ["requests": segment.selectedSegmentIndex == 1]
            if more, let nextCursor { payload["cursor"] = nextCursor }
            var result = try await APIClient.shared.call("conversations.list", payload)
            guard acceptsResult() else { return }
            var incoming = result.rows("items")
            let aggregateUnread = result["unread_count"] as? NSNumber
            if !more {
                let targetCount = conversations.count
                var cursor = result.text("next_cursor")
                while incoming.count < targetCount, !cursor.isEmpty {
                    payload["cursor"] = cursor
                    let page = try await APIClient.shared.call("conversations.list", payload)
                    guard acceptsResult() else { return }
                    let nextItems = page.rows("items")
                    result = page
                    if nextItems.isEmpty { result["next_cursor"] = NSNull(); break }
                    incoming += nextItems
                    let next = page.text("next_cursor")
                    if next == cursor { result["next_cursor"] = NSNull(); break }
                    cursor = next
                }
            }
            let previousIDs = conversations.map { $0.text("id") }
            let previousCursor = nextCursor
            if more { conversations += incoming.filter { row in !conversations.contains(where: { $0.text("id") == row.text("id") }) } }
            else { conversations = incoming }
            // conversations.list returns a boundary cursor even for a partial
            // page. Its fixed page size is 25; a shorter final page is complete.
            nextCursor = result.rows("items").count == 25 && !result.text("next_cursor").isEmpty ? result.text("next_cursor") : nil
            renderRecentPeople()
            setStatus(nil)
            renderEmptyState()
            let unread = aggregateUnread?.intValue ?? conversations.reduce(0) { $0 + $1.number("unread_count") }
            if segment.selectedSegmentIndex == 0 { navigationController?.tabBarItem.badgeValue = unread > 0 ? String(unread) : nil }
            if previousIDs == conversations.map({ $0.text("id") }), (previousCursor == nil) == (nextCursor == nil) {
                for indexPath in table.indexPathsForVisibleRows ?? [] where indexPath.row < conversations.count {
                    (table.cellForRow(at: indexPath) as? ConversationListCell)?.configure(conversations[indexPath.row])
                }
            } else { table.reloadData() }
        } catch {
            guard acceptsResult(), !(error is CancellationError) else { return }
            if conversations.isEmpty { setStatus(nil); renderEmptyState(failed: true) }
            else if showError { setStatus("Messages could not be refreshed. Pull to try again.") }
        }
    }
    @objc private func signIn() { requireLogin { [weak self] in self?.reload() } }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { conversations.count + (nextCursor == nil ? 0 : 1) }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard indexPath.row < conversations.count else {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.backgroundColor = .clear
            cell.textLabel?.text = "Load more"
            cell.textLabel?.textColor = Theme.purple
            cell.textLabel?.textAlignment = .center
            return cell
        }
        let row = conversations[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: ConversationListCell.reuseID, for: indexPath) as! ConversationListCell
        cell.configure(row)
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < conversations.count else { Task { await fetch(showError: true, more: true) }; return }
        navigationController?.pushViewController(ChatViewController(conversation: conversations[indexPath.row]), animated: true)
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        indexPath.row < conversations.count ? 88 : 44
    }
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < conversations.count else { return nil }
        let row = conversations[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
            Task { @MainActor in
                do { _ = try await APIClient.shared.call("conversations.delete", ["id": row.text("id")]); self?.reload(); completion(true) }
                catch { self?.showError(error); completion(false) }
            }
        }
        let block = UIContextualAction(style: .normal, title: "Block") { [weak self] _, _, completion in
            completion(false); self?.confirmBlock(row)
        }
        block.backgroundColor = .darkGray
        return UISwipeActionsConfiguration(actions: [delete, block])
    }
    private func confirmBlock(_ row: Row) {
        let peer = row.object("peer")
        let alert = UIAlertController(title: "Block this member?", message: "You will no longer follow each other or be able to exchange messages. Unblocking does not restore friendship automatically.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Block", style: .destructive) { [weak self] _ in
            Task { @MainActor in
                do { _ = try await APIClient.shared.call("relations.block", ["user_id": peer.text("id"), "enabled": true]); CommunityUI.notify(); NotificationCenter.default.post(name: .messagesChanged, object: nil); self?.reload() }
                catch { self?.showError(error) }
            }
        }); present(alert, animated: true)
    }
    deinit { timerTask?.cancel(); loadTask?.cancel(); NotificationCenter.default.removeObserver(self) }
}

@MainActor
final class ShareConversationViewController: BaseViewController, UITableViewDataSource, UITableViewDelegate {
    private let postID: String
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var rows: [Row] = []
    private var requestIDs: [String: String] = [:]
    private var sending = false
    private var loading = false
    private var nextCursor: String?
    init(postID: String) { self.postID = postID; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Send to a friend"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(close))
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self; table.delegate = self
        table.backgroundColor = .clear
        table.rowHeight = 74
        table.register(ConversationListCell.self, forCellReuseIdentifier: ConversationListCell.reuseID)
        view.addSubview(table)
        Task { await load() }
    }
    @objc private func close() { dismiss(animated: true) }
    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            var payload: Row = ["requests": false]
            if let nextCursor { payload["cursor"] = nextCursor }
            let result = try await APIClient.shared.call("conversations.list", payload)
            rows += result.rows("items").filter { row in row.text("state") == "accepted" && !rows.contains(where: { $0.text("id") == row.text("id") }) }
            nextCursor = result.rows("items").count == 25 && !result.text("next_cursor").isEmpty ? result.text("next_cursor") : nil
            table.backgroundView = rows.isEmpty ? ConversationPlaceholderView(symbol: "paperplane.fill", title: "Share a moment", detail: "Start a chat or accept a message request to share this video with a friend.") : nil
            table.reloadData()
        } catch { showError(error) }
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count + (nextCursor == nil ? 0 : 1) }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard indexPath.row < rows.count else {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.backgroundColor = .clear
            cell.textLabel?.text = "Load more"
            cell.textLabel?.textColor = Theme.purple
            cell.textLabel?.textAlignment = .center
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: ConversationListCell.reuseID, for: indexPath) as! ConversationListCell
        cell.configure(rows[indexPath.row], sharing: true)
        return cell
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        indexPath.row < rows.count ? 88 : 44
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard !sending else { return }
        guard indexPath.row < rows.count else { Task { await load() }; return }
        let id = rows[indexPath.row].text("id")
        let clientID = requestIDs[id] ?? UUID().uuidString
        requestIDs[id] = clientID
        sending = true
        Task {
            defer { sending = false }
            do {
                _ = try await APIClient.shared.call("messages.send", ["conversation_id": id, "client_id": clientID, "kind": "video_share", "post_id": postID])
                NotificationCenter.default.post(name: .messagesChanged, object: nil)
                dismiss(animated: true)
            } catch { showError(error) }
        }
    }
}

@MainActor
private final class ConversationListCell: UITableViewCell {
    static let reuseID = "ConversationListCell"
    private let avatar = RemoteImageView()
    private let name = UI.label("", size: 16, weight: .semibold)
    private let snippet = UI.label("", size: 13)
    private let unread = UI.label("", size: 12, weight: .bold)
    private let time = UI.label("", size: 13)
    private var representedAvatarID: String?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        avatar.contentMode = .scaleAspectFill
        avatar.clipsToBounds = true
        avatar.layer.cornerRadius = 22
        avatar.backgroundColor = Theme.purple.withAlphaComponent(0.10)
        NSLayoutConstraint.activate([avatar.widthAnchor.constraint(equalToConstant: 44), avatar.heightAnchor.constraint(equalToConstant: 44)])
        name.numberOfLines = 1
        snippet.numberOfLines = 1
        snippet.textColor = Theme.muted
        unread.textAlignment = .center
        unread.textColor = .white
        unread.backgroundColor = Theme.color(0xFF8457)
        unread.clipsToBounds = true
        unread.layer.cornerRadius = 8
        let unreadWidth = unread.widthAnchor.constraint(equalToConstant: 16)
        unreadWidth.priority = .init(999)
        let unreadHeight = unread.heightAnchor.constraint(equalToConstant: 16); unreadHeight.priority = .init(999)
        NSLayoutConstraint.activate([unreadWidth, unreadHeight])
        let labels = UIStackView(arrangedSubviews: [name, snippet])
        labels.axis = .vertical
        labels.spacing = 4
        time.textColor = Theme.text; time.textAlignment = .right
        let indicators = UIStackView(arrangedSubviews: [time, unread]); indicators.axis = .vertical; indicators.alignment = .trailing; indicators.spacing = 7
        let line = UIStackView(arrangedSubviews: [avatar, labels, indicators])
        line.spacing = 14
        line.alignment = .center
        line.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 0),
            line.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            line.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            line.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
        accessoryType = .none
        backgroundColor = .clear
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.load(nil)
        representedAvatarID = nil
        name.text = nil
        snippet.text = nil
        unread.isHidden = true
        time.text = nil
        accessibilityLabel = nil
    }
    func configure(_ row: Row, sharing: Bool = false) {
        let peer = row.object("peer")
        let remark = row.text("remark").trimmingCharacters(in: .whitespacesAndNewlines)
        let originalName = peer.text("display_name").isEmpty ? "Community member" : peer.text("display_name")
        name.text = remark.isEmpty ? originalName : remark
        let avatarURL = peer.text("avatar_url")
        let mediaID = peer.text("avatar_media_id")
        let avatarID = peer.text("id") + ":" + (mediaID.isEmpty ? (URLComponents(string: avatarURL)?.path ?? avatarURL) : mediaID)
        if representedAvatarID != avatarID || avatar.needsImageRetry {
            representedAvatarID = avatarID
            avatar.load(avatarURL)
        }
        if sharing {
            snippet.text = remark.isEmpty ? "Tap to share this video" : originalName
        } else {
            let last = row.object("last_message")
            switch last.text("kind") {
            case "text": snippet.text = last.text("body")
            case "image": snippet.text = "Photo"
            case "audio": snippet.text = "Voice message"
            case "video": snippet.text = "Video"
            case "video_share": snippet.text = last.flag("share_available") ? "Shared a video" : "Shared video unavailable"
            default: snippet.text = last.isEmpty ? "Start a conversation" : "New message"
            }
        }
        let count = sharing ? 0 : row.number("unread_count")
        unread.isHidden = count == 0
        unread.text = count > 99 ? "99+" : String(count)
        let timestamp = row.object("last_message").text("created_at")
        let parser = ISO8601DateFormatter(); parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if !sharing, let date = parser.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp) {
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US"); formatter.timeStyle = .short; time.text = formatter.string(from: date)
        } else { time.text = nil }
        accessibilityLabel = [name.text, snippet.text, count > 0 ? "\(count) unread messages" : nil].compactMap { $0 }.joined(separator: ", ")
        accessibilityTraits = .button
    }
}

@MainActor
private final class ConversationPlaceholderView: UIView {
    init(symbol: String, title: String, detail: String, actionTitle: String? = nil, isLoading: Bool = false, action: @escaping () -> Void = {}) {
        super.init(frame: .zero)
        let image = UIImageView(image: UIImage(named: "EmptyGhost"))
        image.contentMode = .scaleAspectFit
        image.tintColor = Theme.purple
        NSLayoutConstraint.activate([image.widthAnchor.constraint(equalToConstant: 112), image.heightAnchor.constraint(equalToConstant: 95)])
        let heading = UI.label(title, size: 22, weight: .bold)
        heading.textAlignment = .center
        let description = UI.label(detail, size: 15)
        description.textAlignment = .center
        description.textColor = Theme.muted
        let stack = UIStackView(arrangedSubviews: [image, heading, description])
        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let preferredWidth = stack.widthAnchor.constraint(equalToConstant: 320)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
            preferredWidth,
            heading.widthAnchor.constraint(equalTo: stack.widthAnchor),
            description.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        if let actionTitle { stack.addArrangedSubview(UI.button(actionTitle, action: action)) }
        if isLoading {
            let indicator = UIActivityIndicatorView(style: .medium)
            indicator.color = Theme.purple
            indicator.startAnimating()
            stack.addArrangedSubview(indicator)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
