import UIKit

@MainActor
final class PrivacyPolicyViewController: UIViewController {
    private let textView = UITextView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var request: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Privacy policy"
        hidesBottomBarWhenPushed = true
        view.backgroundColor = .white
        textView.isEditable = false
        textView.font = .systemFont(ofSize: 16)
        textView.textColor = Theme.text
        textView.backgroundColor = .white
        textView.textContainerInset = UIEdgeInsets(top: 20, left: 18, bottom: 32, right: 18)
        textView.accessibilityIdentifier = "privacyPolicyText"
        textView.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView); view.addSubview(spinner)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Reload", style: .plain, target: self, action: #selector(loadPolicy))
        loadPolicy()
    }

    @objc private func loadPolicy() {
        request?.cancel()
        guard let url = AppConfiguration.shared.privacyURL else {
            textView.text = "The privacy policy is temporarily unavailable. Please try again."
            return
        }
        textView.text = nil; spinner.startAnimating()
        request = Task { [weak self] in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil; configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            do {
                var input = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 25)
                input.setValue("text/plain", forHTTPHeaderField: "Accept")
                let (data, response) = try await session.data(for: input)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.value(forHTTPHeaderField: "Content-Type")?.lowercased().hasPrefix("text/plain") == true,
                      data.count <= 131_072, let text = String(data: data, encoding: .utf8),
                      (text.hasPrefix("HALA PRIVACY POLICY") || text.hasPrefix("HIHEY PRIVACY POLICY")) else { throw URLError(.badServerResponse) }
                self?.textView.text = text
            } catch {
                guard !Task.isCancelled else { return }
                self?.textView.text = "The privacy policy could not be loaded. Tap Reload to try again."
            }
            self?.spinner.stopAnimating()
        }
    }
    deinit { request?.cancel() }
}
