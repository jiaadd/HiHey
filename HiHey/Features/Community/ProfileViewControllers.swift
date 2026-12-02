import UIKit

@MainActor
final class ProfileViewController: CommunityScreen {
    private let requestedUserID: String?
    private var profile: Row = [:]
    private var postRows: [Row] = []
    private var postsLoaded = false
    private var postsError: String?
    private var walletBalance: Int?
    private var mutationInFlight = false
    private let backButton = UIButton(type: .system)
    init(userID: String? = nil, isTabRoot: Bool = false) {
        requestedUserID = userID
        super.init(nibName: nil, bundle: nil)
        title = userID == nil ? "Me" : "Profile"
        hidesBottomBarWhenPushed = !isTabRoot
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        hidesNavigationBar = true
        scrollView.backgroundColor = .white
        configureContent(top: 0, fullBleed: true)
        // Keep navigation outside asynchronously rebuilt and scrollable profile content.
        backButton.setImage(UIImage(named: "NavigationBack")?.withRenderingMode(.alwaysOriginal) ?? UIImage(systemName: "chevron.backward.circle"), for: .normal)
        backButton.tintColor = .black
        backButton.accessibilityLabel = "Back"
        backButton.accessibilityIdentifier = "profile.back"
        backButton.addAction(UIAction { [weak self] _ in self?.navigationController?.popViewController(animated: true) }, for: .touchUpInside)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backButton)
        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 18),
            backButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            backButton.heightAnchor.constraint(equalToConstant: 44)
        ])
    }
    override func viewWillAppear(_ animated: Bool) {
        let pushed = navigationController.map { $0.viewControllers.first !== self } ?? false
        backButton.isHidden = !pushed
        hidesBottomBarWhenPushed = pushed
        navigationController?.setNavigationBarHidden(true, animated: animated)
        super.viewWillAppear(animated)
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }
    override func invalidateContent() {
        super.invalidateContent(); profile = [:]; postRows = []; postsLoaded = false; postsError = nil; walletBalance = nil
    }
    override func reload() {
        if requestedUserID == nil && !SessionStore.shared.isSignedIn { refresh.endRefreshing(); signInPrompt(); return }
        let generation = beginLoad()
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let response = try await APIClient.shared.call(requestedUserID == nil ? "profile.self" : "profile.get", requestedUserID.map { ["id": $0] } ?? [:])
                guard accepts(generation) else { return }
                profile = response
                SessionStore.shared.updateCurrentProfile(response)
                render()
                do {
                    let rows = try await APIClient.shared.list("feed.list", ["kind": "all", "filter": own ? "mine" : "popular", "author_id": response.text("id")])
                    guard accepts(generation) else { return }
                    postRows = rows; postsLoaded = true; postsError = nil
                } catch {
                    guard accepts(generation) else { return }
                    postsLoaded = true; postsError = "Posts could not be refreshed. Pull to try again."
                }
                if own, let wallet = try? await APIClient.shared.call("wallet.get"), accepts(generation) { walletBalance = wallet.number("balance") }
                guard accepts(generation) else { return }
                render()
            } catch { if accepts(generation) { failed(error) } }
        }
    }
    private var own: Bool { profile.text("id") == SessionStore.shared.user?.text("id") && SessionStore.shared.isSignedIn }
    private func render() {
        if navigationController?.topViewController === self, viewIfLoaded?.window != nil {
            navigationController?.setNavigationBarHidden(true, animated: false)
        }
        clearContent()
        let id = profile.text("id")
        let header = ProfileCoverHeader(profile: profile, own: own,
            edit: { [weak self] in self?.editProfile() },
            settings: { [weak self] in self?.push(SettingsViewController()) },
            options: { [weak self] in self?.profileOptions() },
            follow: { [weak self] in self?.mutate("relations.follow", flag: "following") },
            message: { [weak self] in guard let self else { return }; requireLogin { AppCoordinator.shared.showChat(peerID: id, from: self) } },
            relation: { [weak self] kind in guard let self else { return }; requireLogin { self.push(RelationsViewController(kind: kind, userID: kind == "friends" ? nil : id)) } })
        content.addArrangedSubview(header)
        if own {
            let wallet = ProfileShortcutCard(title: "My wallet", subtitle: walletBalance.map { "\($0) Balance" } ?? "View diamond balance", artwork: "ProfileWalletArtwork", colors: [Theme.color(0xC58CFF), Theme.color(0xF2FFA7)], compact: true) { [weak self] in guard let self else { return }; AppCoordinator.shared.showWallet(from: self) }
            content.addArrangedSubview(wallet)
            let checkIn = ProfileShortcutCard(title: "Check in", subtitle: "Keep your daily streak", artwork: "ProfileCheckInArtwork", colors: [Theme.color(0xFAEBD0), Theme.color(0xFAEBD0)], compact: true) { [weak self] in guard let self else { return }; AppCoordinator.shared.showCheckIn(from: self) }
            content.addArrangedSubview(checkIn)
            let practice = CommunityUI.stack([
                CommunityUI.label("Your practice", size: 20, weight: .bold),
                CommunityUI.label("Your plans and journal are private.", size: 13, color: Theme.muted),
                profileLink("Practice plans", symbol: "calendar") { [weak self] in
                    guard let self, own else { return }; push(PracticePlansViewController())
                },
                profileLink("Practice journal", symbol: "book.closed") { [weak self] in
                    guard let self, own else { return }; push(PracticeJournalViewController())
                }
            ], spacing: 4)
            let practiceCard = CommunityUI.card(practice, color: Theme.lavender.withAlphaComponent(0.24))
            content.addArrangedSubview(practiceCard)
            navigationItem.backButtonDisplayMode = .minimal
        }
        let heading = CommunityUI.label("Photo(\(profile.number("post_count")))", size: 21, weight: .bold)
        heading.font = UIFont(name: "Merienda-Bold", size: 18)
        let all = UIButton(type: .system)
        all.setTitle("View all", for: .normal); all.tintColor = Theme.muted
        all.addAction(UIAction { [weak self] _ in guard let self else { return }; push(AuthorPostsViewController(userID: id, own: own)) }, for: .touchUpInside)
        var headingViews: [UIView] = [heading, UIView(), all]
        if own {
            let extra = CommunityUI.icon("ellipsis", label: "Profile features") {}
            extra.showsMenuAsPrimaryAction = true
            extra.menu = UIMenu(children: [
                UIAction(title: "Friends", image: UIImage(systemName: "person.2")) { [weak self] _ in self?.push(RelationsViewController(kind: "friends")) },
                UIAction(title: "Liked posts", image: UIImage(systemName: "heart")) { [weak self] _ in self?.push(LikedPostsViewController()) },
                UIAction(title: "Saved posts", image: UIImage(systemName: "star")) { [weak self] _ in self?.push(SavedPostsViewController()) }
            ])
            headingViews.append(extra)
        }
        let line = CommunityUI.stack(headingViews, axis: .horizontal, spacing: 6)
        line.alignment = .center; content.addArrangedSubview(line)
        if let postsError { content.addArrangedSubview(CommunityUI.label(postsError, size: 14, color: Theme.muted)) }
        if !postsLoaded { content.addArrangedSubview(CommunityUI.label("Loading posts…", size: 14, color: Theme.muted)) }
        else if postRows.isEmpty { empty(own ? "Your story starts here" : "No posts yet", detail: own ? "Share a photo, a flow or a moment from your day." : "New moments from this member will appear here.") }
        for row in postRows {
            content.addArrangedSubview(CommunityPostCard(row: row) { [weak self] action, button in
                guard let self else { return }; CommunityPostActions.handle(action, row: row, source: button, owner: self) { [weak self] in self?.reload() }
            })
        }
    }
    private func profileLink(_ title: String, symbol: String, action: @escaping () -> Void) -> UIButton {
        var style = UIButton.Configuration.plain()
        style.title = title; style.image = UIImage(systemName: symbol); style.imagePadding = 12
        style.baseForegroundColor = Theme.text
        style.contentInsets = .init(top: 16, leading: 0, bottom: 16, trailing: 0)
        style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = .systemFont(ofSize: 16, weight: .medium); return result }
        let button = UIButton(configuration: style, primaryAction: UIAction { _ in action() })
        button.contentHorizontalAlignment = .leading
        return button
    }
    @objc private func editProfile() { guard own else { return }; push(EditProfileViewController(profile: profile)) }
    private func profileOptions() {
        let sheet = MemberOptionsViewController(blocked: profile.flag("blocked"), block: { [weak self] in self?.block() }, report: { [weak self] in
            guard let self else { return }
            requireLogin { self.push(ReportViewController(targetType: "user", targetID: self.profile.text("id"))) }
        })
        present(sheet, animated: true)
    }
    private func block() {
        let enabled = !profile.flag("blocked")
        let confirmation = UIAlertController(title: enabled ? "Block this member?" : "Unblock this member?", message: enabled ? "You will no longer follow each other or be able to exchange messages. You can manage blocked members in Settings." : "Unblocking does not restore following or friendship.", preferredStyle: .alert)
        confirmation.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        confirmation.addAction(UIAlertAction(title: enabled ? "Block" : "Unblock", style: enabled ? .destructive : .default) { [weak self] _ in self?.mutate("relations.block", flag: "blocked") })
        present(confirmation, animated: true)
    }
    private func mutate(_ action: String, flag: String) {
        guard !mutationInFlight else { return }
        requireLogin { [weak self] in
            guard let self else { return }; mutationInFlight = true
            let id = profile.text("id"), enabled = !profile.flag(flag), epoch = SessionStore.shared.generation
            Task { @MainActor [weak self] in
                guard let self else { return }; defer { mutationInFlight = false }
                do {
                    _ = try await APIClient.shared.call(action, ["user_id": id, "enabled": enabled])
                    guard epoch == SessionStore.shared.generation else { return }
                    CommunityUI.notify(); NotificationCenter.default.post(name: .messagesChanged, object: nil)
                    if action == "relations.block", enabled { invalidateContent(); navigationController?.popViewController(animated: true) }
                    else { reload() }
                } catch { showError(error) }
            }
        }
    }
}

@MainActor
final class RelationsViewController: CommunityScreen {
    private let kind: String
    private let userID: String?
    private var changingMemberID: String?
    init(kind: String, userID: String? = nil) {
        self.kind = kind; self.userID = userID
        super.init(nibName: nil, bundle: nil)
        title = kind == "blocked" ? "Blacklist" : kind == "followers" ? "Fans" : kind.capitalized
        hidesBottomBarWhenPushed = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        configureContent(horizontal: 26, top: 20)
        content.spacing = 13

    }
    @objc private func openBlockedMembers() { push(RelationsViewController(kind: "blocked")) }
    override func reload() {
        guard SessionStore.shared.isSignedIn else { refresh.endRefreshing(); signInPrompt(); return }
        let generation = beginLoad()
        var payload: Row = ["kind": kind]
        if let userID { payload["user_id"] = userID }
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }; defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let rows = try await APIClient.shared.list("relations.list", payload)
                guard accepts(generation) else { return }; clearContent()
                if kind == "friends" { content.addArrangedSubview(CommunityUI.label("Friends follow each other.", size: 14, color: Theme.muted)) }
                
                if rows.isEmpty { empty("No content") }
                for row in rows { content.addArrangedSubview(memberRow(row)) }
            } catch { if accepts(generation) { failed(error) } }
        }
    }
    private func memberRow(_ row: Row) -> UIView {
        let id = row.text("id"), name = row.text("display_name").isEmpty ? "Member" : row.text("display_name")
        let avatar = CommunityUI.avatar(row.text("avatar_url"), size: 44)
        let nameLabel = CommunityUI.label(name, size: 16, weight: .semibold); nameLabel.numberOfLines = 1
        let line = CommunityUI.stack([avatar, nameLabel, UIView()], axis: .horizontal, spacing: 10); line.alignment = .center
        if kind == "blocked" {
            line.addArrangedSubview(memberButton("trash.fill", color: Theme.color(0xFF873F), label: "Unblock \(name)") { [weak self] in self?.confirmBlock(id: id, name: name, enabled: false) })
        } else {
            nameLabel.isUserInteractionEnabled = true; nameLabel.addGestureRecognizer(CommunityTap { [weak self] in self?.push(ProfileViewController(userID: id)) })
            avatar.isUserInteractionEnabled = true; avatar.addGestureRecognizer(CommunityTap { [weak self] in self?.push(ProfileViewController(userID: id)) })
            if id != SessionStore.shared.user?.text("id") {
                line.addArrangedSubview(memberButton("bubble.left.and.bubble.right.fill", color: Theme.color(0xFF5368), label: "Message \(name)") { [weak self] in guard let self else { return }; AppCoordinator.shared.showChat(peerID: id, from: self) })
                nameLabel.accessibilityHint = "Open profile; block from the profile options"
            }
        }
        let card = UIView(); card.backgroundColor = .white; card.layer.cornerRadius = 12; card.layer.borderWidth = 0.5; card.layer.borderColor = UIColor.black.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(line)
        NSLayoutConstraint.activate([line.topAnchor.constraint(equalTo: card.topAnchor, constant: 10), line.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10), line.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18), line.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12)])
        return card
    }
    private func memberButton(_ symbol: String, color: UIColor, label: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        let asset = symbol == "trash.fill" ? "RelationTrash" : symbol == "bubble.left.and.bubble.right.fill" ? "RelationChat" : nil
        button.setImage(asset.flatMap { UIImage(named: $0)?.withRenderingMode(.alwaysOriginal) } ?? UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 23, weight: .semibold)), for: .normal); button.tintColor = color
        button.accessibilityLabel = label; button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 36), button.heightAnchor.constraint(equalToConstant: 44)])
        return button
    }
    private func confirmBlock(id: String, name: String, enabled: Bool) {
        guard changingMemberID == nil else { return }
        let alert = UIAlertController(title: enabled ? "Block \(name)?" : "Unblock \(name)?", message: enabled ? "You will no longer follow each other or be able to exchange messages." : "Following and friendship are not restored automatically.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: enabled ? "Block" : "Unblock", style: enabled ? .destructive : .default) { [weak self] _ in
            guard let self else { return }; changingMemberID = id; let epoch = SessionStore.shared.generation
            Task { @MainActor [weak self] in
                guard let self else { return }; defer { changingMemberID = nil }
                do {
                    _ = try await APIClient.shared.call("relations.block", ["user_id": id, "enabled": enabled])
                    guard epoch == SessionStore.shared.generation else { return }
                    CommunityUI.notify(); NotificationCenter.default.post(name: .messagesChanged, object: nil); reload()
                } catch { showError(error) }
            }
        }); present(alert, animated: true)
    }
}

@MainActor
final class EditProfileViewController: CommunityScreen, UITextFieldDelegate, UITextViewDelegate {
    private let name = CommunityUI.field("Display name")
    private let bio = UITextView()
    private let avatar = RemoteImageView()
    private let coverImage = RemoteImageView()
    private let initialAvatarURL: String
    private let initialCoverURL: String
    private let picker = CommunityImagePicker()
    private let removeDraftPhoto = UIButton(type: .system)
    private var bioSection: UIStackView?
    private let nameCount = CommunityUI.label("", size: 12, color: Theme.muted)
    private let bioCount = CommunityUI.label("", size: 12, color: Theme.muted)
    private var saveButton: UIButton!
    private var avatarData: Data?
    private var coverData: Data?
    private var saving = false
    private let accountID: String
    private let completingProfile: Bool
    var onCompleted: (() -> Void)?
    init(profile: Row, completingProfile: Bool = false) {
        self.completingProfile = completingProfile
        accountID = profile.text("id")
        initialAvatarURL = profile.text("avatar_url")
        initialCoverURL = profile.text("cover_url")
        super.init(nibName: nil, bundle: nil)
        title = completingProfile ? "Make it yours" : "Edit Profile"
        hidesBottomBarWhenPushed = true
        name.text = completingProfile ? "" : profile.text("display_name")
        bio.text = profile.text("bio")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        if completingProfile {
            isModalInPresentation = true
            navigationController?.isModalInPresentation = true
            navigationItem.hidesBackButton = true
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Sign out", style: .plain, target: self, action: #selector(leaveOnboarding))
            content.addArrangedSubview(CommunityUI.label("Add your name and a photo so your community can get to know you.", size: 16, color: Theme.muted))
        }
        content.spacing = 9
        configureContent(horizontal: 19, top: 18)
        if !completingProfile {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Bio", primaryAction: UIAction { [weak self] _ in
                guard let self else { return }; bioSection?.isHidden.toggle()
                if bioSection?.isHidden == false { bio.becomeFirstResponder() } else { bio.resignFirstResponder() }
            })
        }
        name.placeholder = "Please enter the name…"
        name.font = .systemFont(ofSize: 13)
        name.textContentType = .nickname
        name.autocapitalizationType = .words
        name.returnKeyType = .next
        name.accessibilityLabel = "Display name"
        name.delegate = self
        name.addTarget(self, action: #selector(updateCounts), for: .editingChanged)
        name.borderStyle = .none
        name.layer.cornerRadius = 10; name.layer.borderWidth = 0.5; name.layer.borderColor = UIColor.black.cgColor
        name.heightAnchor.constraint(equalToConstant: 70).isActive = true
        let inset = UIView(frame: CGRect(x: 0, y: 0, width: 18, height: 1)); name.leftView = inset; name.leftViewMode = .always
        bio.font = .systemFont(ofSize: 17)
        bio.backgroundColor = Theme.surface
        bio.textColor = Theme.text
        bio.layer.cornerRadius = 12; bio.layer.borderWidth = 0.5; bio.layer.borderColor = UIColor.black.cgColor
        bio.heightAnchor.constraint(equalToConstant: 100).isActive = true
        bio.accessibilityLabel = "Bio"
        bio.textContainerInset = .init(top: 14, left: 10, bottom: 14, right: 10)
        bio.delegate = self
        avatar.contentMode = .scaleAspectFill
        avatar.backgroundColor = .white
        avatar.layer.borderWidth = 0.5; avatar.layer.borderColor = UIColor.black.cgColor
        avatar.layer.cornerRadius = 10
        avatar.clipsToBounds = true
        NSLayoutConstraint.activate([avatar.heightAnchor.constraint(equalToConstant: 100), avatar.widthAnchor.constraint(equalToConstant: 100)])
        avatar.load(initialAvatarURL)
        if initialAvatarURL.isEmpty { avatar.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .light)); avatar.contentMode = .center; avatar.tintColor = Theme.text }
        avatar.tintColor = Theme.text
        avatar.accessibilityLabel = "Change profile photo"
        avatar.accessibilityTraits = .button
        avatar.isUserInteractionEnabled = true
        avatar.isAccessibilityElement = true
        avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(choosePhoto)))
        let coverPanel = UIView(); coverPanel.backgroundColor = .white; coverPanel.layer.cornerRadius = 12; coverPanel.layer.borderWidth = 0.5; coverPanel.layer.borderColor = UIColor.black.cgColor; coverPanel.clipsToBounds = true
        coverPanel.heightAnchor.constraint(equalToConstant: 200).isActive = true
        coverImage.contentMode = .scaleAspectFill; coverImage.clipsToBounds = true; coverImage.isHidden = initialCoverURL.isEmpty
        coverImage.translatesAutoresizingMaskIntoConstraints = false; coverPanel.addSubview(coverImage)
        if !initialCoverURL.isEmpty { coverImage.load(initialCoverURL) }
        var coverStyle = UIButton.Configuration.plain(); coverStyle.title = "Change the background image"; coverStyle.image = UIImage(systemName: "photo.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 36)); coverStyle.imagePlacement = .top; coverStyle.imagePadding = 20
        coverStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 13); return result }
        coverStyle.baseForegroundColor = .black
        let changeCover = UIButton(configuration: coverStyle, primaryAction: UIAction { [weak self] _ in self?.chooseCover() })
        changeCover.backgroundColor = UIColor.white.withAlphaComponent(0.65)
        changeCover.translatesAutoresizingMaskIntoConstraints = false; coverPanel.addSubview(changeCover)
        NSLayoutConstraint.activate([coverImage.topAnchor.constraint(equalTo: coverPanel.topAnchor), coverImage.bottomAnchor.constraint(equalTo: coverPanel.bottomAnchor), coverImage.leadingAnchor.constraint(equalTo: coverPanel.leadingAnchor), coverImage.trailingAnchor.constraint(equalTo: coverPanel.trailingAnchor), changeCover.topAnchor.constraint(equalTo: coverPanel.topAnchor), changeCover.bottomAnchor.constraint(equalTo: coverPanel.bottomAnchor), changeCover.leadingAnchor.constraint(equalTo: coverPanel.leadingAnchor), changeCover.trailingAnchor.constraint(equalTo: coverPanel.trailingAnchor)])
        content.addArrangedSubview(coverPanel)
        content.addArrangedSubview(name); content.addArrangedSubview(nameCount)
        let photoBox = UIView(); photoBox.addSubview(avatar); avatar.translatesAutoresizingMaskIntoConstraints = false
        removeDraftPhoto.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal)
        removeDraftPhoto.tintColor = Theme.text; removeDraftPhoto.accessibilityLabel = "Remove selected photo"
        removeDraftPhoto.isHidden = true; removeDraftPhoto.translatesAutoresizingMaskIntoConstraints = false; photoBox.addSubview(removeDraftPhoto)
        removeDraftPhoto.addAction(UIAction { [weak self] _ in
            guard let self else { return }; avatarData = nil; avatar.load(initialAvatarURL); removeDraftPhoto.isHidden = true
            if initialAvatarURL.isEmpty { avatar.image = UIImage(systemName: "plus"); avatar.contentMode = .center; avatar.tintColor = Theme.text }
        }, for: .touchUpInside)
        NSLayoutConstraint.activate([photoBox.heightAnchor.constraint(equalToConstant: 100), avatar.leadingAnchor.constraint(equalTo: photoBox.leadingAnchor), avatar.topAnchor.constraint(equalTo: photoBox.topAnchor), removeDraftPhoto.topAnchor.constraint(equalTo: avatar.topAnchor, constant: 1), removeDraftPhoto.trailingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: -1), removeDraftPhoto.widthAnchor.constraint(equalToConstant: 30), removeDraftPhoto.heightAnchor.constraint(equalToConstant: 30)])
        content.addArrangedSubview(photoBox)
        let biography = CommunityUI.stack([CommunityUI.label("About you", size: 14, weight: .semibold), bio, bioCount], spacing: 8)
        biography.isHidden = !completingProfile; bioSection = biography; content.addArrangedSubview(biography)
        saveButton = CommunityUI.button(completingProfile ? "Continue" : "Save", primary: true) { [weak self] in self?.save() }
        saveButton.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 18, weight: .semibold); return result }
        saveButton.heightAnchor.constraint(equalToConstant: 60).isActive = true
        installBottomAccessory(saveButton, bottom: 16)
        updateCounts()
    }
    @objc private func leaveOnboarding() {
        guard !saving else { return }
        Task { await SessionStore.shared.logout(); dismiss(animated: true) }
    }
    override func reload() {
        guard !saving, SessionStore.shared.user?.text("id") == accountID else { refresh.endRefreshing(); return }
        let generation = beginLoad()
        loadTask = Task { [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            guard let profile = try? await APIClient.shared.call("profile.self"), accepts(generation), !saving else { return }
            if avatarData == nil {
                avatar.load(profile.text("avatar_url"))
                if profile.text("avatar_url").isEmpty { avatar.image = UIImage(systemName: "plus"); avatar.contentMode = .center; avatar.tintColor = Theme.text }
            }
            if coverData == nil { coverImage.isHidden = profile.text("cover_url").isEmpty; if !coverImage.isHidden { coverImage.load(profile.text("cover_url")) } }
        }
    }
    @objc private func chooseCover() {
        guard !saving, SessionStore.shared.user?.text("id") == accountID else { return }
        view.endEditing(true)
        picker.present(from: self) { [weak self] data, image in
            self?.coverData = data; self?.coverImage.load(nil); self?.coverImage.image = image; self?.coverImage.isHidden = false
        }
    }
    @objc private func choosePhoto() {
        guard !saving, SessionStore.shared.user?.text("id") == accountID else { return }
        view.endEditing(true)
        picker.present(from: self) { [weak self] data, image in
            self?.avatarData = data
            self?.avatar.load(nil)
            self?.avatar.image = image
            self?.avatar.contentMode = .scaleAspectFill; self?.removeDraftPhoto.isHidden = false
        }
    }
    @objc private func updateCounts() {
        let count = (name.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        let biographyCount = (bio.text ?? "").unicodeScalars.count
        nameCount.text = "\(count) / 80 characters"
        nameCount.textColor = count > 80 ? .systemRed : Theme.muted
        nameCount.isHidden = count <= 80
        bioCount.text = "\(biographyCount) / 500 characters"
        bioCount.textColor = biographyCount > 500 ? .systemRed : Theme.muted
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { bio.becomeFirstResponder(); return false }
    func textViewDidChange(_ textView: UITextView) { updateCounts() }
    override func invalidateContent() {
        avatarData = nil
        coverData = nil; coverImage.load(nil)
        name.text = ""
        bio.text = ""
        avatar.image = nil
        super.invalidateContent()
    }
    private func save() {
        guard !saving else { return }
        let displayName = (name.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !displayName.isEmpty else { showError(CommunityUI.error("Enter a display name.")); return }
        guard displayName.unicodeScalars.count <= 80 else { showError(CommunityUI.error("Use no more than 80 characters for your display name.")); return }
        let biography = bio.text ?? ""
        guard biography.unicodeScalars.count <= 500 else { showError(CommunityUI.error("Keep your bio within 500 characters.")); return }
        guard SessionStore.shared.user?.text("id") == accountID else { showError(CommunityUI.error("Sign in again to edit this profile.")); return }
        view.endEditing(true)
        saving = true
        content.isUserInteractionEnabled = false
        saveButton.isEnabled = false
        saveButton.configuration?.title = "Saving…"
        saveButton.configuration?.showsActivityIndicator = true
        let epoch = SessionStore.shared.generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                saving = false
                content.isUserInteractionEnabled = true
                saveButton.isEnabled = true
                saveButton.configuration?.title = completingProfile ? "Continue" : "Save"
                saveButton.configuration?.showsActivityIndicator = false
            }
            guard epoch == SessionStore.shared.generation else { return }
            do {
                var payload: Row = ["display_name": displayName, "bio": biography]
                if completingProfile { payload["complete_profile"] = true }
                if let data = avatarData {
                    let media = try await APIClient.shared.upload(data: data, mimeType: "image/jpeg", purpose: "avatar")
                    guard accountID == SessionStore.shared.user?.text("id") else { return }
                    payload["avatar_media_id"] = media.text("id")
                }
                if let data = coverData {
                    let media = try await APIClient.shared.upload(data: data, mimeType: "image/jpeg", purpose: "profile_cover")
                    guard accountID == SessionStore.shared.user?.text("id") else { return }
                    payload["cover_media_id"] = media.text("id")
                }
                let updatedProfile = try await APIClient.shared.call("profile.update", payload)
                guard accountID == SessionStore.shared.user?.text("id") else { return }
                SessionStore.shared.updateCurrentProfile(updatedProfile)
                avatarData = nil
                coverData = nil
                CommunityUI.notify()
                NotificationCenter.default.post(name: .messagesChanged, object: nil)
                guard viewIfLoaded?.window != nil, navigationController?.topViewController === self else { return }
                if completingProfile {
                    guard !SessionStore.shared.needsProfileCompletion else { throw CommunityUI.error("Your profile could not be completed. Try again.") }
                    onCompleted?()
                    return
                }
                let confirmation = UIAlertController(title: "Profile saved", message: "Your changes are now visible to the community.", preferredStyle: .alert)
                confirmation.addAction(UIAlertAction(title: "Done", style: .default) { [weak self] _ in self?.navigationController?.popViewController(animated: true) })
                present(confirmation, animated: true)
            } catch { showError(error) }
        }
    }
}

@MainActor
private final class MemberOptionsViewController: UIViewController {
    private let blocked: Bool
    private let blockAction: () -> Void
    private let reportAction: () -> Void
    private let accountGeneration = SessionStore.shared.generation
    private var sessionObserver: NSObjectProtocol?

    init(blocked: Bool, block: @escaping () -> Void, report: @escaping () -> Void) {
        self.blocked = blocked; blockAction = block; reportAction = report
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        view.accessibilityViewIsModal = true
        let panel = ReportPanelView()
        panel.isUserInteractionEnabled = true; panel.layer.cornerRadius = 20; panel.clipsToBounds = true
        let block = option(blocked ? "Unblock" : "Block", symbol: "minus.circle.fill", color: Theme.color(0xFF594F)) { [weak self] in
            guard let self else { return }; choose(blockAction)
        }
        let report = option("Report", symbol: "exclamationmark.circle.fill", color: Theme.yellow) { [weak self] in
            guard let self else { return }; choose(reportAction)
        }
        let choices = CommunityUI.stack([block, report], axis: .horizontal, spacing: 24)
        choices.distribution = .fillEqually
        choices.translatesAutoresizingMaskIntoConstraints = false; panel.addSubview(choices)
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)), for: .normal)
        close.tintColor = .black; close.backgroundColor = .white; close.layer.cornerRadius = 22
        close.accessibilityLabel = "Close member options"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        let body = CommunityUI.stack([panel, close], spacing: 14); body.alignment = .center
        body.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(body)
        let width = panel.widthAnchor.constraint(equalToConstant: 300); width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            body.centerXAnchor.constraint(equalTo: view.centerXAnchor), body.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            body.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24), body.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            width, panel.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -48),
            choices.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 36), choices.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -36), choices.topAnchor.constraint(equalTo: panel.topAnchor, constant: 34), choices.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -30),
            close.widthAnchor.constraint(equalToConstant: 44), close.heightAnchor.constraint(equalToConstant: 44)
        ])
        sessionObserver = NotificationCenter.default.addObserver(forName: .sessionChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.accountGeneration != SessionStore.shared.generation else { return }
                self.dismiss(animated: false)
            }
        }
    }
    private func option(_ title: String, symbol: String, color: UIColor, action: @escaping () -> Void) -> UIButton {
        var style = UIButton.Configuration.filled()
        style.title = title; style.baseBackgroundColor = .black; style.baseForegroundColor = .white
        style.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 31, weight: .regular))?.withTintColor(color, renderingMode: .alwaysOriginal)
        style.imagePlacement = .top; style.imagePadding = 14; style.cornerStyle = .fixed
        style.background.cornerRadius = 14; style.contentInsets = .init(top: 10, leading: 8, bottom: 10, trailing: 8)
        style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = .systemFont(ofSize: 16, weight: .medium); return result }
        let button = UIButton(configuration: style, primaryAction: UIAction { _ in action() })
        button.heightAnchor.constraint(equalToConstant: 80).isActive = true
        return button
    }
    private func choose(_ action: @escaping () -> Void) {
        guard accountGeneration == SessionStore.shared.generation else { dismiss(animated: false); return }
        let generation = accountGeneration
        dismiss(animated: true) {
            guard generation == SessionStore.shared.generation else { return }
            action()
        }
    }
    deinit { if let sessionObserver { NotificationCenter.default.removeObserver(sessionObserver) } }
}

private final class ProfileCoverHeader: UIView {
    init(profile: Row, own: Bool, edit: @escaping () -> Void, settings: @escaping () -> Void, options: @escaping () -> Void, follow: @escaping () -> Void, message: @escaping () -> Void, relation: @escaping (String) -> Void) {
        super.init(frame: .zero)
        let cover = UIView(); cover.clipsToBounds = true
        let wash = PrototypeBackgroundView(frame: .zero)
        wash.translatesAutoresizingMaskIntoConstraints = false; cover.addSubview(wash)
        NSLayoutConstraint.activate([wash.leadingAnchor.constraint(equalTo: cover.leadingAnchor), wash.trailingAnchor.constraint(equalTo: cover.trailingAnchor), wash.topAnchor.constraint(equalTo: cover.topAnchor), wash.bottomAnchor.constraint(equalTo: cover.bottomAnchor)])
        if !profile.text("cover_url").isEmpty {
            let photo = RemoteImageView(); photo.contentMode = .scaleAspectFill; photo.clipsToBounds = true
            photo.translatesAutoresizingMaskIntoConstraints = false; cover.addSubview(photo)
            NSLayoutConstraint.activate([photo.leadingAnchor.constraint(equalTo: cover.leadingAnchor), photo.trailingAnchor.constraint(equalTo: cover.trailingAnchor), photo.topAnchor.constraint(equalTo: cover.topAnchor), photo.bottomAnchor.constraint(equalTo: cover.bottomAnchor)])
            photo.load(profile.text("cover_url"))
        } else {
            let figure = UIImageView(image: UIImage(systemName: "figure.yoga")); figure.tintColor = Theme.purple.withAlphaComponent(0.40); figure.contentMode = .scaleAspectFit
            figure.translatesAutoresizingMaskIntoConstraints = false; cover.addSubview(figure)
            NSLayoutConstraint.activate([figure.widthAnchor.constraint(equalToConstant: 190), figure.heightAnchor.constraint(equalToConstant: 190), figure.centerXAnchor.constraint(equalTo: cover.centerXAnchor), figure.centerYAnchor.constraint(equalTo: cover.centerYAnchor, constant: 12)])
        }
        cover.translatesAutoresizingMaskIntoConstraints = false; addSubview(cover)
        let panel = UIView(); panel.backgroundColor = .white; panel.layer.cornerRadius = 28; panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        panel.translatesAutoresizingMaskIntoConstraints = false; addSubview(panel)
        let avatar = CommunityUI.avatar(profile.text("avatar_url"), size: own ? 100 : 80)
        avatar.layer.borderWidth = 0; avatar.layer.borderColor = UIColor.white.cgColor
        avatar.translatesAutoresizingMaskIntoConstraints = false; addSubview(avatar)
        if own { avatar.isUserInteractionEnabled = true; avatar.addGestureRecognizer(CommunityTap(edit)); avatar.accessibilityLabel = "Edit profile photo"; avatar.isAccessibilityElement = true; avatar.accessibilityTraits = .button }
        let name = CommunityUI.label(profile.text("display_name").isEmpty ? "Member" : profile.text("display_name"), size: own ? 26 : 17, weight: .bold)
        let id = CommunityUI.label("@" + String(profile.text("id").prefix(8)), size: 14, color: Theme.muted)
        name.numberOfLines = 1; name.adjustsFontSizeToFitWidth = true; name.minimumScaleFactor = 0.7
        id.numberOfLines = 1; id.setContentCompressionResistancePriority(.required, for: .horizontal)
        let names = CommunityUI.stack(own ? [name, id, UIView()] : [name, id], axis: own ? .horizontal : .vertical, spacing: own ? 16 : 8)
        names.alignment = own ? .firstBaseline : .leading
        let counts = CommunityUI.stack([
            countButton("Follow", count: profile.number("following_count"), color: Theme.purple) { relation("following") },
            countButton("Followers", count: profile.number("follower_count"), color: Theme.color(0xB7CE00)) { relation("followers") }, UIView()
        ], axis: .horizontal, spacing: 18)
        counts.alignment = .center
        let information = CommunityUI.stack(own ? [names, counts] : [names], spacing: 5)
        if own, !profile.text("bio").isEmpty { information.addArrangedSubview(CommunityUI.label(profile.text("bio"), size: 13, color: Theme.muted)) }
        let memberDetails = CommunityUI.stack(spacing: 18)
        if !own {
            if !profile.text("bio").isEmpty { memberDetails.addArrangedSubview(CommunityUI.label(profile.text("bio"), size: 13, color: Theme.muted)) }
            let followButton = actionButton(profile.flag("following") ? "Following" : "+ Follow", color: Theme.color(0xD9B6FC), action: follow)
            let chatButton = actionButton("Chatting", color: Theme.color(0xF4FCC2), action: message)
            chatButton.configuration?.image = UIImage(systemName: "bubble.left")
            chatButton.configuration?.imagePadding = 8
            let actions = CommunityUI.stack([followButton, chatButton], axis: .horizontal, spacing: 12); actions.distribution = .fillEqually
            memberDetails.addArrangedSubview(actions)
        }
        information.translatesAutoresizingMaskIntoConstraints = false; panel.addSubview(information)
        if !own {
            memberDetails.translatesAutoresizingMaskIntoConstraints = false; panel.addSubview(memberDetails)
            NSLayoutConstraint.activate([memberDetails.topAnchor.constraint(equalTo: information.bottomAnchor, constant: 16), memberDetails.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18), memberDetails.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -18)])
            if profile.flag("following") {
                let badge = actionButton("Followed", color: .white, action: follow)
                badge.translatesAutoresizingMaskIntoConstraints = false; cover.addSubview(badge)
                NSLayoutConstraint.activate([badge.leadingAnchor.constraint(equalTo: cover.leadingAnchor, constant: 22), badge.bottomAnchor.constraint(equalTo: cover.bottomAnchor, constant: -52), badge.widthAnchor.constraint(equalToConstant: 160)])
            }
        }
        let trailingControl = roundButton(own ? "gearshape.fill" : "ellipsis", label: own ? "Settings" : "Member options", action: own ? settings : options)
        trailingControl.translatesAutoresizingMaskIntoConstraints = false; cover.addSubview(trailingControl)
        NSLayoutConstraint.activate([
            cover.topAnchor.constraint(equalTo: topAnchor), cover.centerXAnchor.constraint(equalTo: centerXAnchor), cover.widthAnchor.constraint(equalTo: widthAnchor, constant: 36), cover.heightAnchor.constraint(equalTo: cover.widthAnchor, multiplier: own ? 0.918 : 1.28),
            panel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -18), panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 18), panel.topAnchor.constraint(equalTo: cover.bottomAnchor, constant: -18), panel.bottomAnchor.constraint(equalTo: bottomAnchor),
            avatar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), avatar.centerYAnchor.constraint(equalTo: panel.topAnchor, constant: own ? 0 : 24),
            information.topAnchor.constraint(equalTo: panel.topAnchor, constant: own ? 55 : 12), information.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: own ? 23 : 105), information.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -18), (own ? information.bottomAnchor : memberDetails.bottomAnchor).constraint(equalTo: panel.bottomAnchor, constant: -10),
            trailingControl.topAnchor.constraint(equalTo: cover.topAnchor, constant: 64), trailingControl.trailingAnchor.constraint(equalTo: cover.trailingAnchor, constant: -18)
        ])
        if own {
            let change = actionButton("Edit", color: Theme.color(0xF5F93C), action: edit)
            change.configuration?.image = UIImage(systemName: "pencil.line", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20))
            change.configuration?.imagePadding = 8
            change.configuration?.cornerStyle = .fixed
            change.configuration?.background.cornerRadius = 0
            change.configuration?.baseBackgroundColor = .clear
            change.backgroundColor = Theme.color(0xF5F93C)
            if let diagonal = change as? PrototypeCornerButton { diagonal.prototypeCorners = [.bottomLeft, .topRight]; diagonal.prototypeRadius = 24 }
            change.layer.cornerRadius = 24
            change.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMinYCorner]
            change.clipsToBounds = true
            change.translatesAutoresizingMaskIntoConstraints = false; panel.addSubview(change)
            NSLayoutConstraint.activate([change.trailingAnchor.constraint(equalTo: panel.trailingAnchor), change.topAnchor.constraint(equalTo: panel.topAnchor), change.widthAnchor.constraint(equalToConstant: 112), change.heightAnchor.constraint(equalToConstant: 42)])
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    private func countButton(_ title: String, count: Int, color: UIColor, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        let text = NSMutableAttributedString(string: title + "  ", attributes: [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: Theme.muted])
        text.append(NSAttributedString(string: String(count), attributes: [.font: UIFont.systemFont(ofSize: 17, weight: .bold), .foregroundColor: color]))
        button.setAttributedTitle(text, for: .normal); button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        return button
    }
    private func actionButton(_ title: String, color: UIColor, action: @escaping () -> Void) -> UIButton {
        var style = UIButton.Configuration.filled(); style.title = title; style.baseBackgroundColor = color; style.baseForegroundColor = Theme.text; style.cornerStyle = .capsule
        style.contentInsets = .init(top: 13, leading: 16, bottom: 13, trailing: 16)
        let button = PrototypeCornerButton(configuration: style, primaryAction: UIAction { _ in action() }); button.prototypeCorners = []; button.heightAnchor.constraint(greaterThanOrEqualToConstant: title == "Edit" ? 42 : 46).isActive = true
        return button
    }
    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system); button.setImage(symbol == "chevron.left" ? UIImage(named: "NavigationBack") : UIImage(systemName: symbol == "ellipsis" ? "ellipsis.circle" : symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: symbol == "gearshape.fill" ? 25 : 23, weight: .regular)), for: .normal)
        button.tintColor = symbol == "gearshape.fill" ? .white : .black; button.backgroundColor = .clear; button.layer.cornerRadius = 22
        button.accessibilityLabel = label; button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 44), button.heightAnchor.constraint(equalToConstant: 44)])
        return button
    }
}

@MainActor
private final class ProfileShortcutCard: UIButton {
    private let gradient = CAGradientLayer()
    init(title: String, subtitle: String, artwork: String, colors: [UIColor], compact: Bool, action: @escaping () -> Void) {
        super.init(frame: .zero)
        clipsToBounds = true; layer.cornerRadius = compact ? 12 : 24
        gradient.colors = colors.map(\.cgColor); gradient.startPoint = .zero; gradient.endPoint = CGPoint(x: 1, y: 0.6); layer.insertSublayer(gradient, at: 0)
        let heading = UI.label(title, size: compact ? 19 : 23, weight: .heavy)
        heading.textColor = compact ? Theme.text : artwork == "ProfileCheckInArtwork" ? Theme.color(0xDA9C2A) : Theme.color(0xA526C4)
        heading.adjustsFontSizeToFitWidth = true; heading.minimumScaleFactor = 0.7; heading.numberOfLines = 1
        let caption = UI.label(subtitle, size: compact ? 14 : 16, weight: compact ? .regular : .heavy)
        caption.textColor = compact ? Theme.color(0xA06BD0) : heading.textColor
        let icon = UIImageView(image: UIImage(named: artwork)?.withRenderingMode(.alwaysOriginal))
        icon.contentMode = .scaleAspectFit; icon.isAccessibilityElement = false
        [heading, caption, icon].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; addSubview($0) }
        heightAnchor.constraint(equalTo: widthAnchor, multiplier: compact ? 0.167 : 1.17).isActive = true
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: topAnchor, constant: compact ? 10 : 20), heading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: compact ? 103 : 14), heading.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            caption.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 5), caption.leadingAnchor.constraint(equalTo: heading.leadingAnchor)
        ])
        if compact {
            NSLayoutConstraint.activate([icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), icon.centerYAnchor.constraint(equalTo: centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 85), icon.heightAnchor.constraint(equalToConstant: 68)])
            let arrow = UIImageView(image: UIImage(systemName: "arrow.right.square.fill")); arrow.tintColor = .black; arrow.translatesAutoresizingMaskIntoConstraints = false; addSubview(arrow)
            NSLayoutConstraint.activate([arrow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18), arrow.centerYAnchor.constraint(equalTo: centerYAnchor), arrow.widthAnchor.constraint(equalToConstant: 25), arrow.heightAnchor.constraint(equalToConstant: 25), heading.trailingAnchor.constraint(lessThanOrEqualTo: arrow.leadingAnchor, constant: -8)])
        } else {
            caption.textColor = .white; caption.backgroundColor = heading.textColor
            caption.textAlignment = .center; caption.layer.cornerRadius = 14; caption.clipsToBounds = true
            NSLayoutConstraint.activate([caption.widthAnchor.constraint(equalToConstant: 55), caption.heightAnchor.constraint(equalToConstant: 28), icon.trailingAnchor.constraint(equalTo: trailingAnchor), icon.bottomAnchor.constraint(equalTo: bottomAnchor), icon.widthAnchor.constraint(equalToConstant: 119), icon.heightAnchor.constraint(equalToConstant: 122)])
        }
        accessibilityLabel = title + ", " + subtitle; addAction(UIAction { _ in action() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() { super.layoutSubviews(); gradient.frame = bounds }
}
