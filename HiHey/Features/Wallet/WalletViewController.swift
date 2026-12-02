import UIKit
import StoreKit

@MainActor
private final class WalletWashView: UIView {
    private let gradient = CAGradientLayer()
    override init(frame: CGRect) {
        super.init(frame: frame)
        gradient.colors = [UIColor(red: 0.82, green: 0.67, blue: 0.98, alpha: 1).cgColor,
                           UIColor(red: 0.99, green: 1, blue: 0.82, alpha: 1).cgColor,
                           UIColor.white.cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 0.9, y: 1)
        gradient.locations = [0, 0.42, 1]
        layer.addSublayer(gradient)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() { super.layoutSubviews(); gradient.frame = bounds }
}

@MainActor
private final class WalletDiamondView: UIView {
    private let prototypeGem = UIImage(named: "WalletGem")
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isUserInteractionEnabled = false }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ rect: CGRect) {
        if let prototypeGem {
            let scale = min(rect.width / prototypeGem.size.width, rect.height / prototypeGem.size.height)
            let size = CGSize(width: prototypeGem.size.width * scale, height: prototypeGem.size.height * scale)
            prototypeGem.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            return
        }
        let width = rect.width, height = rect.height
        let points = [CGPoint(x: width * 0.5, y: 0), CGPoint(x: width * 0.94, y: height * 0.24), CGPoint(x: width, y: height * 0.65), CGPoint(x: width * 0.52, y: height), CGPoint(x: 0, y: height * 0.68), CGPoint(x: width * 0.06, y: height * 0.23)]
        let center = CGPoint(x: width * 0.48, y: height * 0.48)
        let colors = [UIColor(red: 0.1, green: 0.76, blue: 0.7, alpha: 1), UIColor(red: 0.34, green: 0.94, blue: 0.84, alpha: 1), UIColor(red: 0.06, green: 0.64, blue: 0.61, alpha: 1), UIColor(red: 0.33, green: 0.9, blue: 0.82, alpha: 1), UIColor(red: 0.13, green: 0.8, blue: 0.74, alpha: 1), UIColor(red: 0.58, green: 1, blue: 0.89, alpha: 1)]
        for index in points.indices {
            let path = UIBezierPath(); path.move(to: center); path.addLine(to: points[index]); path.addLine(to: points[(index + 1) % points.count]); path.close()
            colors[index].setFill(); path.fill()
        }
        let glint = UIBezierPath(ovalIn: CGRect(x: width * 0.67, y: height * 0.17, width: max(3, width * 0.1), height: max(3, width * 0.1)))
        UIColor.white.withAlphaComponent(0.9).setFill(); glint.fill()
    }
}

@MainActor
private enum WalletUI {
    static let lavender = UIColor(red: 0.96, green: 0.92, blue: 0.99, alpha: 1)
    static let lemon = UIColor(red: 0.98, green: 1, blue: 0.39, alpha: 1)
    static func decorate(_ owner: UIViewController) {
        owner.view.backgroundColor = .white
        let wash = PrototypeBackgroundView(frame: .zero); wash.translatesAutoresizingMaskIntoConstraints = false
        owner.view.insertSubview(wash, at: 0)
        NSLayoutConstraint.activate([wash.topAnchor.constraint(equalTo: owner.view.topAnchor), wash.leadingAnchor.constraint(equalTo: owner.view.leadingAnchor), wash.trailingAnchor.constraint(equalTo: owner.view.trailingAnchor), wash.heightAnchor.constraint(equalToConstant: 480)])
        let appearance = UINavigationBarAppearance(); appearance.configureWithTransparentBackground(); appearance.titleTextAttributes = [.foregroundColor: Theme.text, .font: UIFont.systemFont(ofSize: 18, weight: .semibold)]
        owner.navigationItem.standardAppearance = appearance; owner.navigationItem.scrollEdgeAppearance = appearance
    }
    static func button(_ title: String, color: UIColor = .black, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title; configuration.baseBackgroundColor = color
        configuration.baseForegroundColor = color == .black ? .white : Theme.text
        configuration.cornerStyle = .capsule
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes; attributes.font = UIFont.systemFont(ofSize: 18, weight: .semibold); return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.heightAnchor.constraint(equalToConstant: 54).isActive = true
        return button
    }
    static func grid(_ items: [UIView], columns: Int, spacing: CGFloat) -> UIStackView {
        let grid = UIStackView(); grid.axis = .vertical; grid.spacing = spacing
        for start in stride(from: 0, to: items.count, by: columns) {
            let row = UIStackView(); row.axis = .horizontal; row.spacing = spacing; row.distribution = .fillEqually
            for offset in 0..<columns {
                let index = start + offset
                row.addArrangedSubview(index < items.count ? items[index] : UIView())
            }
            grid.addArrangedSubview(row)
        }
        return grid
    }
    static func scrollContent(in owner: UIViewController, bottom: NSLayoutYAxisAnchor) -> UIStackView {
        let scroll = UIScrollView(); scroll.translatesAutoresizingMaskIntoConstraints = false; scroll.alwaysBounceVertical = true
        let content = UIStackView(); content.axis = .vertical; content.spacing = 16; content.translatesAutoresizingMaskIntoConstraints = false
        owner.view.addSubview(scroll); scroll.addSubview(content)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: owner.view.safeAreaLayoutGuide.topAnchor), scroll.leadingAnchor.constraint(equalTo: owner.view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: owner.view.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottom),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20), content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16), content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24), content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
        return content
    }
}

@MainActor
private final class RechargePackageButton: UIButton {
    init(item: Row, price: String, selected: Bool, action: @escaping () -> Void) {
        super.init(frame: .zero)
        backgroundColor = WalletUI.lavender; layer.cornerRadius = 12
        layer.borderColor = Theme.purple.cgColor; layer.borderWidth = selected ? 2 : 0
        let amount = UI.label(NumberFormatter.localizedString(from: NSNumber(value: item.number("diamonds")), number: .decimal), size: 23, weight: .medium)
        amount.textAlignment = .center; amount.adjustsFontSizeToFitWidth = true; amount.minimumScaleFactor = 0.6
        let diamond = WalletDiamondView(frame: .zero); diamond.translatesAutoresizingMaskIntoConstraints = false
        let iconBox = UIView(); iconBox.addSubview(diamond)
        NSLayoutConstraint.activate([iconBox.heightAnchor.constraint(equalToConstant: 37), diamond.widthAnchor.constraint(equalToConstant: 23), diamond.heightAnchor.constraint(equalToConstant: 34), diamond.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor), diamond.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor)])
        let cost = UI.label(price, size: 13, weight: .medium); cost.textColor = .white; cost.textAlignment = .center; cost.backgroundColor = Theme.purple; cost.layer.cornerRadius = 13; cost.clipsToBounds = true; cost.adjustsFontSizeToFitWidth = true; cost.minimumScaleFactor = 0.65
        cost.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let stack = UIStackView(arrangedSubviews: [amount, iconBox, cost]); stack.axis = .vertical; stack.spacing = 7; stack.isUserInteractionEnabled = false; stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 120), stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), stack.topAnchor.constraint(equalTo: topAnchor, constant: 10), stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -10)])
        accessibilityLabel = "\(item.number("diamonds")) diamonds, \(price)"
        accessibilityTraits = selected ? [.button, .selected] : .button
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
final class WalletViewController: BaseViewController {
    private let balance = UI.label("—", size: 32, weight: .heavy)
    private let status = UI.label("Loading wallet…", size: 13)
    private let packages = UIStackView()
    private var continueButton: UIButton!
    private var retryButton: UIButton!
    private var catalog: [Row] = []
    private var products: [String: SKProduct] = [:]
    private var selectedID: String?
    private var buying = false
    private var fetchTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad(); title = "Recharge"; hidesBottomBarWhenPushed = true; WalletUI.decorate(self)
        continueButton = WalletUI.button("Continue") { [weak self] in self?.buySelected() }; continueButton.isEnabled = false
        continueButton.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(continueButton)
        NSLayoutConstraint.activate([continueButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20), continueButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20), continueButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)])
        let content = WalletUI.scrollContent(in: self, bottom: continueButton.topAnchor)
        let card = UIView(); card.backgroundColor = WalletUI.lemon; card.layer.cornerRadius = 30
        let copy = UIStackView(arrangedSubviews: [UI.label("My diamonds:", size: 18), balance]); copy.axis = .vertical; copy.spacing = 9; copy.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(copy)
        let decoration = UIImageView(image: UIImage(named: "WalletBag")); decoration.contentMode = .scaleAspectFit; decoration.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(decoration)
        NSLayoutConstraint.activate([card.heightAnchor.constraint(equalToConstant: 100), copy.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 25), copy.centerYAnchor.constraint(equalTo: card.centerYAnchor), decoration.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -15), decoration.bottomAnchor.constraint(equalTo: card.bottomAnchor), decoration.widthAnchor.constraint(equalToConstant: 89), decoration.heightAnchor.constraint(equalToConstant: 92), copy.trailingAnchor.constraint(lessThanOrEqualTo: decoration.leadingAnchor, constant: -12)])
        content.addArrangedSubview(card)
        let explanation = UI.label("Diamonds can be used to post videos.", size: 13); explanation.textAlignment = .center; content.addArrangedSubview(explanation)
        let panel = UIView(); panel.backgroundColor = .white; panel.layer.cornerRadius = 24
        packages.axis = .vertical; packages.spacing = 12; packages.translatesAutoresizingMaskIntoConstraints = false; panel.addSubview(packages)
        NSLayoutConstraint.activate([packages.topAnchor.constraint(equalTo: panel.topAnchor, constant: 20), packages.leadingAnchor.constraint(equalTo: panel.leadingAnchor), packages.trailingAnchor.constraint(equalTo: panel.trailingAnchor), packages.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -8)])
        content.addArrangedSubview(panel)
        status.textAlignment = .center; status.textColor = Theme.muted; content.addArrangedSubview(status)
        retryButton = CommunityUI.button("Retry pending purchases", symbol: "arrow.clockwise") { [weak self] in
            guard let self else { return }; self.retryButton.isEnabled = false
            Task { await PurchaseCoordinator.shared.recover(allowReceiptRefresh: true); self.retryButton.isEnabled = true; self.reload() }
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: [
            UIAction(title: "Retry pending purchases", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.retryButton.sendActions(for: .touchUpInside) },
            UIAction(title: "Transaction history", image: UIImage(systemName: "clock")) { [weak self] _ in self?.navigationController?.pushViewController(WalletHistoryViewController(), animated: true) },
            UIAction(title: "Refresh packages", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.reload() }
        ]))
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .contentChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(accountChanged), name: .sessionChanged, object: nil)
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    @objc private func accountChanged() {
        fetchTask?.cancel(); catalog = []; products = [:]; selectedID = nil; buying = false; balance.text = "—"; renderPackages()
        if !SessionStore.shared.isSignedIn { navigationController?.popToRootViewController(animated: false) } else { reload() }
    }
    @objc private func reload() {
        fetchTask?.cancel()
        fetchTask = Task { await fetch() }
    }
    private func fetch() async {
        let epoch = SessionStore.shared.generation
        balance.text = "—"; catalog = []; products = [:]; renderPackages(); status.text = "Loading wallet…"
        do {
            let wallet = try await APIClient.shared.call("wallet.get")
            try Task.checkCancellation(); guard epoch == SessionStore.shared.generation else { return }
            balance.text = NumberFormatter.localizedString(from: NSNumber(value: wallet.number("balance")), number: .decimal)
            catalog = try await APIClient.shared.list("wallet.products")
            try Task.checkCancellation(); guard epoch == SessionStore.shared.generation else { return }
            if !catalog.contains(where: { $0.text("product_id") == selectedID }) { selectedID = catalog.first?.text("product_id") }
            if !buying { status.text = "Apple confirms the final price before payment." }
            renderPackages()
            // Keep the catalog visible while StoreKit loads localized prices.
            // Product verification and delivery readiness still gate payment.
            let loaded = (try? await PurchaseCoordinator.shared.products(for: catalog.map { $0.text("product_id") })) ?? []
            try Task.checkCancellation(); guard epoch == SessionStore.shared.generation else { return }
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.productIdentifier, $0) })
            renderPackages()
        } catch {
            guard !(error is CancellationError), epoch == SessionStore.shared.generation else { return }
            products = [:]; status.text = error.localizedDescription; renderPackages()
        }
    }
    private func renderPackages() {
        packages.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let buttons = catalog.map { item in
            RechargePackageButton(item: item, price: displayedPrice(for: item), selected: selectedID == item.text("product_id")) { [weak self] in
                guard let self, !self.buying else { return }
                self.selectedID = item.text("product_id"); self.renderPackages()
            }
        }
        if !buttons.isEmpty { packages.addArrangedSubview(WalletUI.grid(buttons, columns: 3, spacing: 27)) }
        continueButton?.isEnabled = !buying && catalog.contains(where: { !$0.text("product_id").isEmpty && $0.text("product_id") == selectedID })
    }
    private func displayedPrice(for item: Row) -> String {
        let formatter = NumberFormatter(); formatter.numberStyle = .currency
        if let product = products[item.text("product_id")] {
            formatter.locale = product.priceLocale
            if let price = formatter.string(from: product.price) { return price }
        }
        formatter.locale = Locale(identifier: "en_US"); formatter.currencyCode = "USD"; formatter.currencySymbol = "US$"
        formatter.minimumFractionDigits = 2; formatter.maximumFractionDigits = 2
        return formatter.string(from: NSDecimalNumber(string: item.text("usd"), locale: Locale(identifier: "en_US_POSIX"))) ?? "US$\(item.text("usd"))"
    }
    private func buySelected() {
        guard !buying, let productID = selectedID, catalog.contains(where: { $0.text("product_id") == productID }) else { return }
        buying = true; renderPackages(); status.text = "Waiting for the App Store…"
        let epoch = SessionStore.shared.generation
        Task {
            defer { if epoch == SessionStore.shared.generation { buying = false; renderPackages() } }
            do {
                let product: SKProduct
                if let loaded = products[productID] { product = loaded }
                else {
                    let loaded = try await PurchaseCoordinator.shared.products(for: [productID])
                    try Task.checkCancellation(); guard epoch == SessionStore.shared.generation else { return }
                    guard let matched = loaded.first(where: { $0.productIdentifier == productID }) else {
                        throw APIError(code: "purchase_start_failed", message: "We couldn't start your purchase. Please try again later.")
                    }
                    product = matched; products[productID] = matched
                }
                let outcome = try await PurchaseCoordinator.shared.purchase(product)
                guard epoch == SessionStore.shared.generation else { return }
                switch outcome {
                case .confirmed: await fetch()
                case .cancelled: status.text = "Purchase cancelled. You have not been charged."
                case .pending: status.text = PurchaseCoordinator.shared.lastError ?? "Payment is awaiting confirmation. Do not pay again for this transaction."
                }
            } catch { if epoch == SessionStore.shared.generation { status.text = error.localizedDescription; showError(error) } }
        }
    }
    deinit { fetchTask?.cancel(); NotificationCenter.default.removeObserver(self) }
}

@MainActor
final class WalletHistoryViewController: BaseViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [Row] = []
    private var nextCursor: String?
    private var loading = false
    override func viewDidLoad() {
        super.viewDidLoad(); title = "Transactions"; WalletUI.decorate(self)
        table.frame = view.bounds; table.autoresizingMask = [.flexibleWidth, .flexibleHeight]; table.backgroundColor = .clear
        table.dataSource = self; table.delegate = self; table.rowHeight = 66; view.addSubview(table)
        Task { await load() }
    }
    private func load() async {
        guard !loading else { return }; loading = true; defer { loading = false }
        let epoch = SessionStore.shared.generation
        do {
            var body: Row = [:]; if let nextCursor { body["cursor"] = nextCursor }
            let result = try await APIClient.shared.call("wallet.transactions", body)
            guard epoch == SessionStore.shared.generation else { return }
            items += result.rows("items"); nextCursor = result.text("next_cursor").isEmpty ? nil : result.text("next_cursor")
            table.backgroundView = items.isEmpty ? UI.label("No transactions yet.") : nil; table.reloadData()
        } catch { if epoch == SessionStore.shared.generation { showError(error) } }
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count + (nextCursor == nil ? 0 : 1) }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil); cell.backgroundColor = .white.withAlphaComponent(0.8)
        guard indexPath.row < items.count else { cell.textLabel?.text = "Load more"; return cell }
        let item = items[indexPath.row]
        cell.textLabel?.text = "\(item.text("kind").replacingOccurrences(of: "_", with: " ").capitalized) · \(item.number("amount") > 0 ? "+" : "")\(item.text("amount"))"
        cell.detailTextLabel?.text = CommunityUI.date(item.text("created_at")); return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { if indexPath.row == items.count { Task { await load() } } }
}

@MainActor
private final class CheckInBackdrop: UIView {
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isUserInteractionEnabled = false }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [Theme.color(0xFFE597).cgColor, Theme.color(0xEDDFF1).cgColor, Theme.color(0xDDB8FC).cgColor] as CFArray, locations: [0, 0.5, 1]) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: rect.maxX, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.20).cgColor); context.setLineWidth(0.5)
        for x in stride(from: CGFloat(0), through: rect.width, by: 14) { context.move(to: CGPoint(x: x, y: 0)); context.addLine(to: CGPoint(x: x, y: rect.height)) }
        for y in stride(from: CGFloat(0), through: rect.height, by: 14) { context.move(to: CGPoint(x: 0, y: y)); context.addLine(to: CGPoint(x: rect.width, y: y)) }
        context.strokePath()
    }
}

@MainActor
final class CheckInViewController: BaseViewController {
    private let days = UIStackView()
    private let status = UI.label("Loading your streak…", size: 13)
    private var claim: UIButton!
    private var requestID = UUID().uuidString
    private var day = 1
    private var claimed = false
    override func viewDidLoad() {
        super.viewDidLoad(); title = ""; hidesBottomBarWhenPushed = true; WalletUI.decorate(self)
        let backdrop = CheckInBackdrop(frame: .zero); backdrop.translatesAutoresizingMaskIntoConstraints = false; view.insertSubview(backdrop, at: 1)
        NSLayoutConstraint.activate([backdrop.topAnchor.constraint(equalTo: view.topAnchor), backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor), backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor), backdrop.heightAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.635)])
        claim = WalletUI.button("Check in") { [weak self] in self?.checkIn() }; claim.isEnabled = false
        claim.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(claim)
        NSLayoutConstraint.activate([claim.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20), claim.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20), claim.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)])
        let content = WalletUI.scrollContent(in: self, bottom: claim.topAnchor)
        let hero = UIView()
        let headline = UI.label("Check in daily", size: 32)
        headline.attributedText = NSAttributedString(string: "Check in daily", attributes: [.font: UIFont(name: "Lobster-Regular", size: 32) ?? UIFont.italicSystemFont(ofSize: 32), .foregroundColor: UIColor.white, .strokeColor: Theme.text, .strokeWidth: -5])
        headline.numberOfLines = 1
        let copy = UI.label("Build your daily practice and collect diamonds.", size: 17)
        let text = UIStackView(arrangedSubviews: [headline, copy]); text.axis = .vertical; text.spacing = 12; text.translatesAutoresizingMaskIntoConstraints = false
        let calendar = UIImageView(image: UIImage(named: "CheckInCalendar")); calendar.contentMode = .scaleAspectFit; calendar.translatesAutoresizingMaskIntoConstraints = false
        hero.addSubview(calendar); hero.addSubview(text)
        NSLayoutConstraint.activate([hero.heightAnchor.constraint(equalToConstant: 128), text.leadingAnchor.constraint(equalTo: hero.leadingAnchor), text.topAnchor.constraint(equalTo: hero.topAnchor, constant: 0), text.widthAnchor.constraint(equalTo: hero.widthAnchor, multiplier: 0.61), calendar.trailingAnchor.constraint(equalTo: hero.trailingAnchor, constant: 8), calendar.widthAnchor.constraint(equalToConstant: 143), calendar.heightAnchor.constraint(equalToConstant: 147), calendar.bottomAnchor.constraint(equalTo: hero.bottomAnchor, constant: 0)])
        content.addArrangedSubview(hero)
        days.axis = .vertical; days.spacing = 12
        let rewardPanel = UIView(); rewardPanel.backgroundColor = .white; rewardPanel.layer.cornerRadius = 20; days.translatesAutoresizingMaskIntoConstraints = false; rewardPanel.addSubview(days)
        NSLayoutConstraint.activate([days.topAnchor.constraint(equalTo: rewardPanel.topAnchor, constant: 20), days.leadingAnchor.constraint(equalTo: rewardPanel.leadingAnchor, constant: 0), days.trailingAnchor.constraint(equalTo: rewardPanel.trailingAnchor, constant: 0), days.bottomAnchor.constraint(equalTo: rewardPanel.bottomAnchor, constant: -8)])
        content.addArrangedSubview(rewardPanel)
        status.textAlignment = .center; status.textColor = Theme.muted; content.addArrangedSubview(status)
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "info.circle"), primaryAction: UIAction { [weak self] _ in
            let alert = UIAlertController(title: "Daily rewards", message: "One check-in per UTC day. Rewards increase from 10 to 80 diamonds over eight days, then repeat. Missing a day resets the streak.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default)); self?.present(alert, animated: true)
        })
        Task { await load() }
    }
    private func renderDays() {
        days.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let cards: [UIView] = (1...8).map { number in
            let completed = number < day || number == day && claimed
            let card = UIView(); card.backgroundColor = Theme.color(0xFEFFCC); card.layer.cornerRadius = 11; card.clipsToBounds = true
            if completed {
                let wash = WalletWashView(frame: .zero); wash.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(wash)
                NSLayoutConstraint.activate([wash.topAnchor.constraint(equalTo: card.topAnchor), wash.bottomAnchor.constraint(equalTo: card.bottomAnchor), wash.leadingAnchor.constraint(equalTo: card.leadingAnchor), wash.trailingAnchor.constraint(equalTo: card.trailingAnchor)])
            }
            if number == day { card.layer.borderWidth = 1; card.layer.borderColor = UIColor.black.cgColor }
            let title = UI.label("Day \(number)", size: 11); title.textAlignment = .center
            title.textColor = number == day ? .white : (completed ? Theme.text : .white)
            let badge = UIView(); badge.backgroundColor = number == day ? .black : (completed ? WalletUI.lemon : Theme.color(0xA3A3A3)); badge.layer.cornerRadius = 10; badge.layer.maskedCorners = [.layerMinXMaxYCorner]
            badge.translatesAutoresizingMaskIntoConstraints = false; title.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(badge); badge.addSubview(title)
            let diamond = WalletDiamondView(frame: .zero); diamond.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(diamond)
            let mark = UIImageView(image: UIImage(systemName: "pencil.and.scribble")); mark.tintColor = .black; mark.contentMode = .scaleAspectFit; mark.isHidden = !completed; mark.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(mark)
            let reward = UI.label("\(number * 10)", size: 14, weight: .semibold); reward.textAlignment = .center
            NSLayoutConstraint.activate([card.heightAnchor.constraint(equalToConstant: 100), badge.topAnchor.constraint(equalTo: card.topAnchor), badge.trailingAnchor.constraint(equalTo: card.trailingAnchor), badge.widthAnchor.constraint(equalToConstant: 43), badge.heightAnchor.constraint(equalToConstant: 20), title.centerXAnchor.constraint(equalTo: badge.centerXAnchor), title.centerYAnchor.constraint(equalTo: badge.centerYAnchor), diamond.widthAnchor.constraint(equalToConstant: 23), diamond.heightAnchor.constraint(equalToConstant: 31), diamond.centerXAnchor.constraint(equalTo: card.centerXAnchor), diamond.centerYAnchor.constraint(equalTo: card.centerYAnchor, constant: -7), mark.widthAnchor.constraint(equalToConstant: 20), mark.heightAnchor.constraint(equalToConstant: 20), mark.centerXAnchor.constraint(equalTo: card.centerXAnchor), mark.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -7)])
            let whole = UIStackView(arrangedSubviews: [card, reward]); whole.axis = .vertical; whole.spacing = 8; return whole
        }
        days.addArrangedSubview(WalletUI.grid(cards, columns: 4, spacing: 10))
    }
    private func load() async {
        let epoch = SessionStore.shared.generation
        do {
            let result = try await APIClient.shared.call("rewards.status"); guard epoch == SessionStore.shared.generation else { return }
            day = min(8, max(1, result.number("day"))); claimed = result.flag("claimed_today"); renderDays()
            status.text = claimed ? "You have already checked in today." : "Day \(day) · Claim \(day * 10) diamonds"
            claim.configuration?.title = claimed ? "Checked in today" : "Check in"; claim.isEnabled = !claimed
        } catch { if epoch == SessionStore.shared.generation { status.text = error.localizedDescription; claim.isEnabled = false } }
    }
    private func checkIn() {
        claim.isEnabled = false; let epoch = SessionStore.shared.generation
        Task {
            do {
                _ = try await APIClient.shared.call("rewards.checkin", ["request_id": requestID]); guard epoch == SessionStore.shared.generation else { return }
                requestID = UUID().uuidString; NotificationCenter.default.post(name: .contentChanged, object: nil); await load()
            } catch { if epoch == SessionStore.shared.generation { claim.isEnabled = true; showError(error) } }
        }
    }
}
