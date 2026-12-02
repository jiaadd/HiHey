import UIKit
import AVKit

@MainActor
final class CoursesViewController: CommunityScreen, UISearchBarDelegate {
    private var rows: [Row] = []
    private var nextCursor: String?
    private var query = ""
    private let search = UISearchController(searchResultsController: nil)
    override func viewDidLoad() {
        super.viewDidLoad()
        title = ""
        hidesBottomBarWhenPushed = true
        configureContent(horizontal: 16, top: 18)
        content.spacing = 13
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search classes"
        search.searchBar.delegate = self
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "magnifyingglass"), style: .plain, target: self, action: #selector(openSearch))
        definesPresentationContext = true
    }
    override func invalidateContent() { super.invalidateContent(); rows = []; nextCursor = nil }
    override func reload() { load(append: false) }
    private func load(append: Bool) {
        let generation = beginLoad()
        var payload: Row = [:]
        if !query.isEmpty { payload["query"] = query }
        if append, let nextCursor { payload["cursor"] = nextCursor }
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let response = try await APIClient.shared.call("courses.list", payload)
                guard accepts(generation) else { return }
                rows = append ? rows + response.rows("items") : response.rows("items")
                nextCursor = response.text("next_cursor").isEmpty ? nil : response.text("next_cursor")
                clearContent()
                if rows.isEmpty { empty(query.isEmpty ? "Classes are on their way" : "No results", detail: query.isEmpty ? "Published classes will appear here. Pull to refresh." : "Try another class search.") }
                for row in rows {
                    let thumbnail = CommunityUI.avatar(row.text("thumbnail_url"), size: 100)
                    thumbnail.layer.cornerRadius = 10
                    let heading = CommunityUI.label(row.text("title"), size: 14, weight: .semibold)
                    let description = CommunityUI.label(row.text("description"), size: 13, color: Theme.color(0x999999))
                    heading.numberOfLines = 1
                    heading.lineBreakMode = .byTruncatingTail
                    description.numberOfLines = 3
                    let duration = Int(row.number("duration_seconds"))
                    let price = row.number("price_diamonds")
                    let access = price == 0 ? "Free" : (row.flag("is_unlocked") ? "Unlocked" : "\(price) diamonds")
                    let metadata = CommunityUI.label(duration > 0 ? "\(max(1, duration / 60)) min · \(access)" : access, size: 12, color: Theme.muted)
                    let open = UIButton(type: .system)
                    open.setImage(UIImage(systemName: price > 0 && !row.flag("is_unlocked") ? "lock.circle" : "play.circle"), for: .normal); open.tintColor = Theme.muted
                    open.accessibilityLabel = "View \(row.text("title"))"
                    open.addAction(UIAction { [weak self] _ in self?.push(CourseDetailViewController(courseID: row.text("id"))) }, for: .touchUpInside)
                    
                    let footer = CommunityUI.stack([metadata, UIView(), open], axis: .horizontal, spacing: 4)
                    footer.alignment = .center
                    let body = CommunityUI.stack([heading, description, footer], spacing: 3)
                    let horizontal = CommunityUI.stack([thumbnail, body], axis: .horizontal, spacing: 10); horizontal.alignment = .top
                    let card = CommunityUI.inset(horizontal, horizontal: 10, vertical: 10)
                    card.backgroundColor = .white; card.layer.cornerRadius = 20; card.layer.borderWidth = 0.5
                    card.layer.borderColor = Theme.color(0xA269DE).cgColor
                    card.addGestureRecognizer(CommunityTap { [weak self] in self?.push(CourseDetailViewController(courseID: row.text("id"))) })
                    content.addArrangedSubview(card)
                }
                if nextCursor != nil { content.addArrangedSubview(CommunityUI.button("Load more") { [weak self] in self?.load(append: true) }) }
            } catch { if accepts(generation) { failed(error) } }
        }
    }
    @objc private func openSearch() { navigationItem.searchController = search; search.isActive = true; search.searchBar.becomeFirstResponder() }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { query = searchBar.text ?? ""; searchBar.resignFirstResponder(); reload() }
    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) { query = ""; navigationItem.searchController = nil; reload() }
}

@MainActor
final class CourseDetailViewController: CommunityScreen {
    private let courseID: String
    private var playerController: AVPlayerViewController?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var lastSent: Double = -10
    private var viewingAccount: String?
    private var saveTask: Task<Void, Never>?
    private var playbackObservation: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?
    private var resumeSeconds: Double = 0
    private var playbackRefreshAttempts = 0
    private var currentCourse: Row = [:]
    private var playbackPermitted = false
    private var unlockRequestID = UUID().uuidString
    private var unlockTask: Task<Void, Never>?
    private var unlocking = false
    private weak var unlockButton: UIButton?
    private var reportButton: UIBarButtonItem?
    private let progressLabel = CommunityUI.label("", size: 13, color: Theme.muted)

    init(courseID: String) {
        self.courseID = courseID
        super.init(nibName: nil, bundle: nil)
        title = "Class"
        hidesBottomBarWhenPushed = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        let allClasses = UIBarButtonItem(title: "All classes", primaryAction: UIAction { [weak self] _ in
            guard let self, let navigation = self.navigationController else { return }
            if let list = navigation.viewControllers.last(where: { $0 is CoursesViewController }) { navigation.popToViewController(list, animated: true) }
            else { self.push(CoursesViewController()) }
        })
        let report = UIBarButtonItem(image: UIImage(systemName: "flag"), primaryAction: UIAction { [weak self] _ in self?.reportCourse() })
        report.accessibilityLabel = "Report class"
        report.isEnabled = false
        reportButton = report
        navigationItem.rightBarButtonItems = [report, allClasses]
    }
    private func reportCourse() {
        guard currentCourse.text("id") == courseID, reportButton?.isEnabled == true else { return }
        requireLogin { [weak self] in
            guard let self else { return }
            push(ReportViewController(targetType: "course", targetID: courseID))
        }
    }
    override func reload() {
        stopPlayer(save: true)
        playbackPermitted = false
        reportButton?.isEnabled = false
        let generation = beginLoad()
        viewingAccount = SessionStore.shared.user?.text("id")
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let row = try await APIClient.shared.call("courses.get", ["id": courseID])
                guard accepts(generation) else { return }
                currentCourse = row
                reportButton?.isEnabled = true
                playbackPermitted = row.number("price_diamonds") == 0 || row.flag("is_unlocked")
                clearContent()
                content.addArrangedSubview(CommunityUI.label(row.text("title"), size: 28, weight: .bold))
                let description = CommunityUI.label(row.text("description"), size: 17)
                let duration = max(1, row.number("duration_seconds") / 60)
                let access = row.number("price_diamonds") == 0 ? "Free" : (playbackPermitted ? "Unlocked · Permanent access" : "\(row.number("price_diamonds")) diamonds · One-time unlock")
                content.addArrangedSubview(CommunityUI.label("\(duration) min · \(access)", size: 13, color: Theme.muted))
                guard playbackPermitted else {
                    if !row.text("thumbnail_url").isEmpty { content.addArrangedSubview(CommunityUI.image(row.text("thumbnail_url"))) }
                    content.addArrangedSubview(description)
                    content.addArrangedSubview(CommunityUI.label("Unlock this class once with diamonds. Access is saved to your account, so you can return to watch again.", size: 15, color: Theme.muted))
                    let price = row.number("price_diamonds")
                    let button = CommunityUI.button(SessionStore.shared.isSignedIn ? "Unlock for \(price) diamonds" : "Sign in to unlock · \(price) diamonds", symbol: "lock.open", primary: true) { [weak self] in self?.confirmUnlock() }
                    button.isEnabled = !unlocking
                    unlockButton = button
                    content.addArrangedSubview(button)
                    return
                }
                guard let url = URL(string: row.text("media_url")), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
                    empty("Class video unavailable", detail: "The class resource has not been configured or is no longer available.")
                    return
                }
                let controller = AVPlayerViewController()
                let item = AVPlayerItem(url: url)
                let player = AVPlayer(playerItem: item)
                controller.player = player
                addChild(controller)
                content.addArrangedSubview(controller.view)
                controller.view.heightAnchor.constraint(equalTo: controller.view.widthAnchor, multiplier: 9.0 / 16.0).isActive = true
                controller.didMove(toParent: self)
                playerController = controller
                let progress = max(resumeSeconds, Double(max(0, row.number("progress_seconds"))))
                if progress > 0 {
                    _ = await player.seek(to: CMTime(seconds: progress, preferredTimescale: 600))
                    guard accepts(generation), playerController === controller else { return }
                }
                lastSent = progress
                playbackObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                    guard item.status == .failed else { return }
                    Task { @MainActor in
                        guard self?.playerController?.player?.currentItem === item else { return }
                        self?.recoverPlayback(item.error)
                    }
                }
                failureObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] notification in
                    let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                    Task { @MainActor in
                        guard self?.playerController?.player?.currentItem === item else { return }
                        self?.recoverPlayback(error)
                    }
                }
                content.addArrangedSubview(progressLabel)
                progressLabel.text = SessionStore.shared.isSignedIn ? "Your watching progress is synced to your account." : "Sign in to save your progress across devices."
                if !SessionStore.shared.isSignedIn {
                    content.addArrangedSubview(CommunityUI.button("Sign in to save progress", primary: true) { [weak self] in self?.requireLogin { [weak self] in self?.reload() } })
                }
                content.addArrangedSubview(description)
                let playbackEpoch = SessionStore.shared.generation
                timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 600), queue: .main) { [weak self] time in
                    Task { @MainActor in
                        guard let self, playbackEpoch == SessionStore.shared.generation, self.playerController?.player?.currentItem === item, time.seconds.isFinite, time.seconds - self.lastSent >= 10 else { return }
                        self.saveProgress(seconds: time.seconds, completed: false)
                    }
                }
                endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, playbackEpoch == SessionStore.shared.generation, self.playerController?.player?.currentItem === item else { return }
                        self.saveProgress(seconds: self.playerController?.player?.currentTime().seconds ?? 0, completed: true)
                    }
                }
                player.play()
            } catch { if accepts(generation) { failed(error) } }
        }
    }
    override func invalidateContent() {
        saveTask?.cancel()
        unlockTask?.cancel()
        unlockTask = nil
        unlocking = false
        unlockRequestID = UUID().uuidString
        currentCourse = [:]
        playbackPermitted = false
        viewingAccount = nil
        resumeSeconds = 0
        stopPlayer(save: false)
        super.invalidateContent()
    }
    private func saveProgress(seconds: Double, completed: Bool) {
        guard playbackPermitted, seconds.isFinite, seconds >= 0, let viewingAccount, viewingAccount == SessionStore.shared.user?.text("id") else { return }
        lastSent = seconds
        let id = courseID
        let epoch = SessionStore.shared.generation
        saveTask = Task { @MainActor [weak self] in
            guard epoch == SessionStore.shared.generation else { return }
            do {
                _ = try await APIClient.shared.call("courses.progress", ["id": id, "seconds": Int(seconds), "completed": completed])
                guard viewingAccount == SessionStore.shared.user?.text("id") else { return }
                self?.progressLabel.text = completed ? "Class completed. Progress saved." : "Progress saved."
            } catch {
                guard viewingAccount == SessionStore.shared.user?.text("id") else { return }
                self?.progressLabel.text = "Progress could not sync. Keep watching to retry."
            }
        }
    }
    private func confirmUnlock() {
        guard !unlocking, !playbackPermitted, currentCourse.number("price_diamonds") > 0 else { return }
        guard SessionStore.shared.isSignedIn else {
            requireLogin { [weak self] in self?.reload() }
            return
        }
        let price = currentCourse.number("price_diamonds")
        let epoch = SessionStore.shared.generation
        unlocking = true
        unlockButton?.isEnabled = false
        unlockTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if epoch == SessionStore.shared.generation { unlocking = false; unlockButton?.isEnabled = true }
            }
            do {
                let wallet = try await APIClient.shared.call("wallet.get")
                guard epoch == SessionStore.shared.generation, viewIfLoaded?.window != nil, !playbackPermitted else { return }
                let balance = wallet.number("balance")
                guard balance >= price else { showInsufficientDiamonds(price: price, balance: balance); return }
                let alert = UIAlertController(title: "Unlock this class?", message: "Use \(price) diamonds for permanent access to this class on your account.\n\nYour balance: \(balance) diamonds.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Unlock · \(price) diamonds", style: .default) { [weak self] _ in self?.unlock(price: price) })
                present(alert, animated: true)
            } catch { if epoch == SessionStore.shared.generation { showError(error) } }
        }
    }
    private func unlock(price: Int) {
        guard !unlocking, SessionStore.shared.isSignedIn else { return }
        let epoch = SessionStore.shared.generation
        let request = unlockRequestID
        unlocking = true
        unlockButton?.isEnabled = false
        unlockTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if epoch == SessionStore.shared.generation { unlocking = false; unlockButton?.isEnabled = true }
            }
            do {
                _ = try await APIClient.shared.call("courses.unlock", ["id": courseID, "request_id": request, "max_diamonds": price])
                guard epoch == SessionStore.shared.generation else { return }
                unlockRequestID = UUID().uuidString
                // Read the entitlement back through courses.get; other visible
                // course lists and the wallet also refresh their server state.
                CommunityUI.notify()
            } catch {
                guard epoch == SessionStore.shared.generation else { return }
                if let apiError = error as? APIError, ["price_changed", "course_locked", "insufficient_balance"].contains(apiError.code) {
                    unlockRequestID = UUID().uuidString
                    reload()
                }
                // Keep the same request ID after an ambiguous network failure.
                // A retry reads the original entitlement without charging again.
                showError(error)
            }
        }
    }
    private func showInsufficientDiamonds(price: Int, balance: Int) {
        let alert = UIAlertController(title: "More diamonds needed", message: "This class costs \(price) diamonds. Your balance is \(balance) diamonds.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Not now", style: .cancel))
        alert.addAction(UIAlertAction(title: "Open wallet", style: .default) { [weak self] _ in self?.push(WalletViewController()) })
        present(alert, animated: true)
    }
    private func stopPlayer(save: Bool) {
        if save, let seconds = playerController?.player?.currentTime().seconds, seconds.isFinite {
            resumeSeconds = seconds
            saveProgress(seconds: seconds, completed: false)
        }
        playbackObservation = nil
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
        failureObserver = nil
        if let observer = timeObserver { playerController?.player?.removeTimeObserver(observer) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        playerController?.player?.pause()
        playerController?.player?.replaceCurrentItem(with: nil)
        playerController?.willMove(toParent: nil)
        playerController?.view.removeFromSuperview()
        playerController?.removeFromParent()
        playerController = nil
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); stopPlayer(save: true) }
    private func recoverPlayback(_ error: Error?) {
        guard viewIfLoaded?.window != nil else { return }
        if playbackRefreshAttempts == 0 {
            playbackRefreshAttempts = 1
            reload()
        } else {
            progressLabel.text = "Playback interrupted. Reload to continue."
            content.addArrangedSubview(CommunityUI.button("Reload playback", symbol: "arrow.clockwise", primary: true) { [weak self] in self?.playbackRefreshAttempts = 0; self?.reload() })
            showError(error ?? CommunityUI.error("The class could not be played. Please reload its secure playback link."))
        }
    }
    deinit {
        unlockTask?.cancel()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
        if let observer = timeObserver { playerController?.player?.removeTimeObserver(observer) }
    }
}
