import UIKit

enum Theme {
    static let background = UIColor.white
    static let surface = UIColor.white
    static let purple = color(0xC892FE)
    static let yellow = color(0xFBFE66)
    static let text = color(0x333333)
    static let muted = color(0x777777)
    static let lavender = color(0xE0C4FF)
    static let paleYellow = color(0xF4FEC8)
    static let homeBackground = color(0xFBFFE8)

    static func color(_ rgb: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 0xff) / 255, green: CGFloat((rgb >> 8) & 0xff) / 255,
                blue: CGFloat(rgb & 0xff) / 255, alpha: alpha)
    }
    static func displayFont(size: CGFloat) -> UIFont {
        let font = UIFont(name: "Lemon-Regular", size: size) ?? .systemFont(ofSize: size, weight: .heavy)
        return UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: font)
    }
}

/// The prototype's purple and lemon wash is decoration, never downloaded content.
@MainActor
final class PrototypeBackgroundView: UIView {
    private let artwork = UIImageView(image: UIImage(named: "PrototypeBackground"))
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .white
        artwork.contentMode = .scaleToFill
        addSubview(artwork)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        // The original wash spans a 390 × 844pt canvas. Preserve its aspect and
        // position on every screen instead of fitting a new gradient per panel.
        artwork.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.width * 1688 / 780)
    }
}

/// A small native recreation of the empty-page ghost; no sample content is baked in.
@MainActor
final class PrototypeEmptyIllustration: UIView {
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isAccessibilityElement = false }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var intrinsicContentSize: CGSize { CGSize(width: 112, height: 104) }
    override func draw(_ rect: CGRect) {
        if let original = UIImage(named: "EmptyGhost") {
            let size = CGSize(width: 112, height: 95)
            original.draw(in: CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
            return
        }
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.translateBy(x: (bounds.width - 112) / 2, y: (bounds.height - 104) / 2)
        UIColor.black.setFill()
        UIBezierPath(ovalIn: CGRect(x: 3, y: 60, width: 106, height: 31)).fill()
        let ghost = UIBezierPath()
        ghost.move(to: CGPoint(x: 29, y: 77)); ghost.addLine(to: CGPoint(x: 29, y: 39))
        ghost.addCurve(to: CGPoint(x: 84, y: 35), controlPoint1: CGPoint(x: 25, y: 5), controlPoint2: CGPoint(x: 84, y: 1))
        ghost.addLine(to: CGPoint(x: 84, y: 77)); ghost.addLine(to: CGPoint(x: 71, y: 70))
        ghost.addLine(to: CGPoint(x: 57, y: 80)); ghost.addLine(to: CGPoint(x: 44, y: 71)); ghost.close()
        Theme.color(0x02E8B8).setFill(); ghost.fill()
        UIColor.black.setStroke(); ghost.lineWidth = 1.5; ghost.stroke()
        UIColor.black.setFill()
        UIBezierPath(ovalIn: CGRect(x: 44, y: 39, width: 5, height: 10)).fill()
        UIBezierPath(ovalIn: CGRect(x: 66, y: 39, width: 5, height: 10)).fill()
        let mouth = UIBezierPath(arcCenter: CGPoint(x: 57, y: 51), radius: 6, startAngle: 0.2, endAngle: .pi - 0.2, clockwise: true)
        mouth.lineWidth = 1.5; mouth.stroke()
        let curl = UIBezierPath()
        curl.move(to: CGPoint(x: 35, y: 6)); curl.addCurve(to: CGPoint(x: 24, y: 14), controlPoint1: CGPoint(x: 13, y: -8), controlPoint2: CGPoint(x: 8, y: 18))
        curl.addCurve(to: CGPoint(x: 19, y: 2), controlPoint1: CGPoint(x: 38, y: 7), controlPoint2: CGPoint(x: 20, y: -5))
        curl.lineWidth = 2; curl.stroke()
        context.restoreGState()
    }
}

@MainActor
class BaseViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController, nav.viewControllers.first !== self,
           navigationItem.leftBarButtonItem == nil, !navigationItem.hidesBackButton {
            let back = UIButton(type: .system)
            back.setImage(UIImage(named: "NavigationBack")?.withRenderingMode(.alwaysOriginal), for: .normal)
            back.accessibilityLabel = "Back"
            back.addAction(UIAction { [weak self] _ in self?.navigationController?.popViewController(animated: true) }, for: .touchUpInside)
            NSLayoutConstraint.activate([back.widthAnchor.constraint(equalToConstant: 44), back.heightAnchor.constraint(equalToConstant: 44)])
            navigationItem.leftBarButtonItem = UIBarButtonItem(customView: back)
        }
        if #available(iOS 26.0, *) {
            (navigationItem.leftBarButtonItems ?? []).forEach { $0.hidesSharedBackground = true }
            (navigationItem.rightBarButtonItems ?? []).forEach { $0.hidesSharedBackground = true }
        }
    }
    func showError(_ error: Error) {
        guard !(error is CancellationError), presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Something went wrong", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
    func requireLogin(_ action: @escaping () -> Void) {
        AppCoordinator.shared.protected(from: self, action: action)
    }
}

@MainActor
final class RemoteImageView: UIImageView {
    private var loadTask: Task<Void, Never>?
    private var loadGeneration = 0
    private(set) var isLoading = false
    private(set) var hasLoadedImage = false
    var needsImageRetry: Bool { !isLoading && !hasLoadedImage }
    func load(_ url: String?) {
        loadTask?.cancel()
        loadGeneration += 1
        let requestGeneration = loadGeneration
        isLoading = false; hasLoadedImage = false
        image = UIImage(systemName: "figure.yoga")
        tintColor = Theme.purple
        guard let text = url, let target = URL(string: text), target.scheme == "https" else { return }
        let epoch = SessionStore.shared.generation
        isLoading = true
        loadTask = Task { [weak self] in
            defer {
                if self?.loadGeneration == requestGeneration { self?.isLoading = false }
            }
            do {
                var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
                request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
                let (data, response) = try await APIClient.shared.session.data(for: request)
                guard !Task.isCancelled, epoch == SessionStore.shared.generation, self?.loadGeneration == requestGeneration,
                      let status = response as? HTTPURLResponse, (200..<300).contains(status.statusCode), let decoded = UIImage(data: data) else { return }
                self?.image = decoded
                self?.hasLoadedImage = true
            } catch { }
        }
    }
    deinit { loadTask?.cancel() }
}

@MainActor
enum UI {
    static func button(_ title: String, image: String? = nil, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.baseBackgroundColor = .black
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        if let image { config.image = UIImage(systemName: image); config.imagePadding = 8 }
        return UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    }
    static func label(_ text: String, size: CGFloat = 16, weight: UIFont.Weight = .regular) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: size, weight: weight))
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.text
        label.numberOfLines = 0
        return label
    }
    static func stack(in view: UIView, spacing: CGFloat = 16, horizontal: CGFloat = 20, top: CGFloat = 20) -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: top),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: horizontal),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -horizontal)
        ])
        return stack
    }
}

/// Keeps the prototype's diagonal corners after UIButton applies its configuration.
@MainActor
final class PrototypeCornerButton: UIButton {
    var prototypeCorners: UIRectCorner = [.topLeft, .bottomRight]
    var prototypeRadius: CGFloat = 12
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = prototypeRadius
        var corners: CACornerMask = []
        if prototypeCorners.contains(.topLeft) { corners.insert(.layerMinXMinYCorner) }
        if prototypeCorners.contains(.topRight) { corners.insert(.layerMaxXMinYCorner) }
        if prototypeCorners.contains(.bottomLeft) { corners.insert(.layerMinXMaxYCorner) }
        if prototypeCorners.contains(.bottomRight) { corners.insert(.layerMaxXMaxYCorner) }
        layer.maskedCorners = corners
        let shape = CAShapeLayer()
        shape.path = UIBezierPath(roundedRect: bounds, byRoundingCorners: prototypeCorners,
                                 cornerRadii: CGSize(width: prototypeRadius, height: prototypeRadius)).cgPath
        layer.mask = shape
    }
}
