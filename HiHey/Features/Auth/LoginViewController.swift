import UIKit
import AuthenticationServices
import CryptoKit
import Security

@MainActor
final class LoginViewController: BaseViewController, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding, UITextFieldDelegate {
    var onSuccess: (() -> Void)?
    private let email = AuthTextField()
    private let password = AuthTextField()

    private let heading = AuthFormLayout.label("Welcome back.", style: .largeTitle, weight: .bold)
    private let introduction = AuthFormLayout.label("A little movement. A new connection. Your community is here.", style: .body)
    private let status = AuthFormLayout.label("", style: .subheadline)
    private var passwordHint: UILabel!
    private var forgotButton: UIButton!
    private var registrationButton: UIButton!
    private var privacyButton: UIButton!
    private var submit: UIButton!
    private var nonce = ""
    private var appleController: ASAuthorizationController?
    private var appleButton: ASAuthorizationAppleIDButton?
    private var authTask: Task<Void, Never>?
    private var busy = false
    private var canceled = false
    private let linkingApple: Bool
    private let expectedUserID: String?
    private var linkReady = false
    private var verifiedAt: Date?

    init(linkApple: Bool = false) {
        linkingApple = linkApple
        expectedUserID = linkApple ? SessionStore.shared.user?.text("id") : nil
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ""
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "chevron.backward.circle"), style: .plain, target: self, action: #selector(cancel))
        navigationItem.leftBarButtonItem?.accessibilityLabel = "Close sign in"
        let stack = AuthFormLayout.makeScroll(in: view)
        stack.addArrangedSubview(AuthFormLayout.brandHeader(heading: heading, introduction: introduction))
        let form = AuthFormLayout.card(in: stack)
        configure(email, placeholder: "you@example.com", type: .emailAddress, identifier: "auth.email")
        email.keyboardType = .emailAddress
        email.returnKeyType = .next
        configure(password, placeholder: "Enter your password", type: .password, identifier: "auth.password")
        password.enablePasswordVisibility(label: "password")
        form.addArrangedSubview(AuthFormLayout.fieldGroup("Email address", field: email))
        form.addArrangedSubview(AuthFormLayout.fieldGroup("Password", field: password))
        passwordHint = AuthFormLayout.label("New to Hala? Create an account to get started.", style: .footnote)
        passwordHint.textColor = Theme.muted
        form.addArrangedSubview(passwordHint)
        submit = AuthFormLayout.primaryButton("Continue") { [weak self] in self?.authenticate() }
        submit.accessibilityIdentifier = "auth.submit"
        form.addArrangedSubview(submit)
        status.textColor = Theme.color(0x8653B4)
        status.accessibilityIdentifier = "auth.status"
        status.isHidden = true
        form.addArrangedSubview(status)
        let secondary = UIStackView()
        secondary.axis = .vertical
        secondary.spacing = 0
        forgotButton = AuthFormLayout.textButton("Forgot password?") { [weak self] in
            guard let self, !busy else { return }
            hidePasswords()
            navigationController?.pushViewController(PasswordRecoveryViewController(mode: .forgot, emailAddress: email.text ?? ""), animated: true)
        }
        forgotButton.accessibilityIdentifier = "auth.forgotPassword"
        secondary.addArrangedSubview(forgotButton)
        registrationButton = AuthFormLayout.textButton("Create an account") { [weak self] in
            guard let self, !busy, !linkingApple else { return }
            openRegistration(emailAddress: email.text ?? "")
        }
        registrationButton.accessibilityIdentifier = "auth.createAccount"
        secondary.addArrangedSubview(registrationButton)
        privacyButton = AuthFormLayout.textButton("Privacy policy") { [weak self] in
            guard let self, !busy else { return }
            hidePasswords()
            navigationController?.pushViewController(PrivacyPolicyViewController(), animated: true)
        }
        privacyButton.accessibilityIdentifier = "auth.privacyPolicy"
        secondary.addArrangedSubview(privacyButton)
        form.addArrangedSubview(secondary)
        let apple = ASAuthorizationAppleIDButton(type: .signIn, style: .black)
        appleButton = apple
        apple.cornerRadius = 22
        apple.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        apple.addTarget(self, action: #selector(signInWithApple), for: .touchUpInside)
        if AppConfiguration.shared.appleSignInEnabled { form.addArrangedSubview(apple) }
        password.returnKeyType = .go
        if linkingApple {
            title = "Link Apple account"
            heading.text = "Stay connected."
            introduction.text = "Verify your current account, then connect Apple to the same account and wallet."
            forgotButton.isHidden = true
            registrationButton.isHidden = true
            passwordHint.isHidden = true
            submit.configuration?.title = "Verify current account"
        }
    }
    private func configure(_ field: AuthTextField, placeholder: String, type: UITextContentType, identifier: String) {
        field.placeholder = placeholder
        field.textContentType = type
        field.accessibilityIdentifier = identifier
        field.delegate = self
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hidePasswords()
    }
    private func hidePasswords() {
        password.hidePassword()
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === email { password.becomeFirstResponder() }
        else { view.endEditing(true); authenticate() }
        return true
    }
    @objc private func cancel() { canceled = true; authTask?.cancel(); appleController?.delegate = nil; appleController = nil; dismiss(animated: true) }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true { canceled = true; authTask?.cancel(); appleController?.delegate = nil }
    }
    private func setStatus(_ text: String) {
        status.text = text
        status.isHidden = text.isEmpty
    }
    private func showAuthenticationError(_ error: Error) {
        guard !canceled, !(error is CancellationError) else { return }
        status.textColor = .systemRed
        setStatus(error.localizedDescription)
    }
    private func authenticate() {
        guard !canceled, !busy else { return }
        let address = (email.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@"), let secret = password.text, !secret.isEmpty else {
            showError(APIError(code: "invalid_input", message: "Enter your email address and password.")); return
        }
        view.endEditing(true)
        setStatus("")
        setBusy(true)
        authTask = Task {
            defer { setBusy(false) }
            do {
                let result = try await APIClient.shared.call(linkingApple ? "auth.login" : "auth.continue", ["email": address, "password": secret])
                try Task.checkCancellation()
                if linkingApple {
                    password.text = nil
                    guard result.object("user").text("id") == expectedUserID else { throw APIError(code: "account_mismatch", message: "Verify the account you are currently signed in to.") }
                    try await SessionStore.shared.accept(result)
                    linkReady = true; verifiedAt = Date()
                    setStatus("Account verified. Continue with Apple to link it.")
                    email.isEnabled = false; password.isEnabled = false
                } else if result.flag("registration_required") {
                    password.text = nil
                    openRegistration(emailAddress: address)
                } else if !result.text("access_token").isEmpty {
                    password.text = nil
                    try await complete(result)
                }
                else {
                    throw APIError(code: "registration_unavailable", message: "Sign in could not be completed. Please try again.")
                }
            } catch { showAuthenticationError(error) }
        }
    }
    private func openRegistration(emailAddress: String) {
        guard !canceled, !linkingApple else { return }
        view.endEditing(true)
        hidePasswords()
        password.text = nil
        let registration = RegistrationViewController(emailAddress: emailAddress.trimmingCharacters(in: .whitespacesAndNewlines))
        registration.onSuccess = onSuccess
        registration.onSignIn = { [weak self] address in self?.email.text = address }
        navigationController?.pushViewController(registration, animated: true)
    }
    private func complete(_ result: Row) async throws {
        guard !canceled else { throw CancellationError() }
        try await SessionStore.shared.accept(result)
        try Task.checkCancellation()
        guard !canceled else { throw CancellationError() }
        let completion = onSuccess
        if SessionStore.shared.needsProfileCompletion {
            let profile = EditProfileViewController(profile: SessionStore.shared.user ?? [:], completingProfile: true)
            let navigation = navigationController
            profile.onCompleted = { [weak navigation] in navigation?.dismiss(animated: true) { completion?() } }
            navigationController?.setViewControllers([profile], animated: true)
        } else { dismiss(animated: true) { completion?() } }
    }
    private func setBusy(_ value: Bool) {
        busy = value
        submit.isEnabled = !value && !linkReady
        appleButton?.isEnabled = !value
        email.isEnabled = !value && !linkReady
        password.isEnabled = !value && !linkReady
        forgotButton.isEnabled = !value
        registrationButton.isEnabled = !value
        privacyButton.isEnabled = !value
        submit.configuration?.showsActivityIndicator = value
        if value { hidePasswords() }
    }
    @objc private func signInWithApple() {
        guard AppConfiguration.shared.appleSignInEnabled, !canceled, !busy, appleController == nil else { return }
        if linkingApple {
            guard linkReady, let verifiedAt, Date().timeIntervalSince(verifiedAt) < 300,
                  SessionStore.shared.user?.text("id") == expectedUserID else {
                showError(APIError(code: "reauthentication_required", message: "Verify your current account before linking Apple.")); return
            }
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { showError(URLError(.unknown)); return }
        nonce = bytes.map { String(format: "%02x", $0) }.joined()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        appleController = controller
        setBusy(true)
        controller.performRequests()
    }
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { view.window ?? ASPresentationAnchor() }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard !canceled, viewIfLoaded?.window != nil else { appleController = nil; nonce = ""; setBusy(false); return }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8),
              let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8), !nonce.isEmpty else {
            appleController = nil; nonce = ""; setBusy(false)
            showError(URLError(.userAuthenticationRequired)); return
        }
        let rawNonce = nonce
        nonce = ""
        appleController = nil
        authTask = Task {
            defer { setBusy(false) }
            do {
                if linkingApple {
                    guard SessionStore.shared.user?.text("id") == expectedUserID,
                          let verifiedAt, Date().timeIntervalSince(verifiedAt) < 300 else {
                        throw APIError(code: "reauthentication_required", message: "Verify your current account before linking Apple.")
                    }
                }
                let result = try await APIClient.shared.call(linkingApple ? "auth.apple.link" : "auth.apple", ["identity_token": token, "authorization_code": code, "nonce": rawNonce])
                if linkingApple, result.object("user").text("id") != expectedUserID { throw APIError(code: "account_mismatch", message: "Apple could not be linked to this account.") }
                try await complete(result)
            } catch { showError(error) }
        }
    }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        appleController = nil
        nonce = ""
        setBusy(false)
        if (error as? ASAuthorizationError)?.code != .canceled { showError(error) }
    }
    deinit { authTask?.cancel() }
}

@MainActor
final class RegistrationViewController: BaseViewController, UITextFieldDelegate {
    var onSuccess: (() -> Void)?
    var onSignIn: ((String) -> Void)?
    private let initialEmail: String
    private let email = AuthTextField()
    private let password = AuthTextField()
    private let confirmation = AuthTextField()
    private let status = AuthFormLayout.label("", style: .subheadline)
    private var submit: UIButton!
    private var signInButton: UIButton!
    private var privacyButton: UIButton!
    private var authTask: Task<Void, Never>?
    private var busy = false
    private var canceled = false
    private var accountCreated = false

    init(emailAddress: String = "") {
        initialEmail = emailAddress
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Create account"
        let stack = AuthFormLayout.makeScroll(in: view)
        let heading = AuthFormLayout.label("Find your flow.", style: .largeTitle, weight: .bold)
        let introduction = AuthFormLayout.label("Create your Hala account, then add a little about yourself.", style: .body)
        stack.addArrangedSubview(AuthFormLayout.brandHeader(heading: heading, introduction: introduction))
        let form = AuthFormLayout.card(in: stack)
        configure(email, placeholder: "you@example.com", type: .emailAddress, identifier: "auth.registrationEmail")
        email.keyboardType = .emailAddress
        email.text = initialEmail
        email.returnKeyType = .next
        configure(password, placeholder: "Create a password", type: .newPassword, identifier: "auth.registrationPassword")
        password.enablePasswordVisibility(label: "new password")
        password.returnKeyType = .next
        configure(confirmation, placeholder: "Enter your password again", type: .newPassword, identifier: "auth.registrationConfirmation")
        confirmation.enablePasswordVisibility(label: "confirm password")
        confirmation.returnKeyType = .go
        form.addArrangedSubview(AuthFormLayout.fieldGroup("Email address", field: email))
        form.addArrangedSubview(AuthFormLayout.fieldGroup("Password", field: password))
        form.addArrangedSubview(AuthFormLayout.fieldGroup("Confirm password", field: confirmation))
        let hint = AuthFormLayout.label("Use at least 8 characters. Next, you'll complete your profile.", style: .footnote)
        hint.textColor = Theme.muted
        form.addArrangedSubview(hint)
        submit = AuthFormLayout.primaryButton("Create account") { [weak self] in self?.register() }
        submit.accessibilityIdentifier = "auth.registrationSubmit"
        form.addArrangedSubview(submit)
        status.isHidden = true
        status.accessibilityIdentifier = "auth.registrationStatus"
        form.addArrangedSubview(status)
        signInButton = AuthFormLayout.textButton("Already have an account? Sign in") { [weak self] in
            guard let self, !busy else { return }
            onSignIn?((email.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            navigationController?.popViewController(animated: true)
        }
        signInButton.accessibilityIdentifier = "auth.registrationSignIn"
        form.addArrangedSubview(signInButton)
        privacyButton = AuthFormLayout.textButton("Privacy policy") { [weak self] in
            guard let self, !busy else { return }
            hidePasswords()
            navigationController?.pushViewController(PrivacyPolicyViewController(), animated: true)
        }
        privacyButton.accessibilityIdentifier = "auth.registrationPrivacyPolicy"
        form.addArrangedSubview(privacyButton)
    }
    private func configure(_ field: AuthTextField, placeholder: String, type: UITextContentType, identifier: String) {
        field.placeholder = placeholder
        field.textContentType = type
        field.accessibilityIdentifier = identifier
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.delegate = self
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hidePasswords()
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true {
            canceled = true
            authTask?.cancel()
            password.text = nil
            confirmation.text = nil
        }
    }
    private func hidePasswords() {
        password.hidePassword()
        confirmation.hidePassword()
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === email { password.becomeFirstResponder() }
        else if textField === password { confirmation.becomeFirstResponder() }
        else { view.endEditing(true); register() }
        return true
    }
    private func showRegistrationError(_ error: Error) {
        guard !canceled, !(error is CancellationError) else { return }
        status.textColor = .systemRed
        status.text = accountCreated ? "Your account was created. Return to sign in to continue.\n\(error.localizedDescription)" : error.localizedDescription
        status.isHidden = false
    }
    private func register() {
        guard !canceled, !busy, !accountCreated else { return }
        let address = (email.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil else {
            showRegistrationError(APIError(code: "invalid_email", message: "Enter a valid email address.")); return
        }
        guard let secret = password.text, secret.count >= 8 else {
            showRegistrationError(APIError(code: "password_too_short", message: "Choose a password with at least 8 characters.")); return
        }
        guard confirmation.text == secret else {
            showRegistrationError(APIError(code: "password_mismatch", message: "Your passwords don't match. Enter them again.")); return
        }
        view.endEditing(true)
        status.isHidden = true
        setBusy(true)
        authTask = Task {
            defer { setBusy(false) }
            do {
                let result = try await APIClient.shared.call("auth.register", ["email": address, "password": secret])
                try Task.checkCancellation()
                guard !canceled, !result.text("access_token").isEmpty else {
                    throw APIError(code: "registration_unavailable", message: "Account creation is temporarily unavailable. Please try again later.")
                }
                accountCreated = true
                password.text = nil
                confirmation.text = nil
                try await SessionStore.shared.accept(result)
                try Task.checkCancellation()
                guard !canceled else { throw CancellationError() }
                let completion = onSuccess
                if SessionStore.shared.needsProfileCompletion {
                    let profile = EditProfileViewController(profile: SessionStore.shared.user ?? [:], completingProfile: true)
                    let navigation = navigationController
                    profile.onCompleted = { [weak navigation] in navigation?.dismiss(animated: true) { completion?() } }
                    navigationController?.setViewControllers([profile], animated: true)
                } else { dismiss(animated: true) { completion?() } }
            } catch { showRegistrationError(error) }
        }
    }
    private func setBusy(_ value: Bool) {
        busy = value
        submit.isEnabled = !value && !accountCreated
        submit.configuration?.showsActivityIndicator = value
        email.isEnabled = !value && !accountCreated
        password.isEnabled = !value && !accountCreated
        confirmation.isEnabled = !value && !accountCreated
        signInButton.isEnabled = !value
        privacyButton.isEnabled = !value
        if value { hidePasswords() }
    }
    deinit { authTask?.cancel() }
}

@MainActor
final class PasswordRecoveryViewController: BaseViewController, UITextFieldDelegate {
    enum Mode { case forgot, reset, verify }
    private let mode: Mode
    private let tokenHash: String
    private let initialEmail: String
    private let field = AuthTextField()
    private let confirmation = AuthTextField()
    private let status = AuthFormLayout.label("", style: .subheadline)
    private var submit: UIButton!
    private var task: Task<Void, Never>?
    private var finished = false
    init(mode: Mode, tokenHash: String = "", emailAddress: String = "") {
        self.mode = mode
        self.tokenHash = tokenHash
        initialEmail = emailAddress
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = mode == .verify ? "Verify email" : "Reset password"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        let stack = AuthFormLayout.makeScroll(in: view)
        let heading = AuthFormLayout.label(mode == .forgot ? "A fresh start." : mode == .verify ? "You're almost here." : "Make it yours.", style: .largeTitle, weight: .bold)
        let introduction = AuthFormLayout.label(mode == .forgot ? "Enter your email and we'll help you get back to your community." : mode == .verify ? "Confirm your email address to finish creating your account." : "Choose a new password with at least 8 characters.", style: .body)
        stack.addArrangedSubview(AuthFormLayout.brandHeader(heading: heading, introduction: introduction))
        let form = AuthFormLayout.card(in: stack)
        if mode != .verify {
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.textContentType = mode == .forgot ? .emailAddress : .newPassword
            field.placeholder = mode == .forgot ? "you@example.com" : "Create a new password"
            field.accessibilityIdentifier = mode == .forgot ? "auth.recoveryEmail" : "auth.newPassword"
            field.delegate = self
            field.returnKeyType = mode == .reset ? .next : .go
            if mode == .forgot { field.keyboardType = .emailAddress; field.text = initialEmail }
            else { field.enablePasswordVisibility(label: "new password") }
            form.addArrangedSubview(AuthFormLayout.fieldGroup(mode == .forgot ? "Email address" : "New password", field: field))
            if mode == .reset {
                confirmation.autocapitalizationType = .none
                confirmation.autocorrectionType = .no
                confirmation.textContentType = .newPassword
                confirmation.placeholder = "Enter your new password again"
                confirmation.accessibilityIdentifier = "auth.confirmNewPassword"
                confirmation.enablePasswordVisibility(label: "confirm new password")
                confirmation.returnKeyType = .go
                confirmation.delegate = self
                form.addArrangedSubview(AuthFormLayout.fieldGroup("Confirm new password", field: confirmation))
            }
        }
        submit = AuthFormLayout.primaryButton(mode == .forgot ? "Send reset link" : mode == .verify ? "Verify email" : "Save new password") { [weak self] in self?.send() }
        submit.accessibilityIdentifier = "auth.recoverySubmit"
        form.addArrangedSubview(submit)
        status.textColor = Theme.color(0x8653B4)
        status.isHidden = true
        status.accessibilityIdentifier = "auth.recoveryStatus"
        form.addArrangedSubview(status)
    }
    @objc private func close() {
        view.endEditing(true)
        field.hidePassword()
        confirmation.hidePassword()
        if let navigationController, navigationController.viewControllers.first !== self {
            navigationController.popViewController(animated: true)
        } else { dismiss(animated: true) }
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if mode == .reset, textField === field { confirmation.becomeFirstResponder() }
        else { view.endEditing(true); send() }
        return true
    }
    private func send() {
        guard task == nil, !finished else { return }
        let value = mode == .forgot ? (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : field.text ?? ""
        guard mode != .reset || (value.count >= 8 && confirmation.text == value), mode != .forgot || value.contains("@"), mode == .forgot || !tokenHash.isEmpty else {
            showError(APIError(code: "invalid_input", message: mode == .reset ? "Use at least 8 characters and confirm your new password, or reopen the reset link in your email." : "Enter a valid email address or open the link in your email.")); return
        }
        view.endEditing(true)
        field.hidePassword()
        confirmation.hidePassword()
        submit.isEnabled = false
        submit.configuration?.showsActivityIndicator = true
        field.isEnabled = false
        confirmation.isEnabled = false
        task = Task {
            defer {
                task = nil
                submit.isEnabled = !finished
                submit.configuration?.showsActivityIndicator = false
                field.isEnabled = !finished
                confirmation.isEnabled = !finished
            }
            do {
                let result = try await APIClient.shared.call(mode == .forgot ? "auth.forgot" : mode == .verify ? "auth.verify" : "auth.reset", mode == .forgot ? ["email": value] : mode == .verify ? ["token": tokenHash] : ["token": tokenHash, "password": value])
                try Task.checkCancellation()
                field.text = nil
                confirmation.text = nil
                finished = mode != .forgot
                status.text = result.text("message").isEmpty ? (mode == .forgot ? "If an account exists, a reset link has been sent. Check your inbox and spam folder." : "Completed. You can now sign in.") : result.text("message")
                status.isHidden = false
            } catch { showError(error) }
        }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        field.hidePassword()
        confirmation.hidePassword()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true { task?.cancel() }
    }
    deinit { task?.cancel() }
}

/// Password visibility is local to the field and is reset whenever the app becomes inactive.
@MainActor
private final class AuthTextField: UITextField {
    private var visibilityButton: UIButton?
    private var passwordLabel = "password"
    override init(frame: CGRect) {
        super.init(frame: frame)
        borderStyle = .none
        backgroundColor = Theme.background
        textColor = Theme.text
        tintColor = Theme.purple
        font = UIFont.preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        layer.cornerRadius = 10
        layer.borderWidth = 1
        layer.borderColor = UIColor.black.cgColor
        heightAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
        addTarget(self, action: #selector(focusChanged), for: [.editingDidBegin, .editingDidEnd])
        NotificationCenter.default.addObserver(self, selector: #selector(hidePassword), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(revealFocusedField), name: UIResponder.keyboardDidShowNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width, height: max(56, (font?.lineHeight ?? 20) + 28))
    }
    override var isEnabled: Bool {
        didSet { visibilityButton?.isEnabled = isEnabled }
    }
    override func textRect(forBounds bounds: CGRect) -> CGRect { super.textRect(forBounds: bounds).insetBy(dx: 16, dy: 10) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { super.editingRect(forBounds: bounds).insetBy(dx: 16, dy: 10) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
    func enablePasswordVisibility(label: String) {
        passwordLabel = label
        isSecureTextEntry = true
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        button.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 16, weight: .regular, scale: .small), forImageIn: .normal)
        button.imageView?.contentMode = .center
        button.tintColor = Theme.muted
        button.accessibilityIdentifier = "\(accessibilityIdentifier ?? "auth.password").visibility"
        button.addTarget(self, action: #selector(togglePassword), for: .touchUpInside)
        visibilityButton = button
        rightView = button
        rightViewMode = .always
        updateVisibilityButton()
    }
    @objc private func focusChanged() {
        layer.borderColor = isFirstResponder ? Theme.color(0xA269DE).cgColor : UIColor.black.cgColor
        revealFocusedField()
    }
    @objc private func revealFocusedField() {
        guard isFirstResponder else { return }
        var ancestor = superview
        while let current = ancestor {
            if let scroll = current as? UIScrollView {
                scroll.scrollRectToVisible(convert(bounds.insetBy(dx: 0, dy: -16), to: scroll), animated: true)
                return
            }
            ancestor = current.superview
        }
    }
    @objc private func togglePassword() {
        guard isEnabled else { return }
        setPasswordHidden(!isSecureTextEntry)
    }
    @objc func hidePassword() {
        guard visibilityButton != nil else { return }
        setPasswordHidden(true)
    }
    private func setPasswordHidden(_ hidden: Bool) {
        guard hidden != isSecureTextEntry else { return }
        let range = selectedTextRange
        isSecureTextEntry = hidden
        if let range { selectedTextRange = range }
        updateVisibilityButton()
    }
    private func updateVisibilityButton() {
        visibilityButton?.setImage(UIImage(systemName: isSecureTextEntry ? "eye" : "eye.slash"), for: .normal)
        visibilityButton?.accessibilityLabel = "\(isSecureTextEntry ? "Show" : "Hide") \(passwordLabel)"
        visibilityButton?.accessibilityValue = isSecureTextEntry ? "Hidden" : "Visible"
        visibilityButton?.accessibilityHint = "Changes whether the characters are visible on this screen."
    }
    deinit { NotificationCenter.default.removeObserver(self) }
}

@MainActor
private enum AuthFormLayout {
    static func label(_ text: String, style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UILabel {
        let label = UILabel()
        label.text = text
        let descriptor = UIFont.preferredFont(forTextStyle: style).fontDescriptor
        label.font = UIFont(descriptor: descriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]]), size: 0)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.text
        label.numberOfLines = 0
        return label
    }
    static func makeScroll(in view: UIView) -> UIStackView {
        let background = PrototypeBackgroundView(frame: .zero)
        background.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(background)
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive; scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(scroll)
        let stack = UIStackView(); stack.axis = .vertical; stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false; scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: view.leadingAnchor), background.trailingAnchor.constraint(equalTo: view.trailingAnchor), background.topAnchor.constraint(equalTo: view.topAnchor), background.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor), scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28), stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor), stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor), stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
        return stack
    }
    static func brandHeader(heading: UILabel, introduction: UILabel) -> UIView {
        let art = UIImageView(image: UIImage(named: "AuthCharacters"))
        art.contentMode = .scaleAspectFill; art.clipsToBounds = true; art.isAccessibilityElement = false
        art.heightAnchor.constraint(equalToConstant: 180).isActive = true
        let paper = AuthSlantedPanel()
        let welcome = UIImageView(image: UIImage(named: "AuthWelcome")); welcome.contentMode = .scaleAspectFit; welcome.isAccessibilityElement = false
        welcome.heightAnchor.constraint(equalToConstant: 64).isActive = true
        heading.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 19, weight: .semibold)); heading.textAlignment = .center
        introduction.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 13)); introduction.textColor = Theme.muted; introduction.textAlignment = .center
        let labels = UIStackView(arrangedSubviews: [welcome, heading, introduction]); labels.axis = .vertical; labels.spacing = 8
        labels.translatesAutoresizingMaskIntoConstraints = false; paper.addSubview(labels)
        NSLayoutConstraint.activate([labels.topAnchor.constraint(equalTo: paper.topAnchor, constant: 30), labels.bottomAnchor.constraint(equalTo: paper.bottomAnchor, constant: -18), labels.leadingAnchor.constraint(greaterThanOrEqualTo: paper.leadingAnchor, constant: 24), labels.trailingAnchor.constraint(lessThanOrEqualTo: paper.trailingAnchor, constant: -24), labels.centerXAnchor.constraint(equalTo: paper.centerXAnchor), labels.widthAnchor.constraint(lessThanOrEqualToConstant: 460)])
        let width = labels.widthAnchor.constraint(equalTo: paper.widthAnchor, constant: -48); width.priority = .defaultHigh; width.isActive = true
        let stack = UIStackView(arrangedSubviews: [art, paper]); stack.axis = .vertical; stack.spacing = -18
        return stack
    }
    static func card(in parent: UIStackView) -> UIStackView {
        let surface = UIView(); surface.backgroundColor = .white
        let stack = UIStackView(); stack.axis = .vertical; stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false; surface.addSubview(stack)
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 0), stack.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -22), stack.leadingAnchor.constraint(greaterThanOrEqualTo: surface.leadingAnchor, constant: 20), stack.trailingAnchor.constraint(lessThanOrEqualTo: surface.trailingAnchor, constant: -20), stack.centerXAnchor.constraint(equalTo: surface.centerXAnchor), stack.widthAnchor.constraint(lessThanOrEqualToConstant: 480)])
        let width = stack.widthAnchor.constraint(equalTo: surface.widthAnchor, constant: -40); width.priority = .defaultHigh; width.isActive = true
        parent.addArrangedSubview(surface)
        return stack
    }
    static func fieldGroup(_ title: String, field: UITextField) -> UIView {
        let caption = label(title, style: .subheadline, weight: .semibold)
        field.accessibilityLabel = title
        let group = UIStackView(arrangedSubviews: [caption, field])
        group.axis = .vertical
        group.spacing = 8
        return group
    }
    static func primaryButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.baseForegroundColor = .white
        config.baseBackgroundColor = .black
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.font = UIFont.preferredFont(forTextStyle: .headline)
            return result
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.titleLabel?.numberOfLines = 0
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        return button
    }
    static func textButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = Theme.color(0x8653B4)
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return result
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }
}

@MainActor
private final class AuthSlantedPanel: UIView {
    private let paper = CAShapeLayer()
    override init(frame: CGRect) { super.init(frame: frame); paper.fillColor = UIColor.white.cgColor; layer.addSublayer(paper) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: 0)); path.addLine(to: CGPoint(x: bounds.width, y: 24))
        path.addLine(to: CGPoint(x: bounds.width, y: bounds.height)); path.addLine(to: CGPoint(x: 0, y: bounds.height)); path.close()
        paper.path = path.cgPath; paper.frame = bounds
    }
}
