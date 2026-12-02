import UIKit

@MainActor
class CommunityFeedController: CommunityScreen, UISearchBarDelegate {
    var feedKind = "all"
    var feedFilter = "popular"
    var authorID: String?
    var showsFilters = true
    var showsHomeHeader = false
    private var rows: [Row] = []
    private var courses: [Row] = []
    private var courseError: String?
    private var nextCursor: String?
    private var query = ""
    private let searchBar = UISearchBar()
    private var searchVisible = false

    override func viewDidLoad() {
        super.viewDidLoad()
        searchBar.placeholder = "Search the community"
        searchBar.searchBarStyle = .minimal
        searchBar.delegate = self
        searchBar.showsCancelButton = true
        definesPresentationContext = true
        if showsHomeHeader {
            hidesNavigationBar = true
            configureContent(horizontal: 0, top: 0, fullBleed: true)
            view.backgroundColor = Theme.homeBackground
            scrollView.backgroundColor = Theme.homeBackground
            content.spacing = 20
        } else {
            if showsFilters { hidesNavigationBar = true; configureContent(horizontal: 20, top: 0) }
            else { navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "magnifyingglass"), style: .plain, target: self, action: #selector(toggleSearch)) }
        }
    }
    override func invalidateContent() {
        super.invalidateContent()
        rows = []; courses = []; nextCursor = nil; courseError = nil
        if showsFilters && !SessionStore.shared.isSignedIn && feedFilter == "following" { feedFilter = "popular" }
    }
    override func reload() { loadPage(append: false) }

    private func loadPage(append: Bool) {
        if ["following", "saved", "liked", "mine"].contains(feedFilter), !SessionStore.shared.isSignedIn {
            refresh.endRefreshing(); signInPrompt(); return
        }
        let generation = beginLoad()
        var payload: Row = ["kind": feedKind, "filter": feedFilter]
        if let authorID { payload["author_id"] = authorID }
        if append, let nextCursor { payload["cursor"] = nextCursor }
        if !query.isEmpty { payload["query"] = query }
        if rows.isEmpty { render(loading: true) }
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let response = try await APIClient.shared.call("feed.list", payload)
                guard accepts(generation) else { return }
                rows = append ? rows + response.rows("items") : response.rows("items")
                nextCursor = response.text("next_cursor").isEmpty ? nil : response.text("next_cursor")
                // Feed content can render while the independently managed class list loads.
                render()
                if showsHomeHeader {
                    // The session's avatar URL is short-lived; renew it whenever
                    // rebuilding the hero, including pagination after a long visit.
                    async let currentProfile = refreshedHomeProfile()
                    if !append {
                        do {
                            let response = try await APIClient.shared.call("courses.list", [:])
                            guard accepts(generation) else { return }
                            courses = response.rows("items"); courseError = nil
                        } catch {
                            guard accepts(generation) else { return }
                            courses = []; courseError = error.localizedDescription
                        }
                    }
                    let updatedProfile = await currentProfile
                    guard accepts(generation) else { return }
                    if let updatedProfile { SessionStore.shared.updateCurrentProfile(updatedProfile) }
                    render()
                }
            } catch { if accepts(generation) { if append { showError(error) } else { failed(error) } } }
        }
    }
    private func refreshedHomeProfile() async -> Row? {
        guard SessionStore.shared.isSignedIn else { return nil }
        return try? await APIClient.shared.call("profile.self")
    }
    private func add(_ child: UIView) {
        content.addArrangedSubview(showsHomeHeader ? CommunityUI.inset(child) : child)
    }
    private func render(loading: Bool = false) {
        clearContent()
        if showsHomeHeader && !searchVisible {
            let hero = HomeHeroView(imageURL: rows.first?.text("thumbnail_url").nonEmpty ?? courses.first?.text("thumbnail_url").nonEmpty,
                                    course: courses.first, courseError: courseError, search: { [weak self] in self?.toggleSearch() },
                                    profile: { [weak self] in self?.push(ProfileViewController()) },
                                    openClass: { [weak self] in
                guard let self else { return }
                if let id = courses.first?.text("id"), !id.isEmpty { push(CourseDetailViewController(courseID: id)) }
                else { push(CoursesViewController()) }
            })
            content.addArrangedSubview(hero)
        }
        if searchVisible {
            if showsHomeHeader {
                let safeTop = UIView()
                safeTop.heightAnchor.constraint(equalToConstant: view.safeAreaInsets.top + 8).isActive = true
                content.addArrangedSubview(safeTop)
            }
            searchBar.text = query.isEmpty ? searchBar.text : query
            add(searchBar)
        }
        if showsFilters { add(filterHeader()) }
        if loading { empty("Loading…", compact: showsHomeHeader); return }
        if rows.isEmpty {
            let collection = feedFilter == "liked" ? "liked" : feedFilter == "saved" ? "saved" : nil
            let emptyTitle = collection.map { "No \($0) posts yet" } ?? "No content"
            let emptyDetail = collection.map { "Photos and videos you \($0 == "liked" ? "like" : "save") will appear here." } ?? "Published posts will appear here. Pull to refresh."
            empty(query.isEmpty ? emptyTitle : "No results", detail: query.isEmpty ? emptyDetail : "Try another search.", compact: showsHomeHeader)
        }
        for row in rows {
            if showsHomeHeader {
                add(HomeVideoRow(row: row) { [weak self] in self?.push(VideoDetailViewController(videoID: row.text("id"))) })
            } else {
                add(CommunityPostCard(row: row) { [weak self] action, source in
                    guard let self else { return }
                    CommunityPostActions.handle(action, row: row, source: source, owner: self) { [weak self] in self?.reload() }
                })
            }
        }
        if nextCursor != nil { add(CommunityUI.button("Load more", symbol: "arrow.down") { [weak self] in self?.loadPage(append: true) }) }
    }
    private func filterHeader() -> UIView {
        let order = showsHomeHeader ? [("Following", "following"), ("Popular", "popular")] : [("Popular", "popular"), ("Following", "following")]
        let stack = CommunityUI.stack(axis: .horizontal, spacing: showsHomeHeader ? 21 : 20)
        for (title, value) in order {
            var configuration = UIButton.Configuration.plain()
            configuration.title = title
            configuration.baseForegroundColor = feedFilter == value ? .black : Theme.color(0x7D7D7D)
            configuration.baseBackgroundColor = showsHomeHeader ? (feedFilter == value ? Theme.yellow : Theme.color(0xD6D6D6)) : .clear
            configuration.background.backgroundColor = configuration.baseBackgroundColor
            configuration.background.cornerRadius = showsHomeHeader ? 8 : 0
            configuration.contentInsets = .init(top: showsHomeHeader ? 5 : 7, leading: showsHomeHeader ? 9 : 0, bottom: showsHomeHeader ? 5 : 7, trailing: showsHomeHeader ? 9 : 0)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [showsHomeHeader] incoming in
                var result = incoming
                result.font = showsHomeHeader ? UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 17, weight: .medium)) : Theme.displayFont(size: 22)
                return result
            }
            let button = PrototypeCornerButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                if value == "following" && !SessionStore.shared.isSignedIn {
                    requireLogin { [weak self] in self?.feedFilter = value; self?.reload() }; return
                }
                feedFilter = value; reload()
            })
            if showsHomeHeader {
                button.configuration?.background.cornerRadius = 0
                button.layer.cornerRadius = 12; button.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMaxYCorner]; button.clipsToBounds = true
            }
            if !showsHomeHeader {
                button.prototypeCorners = []
                button.layer.shadowColor = UIColor.white.cgColor; button.layer.shadowOffset = CGSize(width: -2, height: 3)
                button.layer.shadowRadius = 0; button.layer.shadowOpacity = 1
            }
            button.accessibilityTraits = feedFilter == value ? [.button, .selected] : .button
            stack.addArrangedSubview(button)
        }
        stack.addArrangedSubview(UIView())
        if !showsHomeHeader { stack.addArrangedSubview(CommunityUI.icon("magnifyingglass", label: "Search") { [weak self] in self?.toggleSearch() }) }
        stack.alignment = .center
        return stack
    }
    @objc private func toggleSearch() {
        searchVisible.toggle(); render()
        if searchVisible { searchBar.becomeFirstResponder() } else { searchBar.resignFirstResponder() }
    }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        query = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        searchBar.resignFirstResponder(); reload()
    }
    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        query = ""; searchBar.text = ""; searchVisible = false; searchBar.resignFirstResponder(); reload()
    }
}

private extension String { var nonEmpty: String? { isEmpty ? nil : self } }

@MainActor
private final class HomeHeroView: UIView {
    private let shade = CAGradientLayer()
    private let photo = RemoteImageView()
    init(imageURL: String?, course: Row?, courseError: String?, search: @escaping () -> Void, profile: @escaping () -> Void, openClass: @escaping () -> Void) {
        super.init(frame: .zero)
        let header = UIView()
        header.backgroundColor = Theme.lavender
        photo.load(imageURL); photo.contentMode = .scaleAspectFill; photo.clipsToBounds = true
        if imageURL == nil { photo.image = UIImage(named: "BrandLogo"); photo.contentMode = .scaleAspectFit }
        header.addSubview(photo); photo.translatesAutoresizingMaskIntoConstraints = false
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.10).cgColor]
        shade.locations = [0.2, 1]
        photo.layer.addSublayer(shade)
        addSubview(header); header.translatesAutoresizingMaskIntoConstraints = false
        let avatar = CommunityUI.avatar(SessionStore.shared.user?.text("avatar_url"), size: 44)
        avatar.layer.borderColor = UIColor.white.cgColor; avatar.layer.borderWidth = 2
        avatar.isUserInteractionEnabled = true; avatar.addGestureRecognizer(CommunityTap(profile))
        avatar.accessibilityLabel = "My profile"; avatar.isAccessibilityElement = true; avatar.accessibilityTraits = .button
        let searchButton = CommunityUI.icon("magnifyingglass", label: "Search", action: search)
        searchButton.backgroundColor = .white; searchButton.layer.cornerRadius = 22
        searchButton.configuration?.background.backgroundColor = .white; searchButton.configuration?.cornerStyle = .capsule; searchButton.clipsToBounds = true
        searchButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        searchButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let title = CommunityUI.displayTitle("Yoga Community", size: 35)
        title.font = UIFont(name: "Merienda-Bold", size: 36)
        title.textColor = .white; title.textAlignment = .center; title.layer.shadowOpacity = 0
        let subtitle = CommunityUI.label("Practice, share, and grow together", size: 16, color: .white)
        subtitle.font = UIFont(name: "Lobster-Regular", size: 17); subtitle.textAlignment = .center
        [avatar, searchButton, title, subtitle].forEach { header.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        let cover = CommunityUI.avatar(course?.text("thumbnail_url"), size: 62)
        cover.layer.cornerRadius = 10; cover.layer.borderColor = UIColor.black.cgColor; cover.layer.borderWidth = 1
        if course == nil { cover.image = UIImage(systemName: "figure.yoga"); cover.contentMode = .scaleAspectFit }
        let flowTitle = CommunityUI.label("Today's Flow", size: 19, weight: .semibold)
        let flowDescription = CommunityUI.label(course?.text("title") ?? (courseError == nil ? "Explore free classes" : "Classes could not refresh"), size: 12, color: Theme.muted)
        flowDescription.numberOfLines = 1
        let information = CommunityUI.stack([flowTitle, flowDescription], spacing: 4)
        let open = CommunityUI.button(course == nil ? "Classes" : "View class", primary: true, action: openClass)
        open.configuration?.contentInsets = .init(top: 8, leading: 12, bottom: 8, trailing: 12)
        open.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 12, weight: .medium); return result }
        open.setContentHuggingPriority(.required, for: .horizontal)
        let flow = CommunityUI.stack([cover, information, open], axis: .horizontal, spacing: 10); flow.alignment = .center
        let card = UIView()
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialLight))
        blur.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(blur)
        let foreground = CommunityUI.inset(flow, horizontal: 8, vertical: 8)
        foreground.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(foreground)
        NSLayoutConstraint.activate([blur.leadingAnchor.constraint(equalTo: card.leadingAnchor), blur.trailingAnchor.constraint(equalTo: card.trailingAnchor), blur.topAnchor.constraint(equalTo: card.topAnchor), blur.bottomAnchor.constraint(equalTo: card.bottomAnchor), foreground.leadingAnchor.constraint(equalTo: card.leadingAnchor), foreground.trailingAnchor.constraint(equalTo: card.trailingAnchor), foreground.topAnchor.constraint(equalTo: card.topAnchor), foreground.bottomAnchor.constraint(equalTo: card.bottomAnchor)])
        card.backgroundColor = UIColor.white.withAlphaComponent(0.18); card.layer.cornerRadius = 12; blur.layer.cornerRadius = 12; blur.clipsToBounds = true
        card.layer.borderWidth = 1; card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor.black.cgColor; card.layer.shadowOpacity = 0.08; card.layer.shadowOffset = CGSize(width: 0, height: 3); card.layer.shadowRadius = 8
        addSubview(card); card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor), header.heightAnchor.constraint(equalTo: header.widthAnchor, multiplier: 0.5 * 860 / 390),
            photo.topAnchor.constraint(equalTo: header.topAnchor), photo.bottomAnchor.constraint(equalTo: header.bottomAnchor), photo.leadingAnchor.constraint(equalTo: header.leadingAnchor), photo.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            avatar.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 8), avatar.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            searchButton.centerYAnchor.constraint(equalTo: avatar.centerYAnchor), searchButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            subtitle.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -35), subtitle.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20), subtitle.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
            title.bottomAnchor.constraint(equalTo: subtitle.topAnchor, constant: -10), title.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16), title.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            card.topAnchor.constraint(equalTo: header.bottomAnchor, constant: -15), card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), card.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() { super.layoutSubviews(); shade.frame = photo.bounds }
}

@MainActor
private final class HomeVideoRow: UIView {
    private let wash = CAGradientLayer()
    init(row: Row, open: @escaping () -> Void) {
        super.init(frame: .zero)
        layer.cornerRadius = 20; clipsToBounds = true
        wash.colors = [Theme.color(0xD0A1FF).cgColor, Theme.color(0xF5D9D8).cgColor, Theme.paleYellow.cgColor]
        wash.startPoint = .zero; wash.endPoint = CGPoint(x: 1, y: 0.8); layer.insertSublayer(wash, at: 0)
        let author = row.object("author")
        let avatar = CommunityUI.avatar(author.text("avatar_url"), size: 54)
        avatar.layer.borderWidth = 2; avatar.layer.borderColor = UIColor.white.cgColor
        let avatarRing = UIView(); avatarRing.layer.cornerRadius = 33; avatarRing.layer.borderWidth = 1; avatarRing.layer.borderColor = UIColor.white.cgColor
        avatarRing.addSubview(avatar); avatar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([avatarRing.widthAnchor.constraint(equalToConstant: 66), avatarRing.heightAnchor.constraint(equalToConstant: 66), avatar.centerXAnchor.constraint(equalTo: avatarRing.centerXAnchor), avatar.centerYAnchor.constraint(equalTo: avatarRing.centerYAnchor)])
        let title = CommunityUI.label(author.text("display_name").isEmpty ? "Community video" : author.text("display_name"), size: 18, weight: .semibold)
        let caption = CommunityUI.label(row.text("body"), size: 13); caption.numberOfLines = 1
        let metadata = CommunityUI.label("\(row.number("like_count")) likes · \(row.number("comment_count")) comments", size: 11, color: Theme.color(0x5D4F65))
        let information = CommunityUI.stack([title, caption, metadata], spacing: 4)
        var watchStyle = UIButton.Configuration.plain(); watchStyle.title = "Watch video"
        watchStyle.baseForegroundColor = Theme.color(0x8C8C3C)
        watchStyle.contentInsets = .init(top: 2, leading: 8, bottom: 2, trailing: 8)
        watchStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in var result = incoming; result.font = UIFont.systemFont(ofSize: 11); return result }
        let watch = UIButton(configuration: watchStyle, primaryAction: UIAction { _ in open() })
        watch.accessibilityLabel = "Watch video"
        watch.backgroundColor = Theme.yellow; watch.layer.cornerRadius = 11
        watch.layer.borderWidth = 1; watch.layer.borderColor = Theme.color(0xB9BE36).cgColor
        watch.heightAnchor.constraint(equalToConstant: 23).isActive = true
        let actionColumn = CommunityUI.stack([UIView(), watch], spacing: 0)
        actionColumn.heightAnchor.constraint(equalToConstant: 66).isActive = true
        let stack = CommunityUI.stack([avatarRing, information, actionColumn], axis: .horizontal, spacing: 12); stack.alignment = .center
        let child = CommunityUI.inset(stack, horizontal: 12, vertical: 12)
        addSubview(child); child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([child.topAnchor.constraint(equalTo: topAnchor), child.bottomAnchor.constraint(equalTo: bottomAnchor), child.leadingAnchor.constraint(equalTo: leadingAnchor), child.trailingAnchor.constraint(equalTo: trailingAnchor)])
        addGestureRecognizer(CommunityTap(open)); accessibilityLabel = "Watch \(author.text("display_name"))'s video"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() { super.layoutSubviews(); wash.frame = bounds }
}

@MainActor
final class HomeViewController: CommunityFeedController {
    override func viewDidLoad() { feedKind = "video"; showsHomeHeader = true; title = "Home"; super.viewDidLoad() }
}
@MainActor
final class CommunityViewController: CommunityFeedController {
    override func viewDidLoad() { title = ""; super.viewDidLoad() }
}
@MainActor
final class SavedPostsViewController: CommunityFeedController {
    override func viewDidLoad() { title = "Saved posts"; feedKind = "all"; feedFilter = "saved"; showsFilters = false; super.viewDidLoad() }
}
@MainActor
final class LikedPostsViewController: CommunityFeedController {
    override func viewDidLoad() { title = "Liked posts"; feedKind = "all"; feedFilter = "liked"; showsFilters = false; super.viewDidLoad() }
}
@MainActor
final class AuthorPostsViewController: CommunityFeedController {
    init(userID: String, own: Bool) {
        super.init(nibName: nil, bundle: nil)
        authorID = userID; feedFilter = own ? "mine" : "popular"; showsFilters = false; title = own ? "My posts" : "Posts"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
