import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AVKit

@MainActor
final class PublishViewController: CommunityScreen, PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UITextViewDelegate {
    private struct ConfirmedSubmission {
        let post: Row
        let accountID: String
        let epoch: Int
    }
    private var isVideo = true
    private let body = UITextView()
    private let status = CommunityUI.label("", size: 14, color: Theme.muted)
    private let imagePicker = CommunityImagePicker()
    private var mediaData: Data?
    private var cover: UIImage?
    private var coverData: Data?
    private var uploadedMediaID: String?
    private var uploadedCoverID: String?
    private var mediaAwaitingVerificationID: String?
    private var coverAwaitingVerificationID: String?
    private var requestID = UUID().uuidString
    private var submittedPayload: Row?
    private var confirmedSubmission: ConfirmedSubmission?
    private var busy = false
    private var submissionTask: Task<Void, Never>?
    private var submissionAttempt: UUID?
    private var selectionEpoch = 0
    private var allowSharing = true
    private var publishButton: UIButton!
    private let costBadge = CommunityUI.label("◇ 50 diamonds", size: 13, weight: .semibold, color: .black)
    private let descriptionPlaceholder = CommunityUI.label("Please input your thoughts…", size: 13, color: Theme.muted)
    private let counter = CommunityUI.label("0 / 5,000", size: 12, color: Theme.muted)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Post"
        let back = UIButton(type: .system)
        back.setImage(UIImage(named: "NavigationBack"), for: .normal)
        back.tintColor = .black
        back.accessibilityLabel = "Close post draft"
        back.addTarget(self, action: #selector(closeDraft), for: .touchUpInside)
        NSLayoutConstraint.activate([back.widthAnchor.constraint(equalToConstant: 44), back.heightAnchor.constraint(equalToConstant: 44)])
        navigationItem.leftBarButtonItem = UIBarButtonItem(customView: back)
        body.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 16))
        body.adjustsFontForContentSizeCategory = true
        body.textColor = Theme.text
        body.backgroundColor = Theme.surface
        body.layer.cornerRadius = 10
        body.layer.borderWidth = 0.5
        body.layer.borderColor = UIColor.black.cgColor
        body.textContainerInset = .init(top: 18, left: 14, bottom: 18, right: 14)
        body.heightAnchor.constraint(equalToConstant: 122).isActive = true
        body.delegate = self
        body.accessibilityLabel = "Your post description"
        body.addSubview(descriptionPlaceholder); descriptionPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([descriptionPlaceholder.topAnchor.constraint(equalTo: body.topAnchor, constant: 18), descriptionPlaceholder.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 18), descriptionPlaceholder.trailingAnchor.constraint(lessThanOrEqualTo: body.trailingAnchor, constant: -18)])
        descriptionPlaceholder.isUserInteractionEnabled = false
        counter.textAlignment = .right
        publishButton = CommunityUI.button("Release", primary: true) { [weak self] in self?.confirmPublish() }
        publishButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        let footer = UIView()
        footer.addSubview(publishButton); publishButton.translatesAutoresizingMaskIntoConstraints = false
        costBadge.backgroundColor = Theme.yellow; costBadge.textAlignment = .center
        costBadge.layer.cornerRadius = 16; costBadge.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]; costBadge.clipsToBounds = true
        footer.addSubview(costBadge); costBadge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([publishButton.topAnchor.constraint(equalTo: footer.topAnchor, constant: 14), publishButton.leadingAnchor.constraint(equalTo: footer.leadingAnchor), publishButton.trailingAnchor.constraint(equalTo: footer.trailingAnchor), publishButton.bottomAnchor.constraint(equalTo: footer.bottomAnchor), costBadge.leadingAnchor.constraint(equalTo: footer.leadingAnchor), costBadge.topAnchor.constraint(equalTo: footer.topAnchor), costBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 116), costBadge.heightAnchor.constraint(greaterThanOrEqualToConstant: 28)])
        installBottomAccessory(footer)
        render()
    }
    override func reload() { refresh.endRefreshing(); render() }
    override func invalidateContent() {
        cancelSubmission()
        resetDraft()
        super.invalidateContent()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true {
            cancelSubmission()
        }
    }
    private func cancelSubmission() {
        submissionAttempt = nil
        submissionTask?.cancel()
        submissionTask = nil
        busy = false
    }
    private func render() {
        guard isViewLoaded else { return }
        clearContent()
        navigationItem.leftBarButtonItem?.isEnabled = !busy
        // Keep the reference media frame first. Mode selection lives in its
        // add-media action instead of adding another row above the layout.
        configureContent(horizontal: 21, top: 30)
        content.addArrangedSubview(mediaPanel())
        body.isEditable = !busy && submittedPayload == nil
        descriptionPlaceholder.isHidden = !(body.text ?? "").isEmpty
        content.addArrangedSubview(body)
        counter.text = "\((body.text ?? "").unicodeScalars.count) / 5,000"
        if counter.superview == nil {
            body.addSubview(counter); counter.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([counter.heightAnchor.constraint(equalToConstant: 18), counter.trailingAnchor.constraint(equalTo: body.frameLayoutGuide.trailingAnchor, constant: -14), counter.bottomAnchor.constraint(equalTo: body.frameLayoutGuide.bottomAnchor, constant: -8)])
        }
        if isVideo {
            let sharing = UISwitch(); sharing.isOn = allowSharing; sharing.onTintColor = Theme.color(0xA269DE)
            sharing.isEnabled = !busy && submittedPayload == nil
            sharing.accessibilityLabel = "Allow sharing"
            sharing.addAction(UIAction { [weak self, weak sharing] _ in guard let self else { return }; allowSharing = sharing?.isOn ?? true; requestID = UUID().uuidString }, for: .valueChanged)
            let description = CommunityUI.stack([CommunityUI.label("Allow sharing", size: 16, weight: .semibold), CommunityUI.label("Allow friends and public links to share this video.", size: 12, color: Theme.muted)], spacing: 4)
            let row = CommunityUI.stack([description, sharing], axis: .horizontal, spacing: 14); row.alignment = .center
            content.addArrangedSubview(row)
        }
        // Fees are visible in the original badge and confirmed before submission.
        // Limits/refund terms remain in the actual confirmation flow.
        content.addArrangedSubview(status)
        status.isHidden = (status.text ?? "").isEmpty
        publishButton.configuration?.title = busy ? "Publishing…" : (submittedPayload == nil ? "Release" : "Retry submission")
        publishButton.configuration?.showsActivityIndicator = busy
        publishButton.isEnabled = !busy && confirmedSubmission == nil
        costBadge.isHidden = !isVideo
        costBadge.isUserInteractionEnabled = isVideo
        if costBadge.gestureRecognizers?.isEmpty != false {
            costBadge.addGestureRecognizer(CommunityTap { [weak self] in guard let self else { return }; requireLogin { AppCoordinator.shared.showWallet(from: self) } })
        }
    }
    private func modeSelector() -> UIView {
        let row = CommunityUI.stack(axis: .horizontal, spacing: 12)
        row.distribution = .fillEqually
        for video in [false, true] {
            let selected = video == isVideo
            var style = UIButton.Configuration.filled()
            style.title = video ? "Short video · 50 ◇" : "Update · Free"
            style.image = UIImage(systemName: video ? "video.badge.plus" : "photo.badge.plus")
            style.imagePadding = 7
            style.cornerStyle = .capsule
            style.baseForegroundColor = selected ? .white : Theme.text
            style.baseBackgroundColor = selected ? .black : .white
            style.background.strokeColor = UIColor.black.withAlphaComponent(selected ? 0 : 0.18)
            style.background.strokeWidth = 0.5
            style.contentInsets = .init(top: 11, leading: 10, bottom: 11, trailing: 10)
            style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var result = incoming
                result.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 13, weight: .medium))
                return result
            }
            let button = UIButton(configuration: style, primaryAction: UIAction { [weak self] _ in
                guard let self, !self.busy, self.submittedPayload == nil, self.isVideo != video else { return }
                self.isVideo = video
                self.clearMedia()
                self.requestID = UUID().uuidString
                self.status.text = ""
                self.render()
            })
            button.isEnabled = !busy && submittedPayload == nil
            button.accessibilityTraits = selected ? [.button, .selected] : .button
            button.accessibilityLabel = video ? "Short video, publishing costs 50 diamonds" : "Photo or text update, free"
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            row.addArrangedSubview(button)
        }
        return row
    }
    private func mediaPanel() -> UIView {
        let container = UIView()
        let panel = UIView(); panel.backgroundColor = .white
        panel.layer.cornerRadius = 20; panel.layer.borderWidth = 0.5; panel.layer.borderColor = UIColor.black.cgColor
        container.addSubview(panel); panel.translatesAutoresizingMaskIntoConstraints = false
        let preferredWidth = panel.widthAnchor.constraint(equalToConstant: 250); preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([panel.topAnchor.constraint(equalTo: container.topAnchor), panel.bottomAnchor.constraint(equalTo: container.bottomAnchor), panel.centerXAnchor.constraint(equalTo: container.centerXAnchor), preferredWidth, panel.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor), panel.heightAnchor.constraint(equalTo: panel.widthAnchor, multiplier: 1.2)])
        if let cover {
            let preview = UIImageView(image: cover); preview.contentMode = .scaleAspectFill; preview.clipsToBounds = true; preview.layer.cornerRadius = 20
            panel.addSubview(preview); preview.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([preview.topAnchor.constraint(equalTo: panel.topAnchor), preview.bottomAnchor.constraint(equalTo: panel.bottomAnchor), preview.leadingAnchor.constraint(equalTo: panel.leadingAnchor), preview.trailingAnchor.constraint(equalTo: panel.trailingAnchor)])
            let remove = CommunityUI.icon("xmark.circle.fill", label: "Remove media") { [weak self] in self?.clearMedia(); self?.render() }
            remove.isEnabled = !busy && submittedPayload == nil
            remove.backgroundColor = .white; remove.layer.cornerRadius = 22
            panel.addSubview(remove); remove.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([remove.topAnchor.constraint(equalTo: panel.topAnchor, constant: 4), remove.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -4)])
            if isVideo {
                let play = CommunityUI.button("Preview", symbol: "play.fill") { [weak self] in self?.previewVideo() }
                panel.addSubview(play); play.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([play.centerXAnchor.constraint(equalTo: panel.centerXAnchor), play.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -16)])
            }
        } else {
            let add = CommunityUI.icon("arrow.up.circle", label: isVideo ? "Add video" : "Add photo") { [weak self] in self?.mediaSources() }
            let label = CommunityUI.label("Add to", size: 12, weight: .regular); label.textAlignment = .center
            let stack = CommunityUI.stack([add, label], spacing: 8); stack.alignment = .center
            panel.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
            let helper = CommunityUI.label("Post an update or a video", size: 11, color: Theme.text); helper.textAlignment = .center
            panel.addSubview(helper); helper.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: panel.centerXAnchor), stack.centerYAnchor.constraint(equalTo: panel.centerYAnchor), helper.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12), helper.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12), helper.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -24)])
            panel.addGestureRecognizer(CommunityTap { [weak self] in self?.mediaSources() })
        }
        panel.isUserInteractionEnabled = !busy && submittedPayload == nil
        return container
    }
    private func mediaSources() {
        guard !busy, submittedPayload == nil, presentedViewController == nil else { return }
        let menu = UIAlertController(title: isVideo ? "Add video" : "Add photo", message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: isVideo ? "Switch to photo update · Free" : "Switch to short video · 50 diamonds", style: .default) { [weak self] _ in
            guard let self else { return }; isVideo.toggle(); clearMedia(); requestID = UUID().uuidString; render()
        })
        menu.addAction(UIAlertAction(title: "Choose from library", style: .default) { [weak self] _ in self?.chooseMedia() })
        menu.addAction(UIAlertAction(title: isVideo ? "Record video" : "Take photo", style: .default) { [weak self] _ in self?.camera() })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        CommunityUI.present(menu, from: self)
    }
    private func clearMedia() {
        mediaData = nil
        cover = nil
        coverData = nil
        uploadedMediaID = nil
        uploadedCoverID = nil
        mediaAwaitingVerificationID = nil
        coverAwaitingVerificationID = nil
    }
    private func resetDraft() {
        clearMedia()
        body.text = ""
        submittedPayload = nil
        confirmedSubmission = nil
        requestID = UUID().uuidString
        allowSharing = true
        busy = false
        status.text = ""
    }
    private func chooseMedia() {
        guard !busy, submittedPayload == nil else { return }
        selectionEpoch = SessionStore.shared.generation
        if !isVideo {
            imagePicker.present(from: self) { [weak self] data, image in
                guard let self else { return }
                mediaData = data
                cover = image
                render()
            }
            return
        }
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .videos
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        busy = true
        let epoch = selectionEpoch
        status.text = "Preparing your video…"
        render()
        provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] source, error in
            guard let source else {
                Task { @MainActor in
                    guard epoch == SessionStore.shared.generation else { return }
                    self?.busy = false; self?.showError(error ?? CommunityUI.error("The selected video could not be read.")); self?.render()
                }
                return
            }
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
            do {
                try FileManager.default.copyItem(at: source, to: temporary)
                Task { @MainActor in
                    guard epoch == SessionStore.shared.generation else { try? FileManager.default.removeItem(at: temporary); return }
                    guard let self else { try? FileManager.default.removeItem(at: temporary); return }
                    await self.prepareVideo(temporary)
                }
            } catch {
                Task { @MainActor in
                    guard epoch == SessionStore.shared.generation else { return }
                    self?.busy = false; self?.showError(error); self?.render()
                }
            }
        }
    }
    private func prepareVideo(_ source: URL) async {
        defer { try? FileManager.default.removeItem(at: source) }
        let epoch = SessionStore.shared.generation
        do {
            let prepared = try await CommunityVideoPreparation.prepare(source)
            guard epoch == SessionStore.shared.generation else { return }
            mediaData = prepared.data
            cover = prepared.cover
            coverData = prepared.cover.jpegData(compressionQuality: 0.85)
            uploadedMediaID = nil
            uploadedCoverID = nil
            mediaAwaitingVerificationID = nil
            coverAwaitingVerificationID = nil
            status.text = "Video ready. Review your preview before publishing."
        } catch { status.text = "Video preparation failed."; showError(error) }
        busy = false
        render()
    }
    private func camera() {
        guard !busy, submittedPayload == nil else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { showError(CommunityUI.error("A camera is not available on this device.")); return }
        selectionEpoch = SessionStore.shared.generation
        let epoch = selectionEpoch
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cameraGranted = await AVCaptureDevice.requestAccess(for: .video)
            guard epoch == SessionStore.shared.generation else { return }
            guard cameraGranted else { showError(CommunityUI.error("Allow camera access in iOS Settings to capture media.")); return }
            if isVideo {
                let microphoneGranted = await AVCaptureDevice.requestAccess(for: .audio)
                guard epoch == SessionStore.shared.generation else { return }
                guard microphoneGranted else { showError(CommunityUI.error("Allow microphone access in iOS Settings to record video with sound.")); return }
            }
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = self
            picker.mediaTypes = [isVideo ? UTType.movie.identifier : UTType.image.identifier]
            if isVideo {
                picker.cameraCaptureMode = .video
                picker.videoMaximumDuration = 60
                picker.videoQuality = .typeHigh
            }
            present(picker, animated: true)
        }
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        guard selectionEpoch == SessionStore.shared.generation else {
            if let url = info[.mediaURL] as? URL { try? FileManager.default.removeItem(at: url) }
            return
        }
        if let url = info[.mediaURL] as? URL {
            busy = true
            status.text = "Preparing your video…"
            render()
            Task { @MainActor [weak self] in await self?.prepareVideo(url) }
        } else if let image = info[.originalImage] as? UIImage {
            let ratio = min(1, 1600 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            mediaData = resized.jpegData(compressionQuality: 0.85)
            cover = resized
            render()
        }
    }
    private func previewVideo() {
        guard isVideo, let mediaData else { return }
        do {
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
            try mediaData.write(to: temporary)
            let preview = CommunityPickedVideoPreview(url: temporary)
            present(preview, animated: true) { preview.player?.play() }
        } catch { showError(error) }
    }
    private func confirmPublish() {
        guard !busy else { return }
        requireLogin { [weak self] in
            guard let self else { return }
            guard submittedPayload != nil || mediaData != nil || !(body.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { showError(CommunityUI.error("Add a photo or write something before publishing.")); return }
            if submittedPayload == nil, (body.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > 5000 {
                showError(CommunityUI.error("Keep your post description within 5,000 characters.")); return
            }
            guard !isVideo || mediaData != nil else { showError(CommunityUI.error("Choose a video before publishing.")); return }
            if submittedPayload != nil { publish(); return }
            let confirm = UIAlertController(title: isVideo ? "Publish for 50 diamonds?" : "Publish this update?", message: "Your post will be submitted for review.", preferredStyle: .alert)
            confirm.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            confirm.addAction(UIAlertAction(title: "Publish", style: .default) { [weak self] _ in self?.publish() })
            present(confirm, animated: true)
        }
    }
    private func publish() {
        guard !busy else { return }
        guard let account = SessionStore.shared.user?.text("id") else { return }
        let epoch = SessionStore.shared.generation
        let attempt = UUID()
        submissionAttempt = attempt
        busy = true
        status.text = submittedPayload == nil ? "Preparing your update…" : "Checking your submission…"
        render()
        submissionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if submissionAttempt == attempt {
                    submissionAttempt = nil
                    submissionTask = nil
                    busy = false
                    if confirmedSubmission == nil { render() }
                }
            }
            guard acceptsSubmission(attempt, account: account, epoch: epoch) else { return }
            do {
                if submittedPayload == nil {
                    if uploadedMediaID == nil, let data = mediaData {
                        let media = try await uploadDraftMedia(data, isCover: false, attempt: attempt, account: account, epoch: epoch)
                        guard acceptsSubmission(attempt, account: account, epoch: epoch) else { return }
                        uploadedMediaID = media.text("id")
                        guard uploadedMediaID?.isEmpty == false else { throw CommunityUI.error("The media service did not return an upload identifier.") }
                        mediaAwaitingVerificationID = nil
                    }
                    if isVideo, uploadedCoverID == nil, let coverData {
                        let cover = try await uploadDraftMedia(coverData, isCover: true, attempt: attempt, account: account, epoch: epoch)
                        guard acceptsSubmission(attempt, account: account, epoch: epoch) else { return }
                        uploadedCoverID = cover.text("id")
                        guard uploadedCoverID?.isEmpty == false else { throw CommunityUI.error("The media service did not return a cover identifier.") }
                        coverAwaitingVerificationID = nil
                    }
                    var payload: Row = ["kind": isVideo ? "video" : "post", "body": (body.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines), "media_ids": uploadedMediaID.map { [$0] } ?? [], "request_id": requestID]
                    if isVideo { payload["allow_sharing"] = allowSharing }
                    if let uploadedCoverID, !uploadedCoverID.isEmpty { payload["thumbnail_media_id"] = uploadedCoverID }
                    submittedPayload = payload
                }
                guard acceptsSubmission(attempt, account: account, epoch: epoch), let submittedPayload else { return }
                status.text = isVideo ? "Submitting and confirming the publishing fee…" : "Submitting your update…"
                let result = try await APIClient.shared.call("posts.publish", submittedPayload)
                guard acceptsSubmission(attempt, account: account, epoch: epoch) else { return }
                guard UUID(uuidString: result.text("id")) != nil,
                      result.text("kind") == (isVideo ? "video" : "post"),
                      ["pending_review", "published", "rejected", "hidden"].contains(result.text("status")) else {
                    throw CommunityUI.error("The service has not confirmed this post and its review status. Retry to check the same submission.")
                }
                confirmedSubmission = ConfirmedSubmission(post: result, accountID: account, epoch: epoch)
                busy = false
                switch result.text("status") {
                case "published": status.text = "Published. Open your post to view it."
                case "pending_review": status.text = "Submitted for review. Your post will be visible to the community after approval."
                default: status.text = "Submission confirmed. Open your post to view its review status."
                }
                render()
                CommunityUI.notify()
                let success = PublishSuccessViewController(status: result.text("status")) { [weak self] in self?.openConfirmedPost() }
                present(success, animated: true)
            } catch {
                guard acceptsSubmission(attempt, account: account, epoch: epoch) else { return }
                if submittedPayload != nil {
                    status.text = "Submission not confirmed. Retry checks the same submission; your draft is kept unchanged."
                } else if (error as? APIError)?.code == "invalid_media" {
                    status.text = "The file could not be verified. Remove it and choose a supported file."
                } else if mediaAwaitingVerificationID != nil || coverAwaitingVerificationID != nil {
                    status.text = "File verification was not confirmed. Retry to continue without uploading it again."
                } else {
                    status.text = "Upload interrupted. Your draft is still here."
                }
                showError(error)
            }
        }
    }
    private func acceptsSubmission(_ attempt: UUID, account: String, epoch: Int) -> Bool {
        submissionAttempt == attempt && epoch == SessionStore.shared.generation &&
            account == SessionStore.shared.user?.text("id") && !Task.isCancelled
    }
    private func openConfirmedPost() {
        guard let submission = confirmedSubmission,
              submission.epoch == SessionStore.shared.generation,
              submission.accountID == SessionStore.shared.user?.text("id") else { close(); return }
        guard let navigationController else {
            showError(CommunityUI.error("Your post was saved. Open My posts to view its review status."))
            return
        }
        let post = submission.post
        let detail: UIViewController = post.text("kind") == "video" ? VideoDetailViewController(videoID: post.text("id")) : CommunityPostDetailViewController(postID: post.text("id"))
        resetDraft()
        render()
        navigationController.pushViewController(detail, animated: true)
    }
    private func uploadDraftMedia(_ data: Data, isCover: Bool, attempt: UUID, account: String, epoch: Int) async throws -> Row {
        let video = isVideo && !isCover
        let name = isCover ? "cover" : (video ? "video" : "photo")
        let awaitingID = isCover ? coverAwaitingVerificationID : mediaAwaitingVerificationID
        return try await APIClient.shared.upload(data: data, mimeType: video ? "video/mp4" : "image/jpeg",
                                                 purpose: video ? "video" : "post", uploadedMediaID: awaitingID) { [weak self] progress in
            guard let self, acceptsSubmission(attempt, account: account, epoch: epoch) else { return }
            switch progress {
            case .preparing:
                status.text = "Preparing \(name) upload…"
            case .uploading(let sent, let total):
                status.text = "Uploading \(name) · \(sent * 100 / total)%"
            case .verifying(let mediaID):
                if isCover { coverAwaitingVerificationID = mediaID }
                else { mediaAwaitingVerificationID = mediaID }
                status.text = "Verifying \(name)…"
            }
        }
    }
    func textViewDidChange(_ textView: UITextView) {
        descriptionPlaceholder.isHidden = !(body.text ?? "").isEmpty
        counter.text = "\((body.text ?? "").unicodeScalars.count) / 5,000"
        if submittedPayload == nil { requestID = UUID().uuidString }
    }
    @objc private func closeDraft() {
        guard !busy else { return }
        if mediaData == nil && (body.text ?? "").isEmpty && submittedPayload == nil { close(); return }
        let alert = UIAlertController(title: "Close this draft?", message: submittedPayload == nil ? "Your unsent draft is kept only while this page is open." : "A submitted request may still be processing. Your account's posts and wallet remain the source of its final status.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Keep editing", style: .cancel))
        alert.addAction(UIAlertAction(title: "Close", style: .destructive) { [weak self] _ in self?.close() })
        present(alert, animated: true)
    }
    private func close() {
        if navigationController?.presentingViewController != nil { navigationController?.dismiss(animated: true) }
        else { navigationController?.popViewController(animated: true) }
    }
    deinit { submissionTask?.cancel() }
}

@MainActor
private final class PublishSuccessViewController: UIViewController {
    private let status: String
    private let finished: () -> Void
    init(status: String, finished: @escaping () -> Void) {
        self.status = status; self.finished = finished
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen; modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        let paper = UIView()
        let artwork = UIImageView(image: UIImage(named: "PublishNotebookArtwork")); artwork.contentMode = .scaleToFill; artwork.isAccessibilityElement = false
        paper.addSubview(artwork); artwork.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([artwork.topAnchor.constraint(equalTo: paper.topAnchor), artwork.bottomAnchor.constraint(equalTo: paper.bottomAnchor), artwork.leadingAnchor.constraint(equalTo: paper.leadingAnchor), artwork.trailingAnchor.constraint(equalTo: paper.trailingAnchor)])
        view.addSubview(paper); paper.translatesAutoresizingMaskIntoConstraints = false
        let heading: String
        let message: String
        switch status {
        case "published": heading = "Published!"; message = "Your post is now available to the community. Tap OK to view it."
        case "rejected": heading = "Not approved"; message = "This submission was not approved. Tap OK to view its current status."
        case "hidden": heading = "Post hidden"; message = "This post is currently hidden. Tap OK to view its current status."
        default: heading = "Submitted for review"; message = "Your post is saved and will be visible to the community after approval. Tap OK to view its review status."
        }
        let title = CommunityUI.label(heading, size: 22, weight: .bold, color: .black); title.textAlignment = .center
        let caption = CommunityUI.label(message, size: 16, color: .black); caption.textAlignment = .center
        let done = CommunityUI.button("OK", primary: true) { [weak self] in
            guard let self else { return }
            self.dismiss(animated: true) { self.finished() }
        }
        let content = CommunityUI.stack([title, caption, done], spacing: 26); content.alignment = .center
        paper.addSubview(content); content.translatesAutoresizingMaskIntoConstraints = false
        let paperWidth = paper.widthAnchor.constraint(equalToConstant: 305); paperWidth.priority = .defaultHigh
        let aspect = paper.heightAnchor.constraint(equalTo: paper.widthAnchor, multiplier: 668.0 / 610.0); aspect.priority = .defaultHigh
        NSLayoutConstraint.activate([paper.centerXAnchor.constraint(equalTo: view.centerXAnchor), paper.centerYAnchor.constraint(equalTo: view.centerYAnchor), paperWidth, paper.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48), aspect, content.topAnchor.constraint(equalTo: paper.topAnchor, constant: 60), content.bottomAnchor.constraint(lessThanOrEqualTo: paper.bottomAnchor, constant: -56), content.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 54), content.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -28), done.widthAnchor.constraint(greaterThanOrEqualToConstant: 106)])
        view.accessibilityViewIsModal = true
    }
}

@MainActor
private enum CommunityVideoPreparation {
    struct Prepared { let data: Data; let cover: UIImage }
    static func prepare(_ source: URL) async throws -> Prepared {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, duration <= 60.05 else { throw CommunityUI.error("Choose a video that is 60 seconds or shorter.") }
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1920x1080) else { throw CommunityUI.error("This video format cannot be prepared on this device.") }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        exporter.fileLengthLimit = 100 * 1024 * 1024
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            exporter.exportAsynchronously {
                if exporter.status == .completed { continuation.resume() }
                else { continuation.resume(throwing: exporter.error ?? NSError(domain: "Video", code: 1, userInfo: [NSLocalizedDescriptionKey: "Video compression did not complete."])) }
            }
        }
        let size = (try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0, size <= 100 * 1024 * 1024 else { throw CommunityUI.error("The prepared video must be no larger than 100 MB.") }
        let preparedAsset = AVURLAsset(url: output)
        let generator = AVAssetImageGenerator(asset: preparedAsset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1080, height: 1080)
        let cover: UIImage = try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: .zero)]) { _, image, _, result, error in
                if let image, result == .succeeded { continuation.resume(returning: UIImage(cgImage: image)) }
                else { continuation.resume(throwing: error ?? NSError(domain: "Video", code: 2, userInfo: [NSLocalizedDescriptionKey: "A cover could not be generated for this video."])) }
            }
        }
        return Prepared(data: try Data(contentsOf: output), cover: cover)
    }
}

@MainActor
private final class CommunityPickedVideoPreview: AVPlayerViewController {
    private let temporaryURL: URL
    init(url: URL) { temporaryURL = url; super.init(nibName: nil, bundle: nil); player = AVPlayer(url: url) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        try? FileManager.default.removeItem(at: temporaryURL)
    }
    deinit { try? FileManager.default.removeItem(at: temporaryURL) }
}
