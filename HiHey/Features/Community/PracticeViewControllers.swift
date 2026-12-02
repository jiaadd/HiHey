import UIKit

private struct PracticeChoice {
    let value: String
    let title: String
}

private enum PracticeDate {
    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.firstWeekday = 2
        value.minimumDaysInFirstWeek = 4
        value.timeZone = .current
        return value
    }

    static func weekStart(containing date: Date = Date()) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    static func addingDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func parse(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value), iso(date) == value else { return nil }
        return date
    }

    static func display(_ date: Date, format: String = "MMM d, yyyy") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    static func weekTitle(_ monday: Date) -> String {
        "\(display(monday, format: "MMM d")) – \(display(addingDays(6, to: monday)))"
    }

    static var todayWeekday: Int { (calendar.component(.weekday, from: Date()) + 5) % 7 + 1 }

    static func latestJournalDate() -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let tomorrow = utc.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let components = utc.dateComponents([.year, .month, .day], from: tomorrow)
        return calendar.date(from: components) ?? Date()
    }
}

@MainActor
private enum PracticeUI {
    static let focuses = [PracticeChoice(value: "general", title: "General"), PracticeChoice(value: "flexibility", title: "Flexibility"), PracticeChoice(value: "strength", title: "Strength"), PracticeChoice(value: "balance", title: "Balance"), PracticeChoice(value: "calm", title: "Calm")]
    static let styles = [PracticeChoice(value: "flow", title: "Flow"), PracticeChoice(value: "hatha", title: "Hatha"), PracticeChoice(value: "yin", title: "Yin"), PracticeChoice(value: "restorative", title: "Restorative"), PracticeChoice(value: "breathwork", title: "Breathwork"), PracticeChoice(value: "other", title: "Other")]
    static let moods = [PracticeChoice(value: "calm", title: "Calm"), PracticeChoice(value: "energized", title: "Energized"), PracticeChoice(value: "balanced", title: "Balanced"), PracticeChoice(value: "tired", title: "Tired")]
    static let weekdayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    static func choiceTitle(_ value: String, in choices: [PracticeChoice]) -> String {
        choices.first(where: { $0.value == value })?.title ?? value.capitalized
    }

    static func weekdays(_ row: Row) -> [Int] {
        (row["weekdays"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? Int) }.filter { (1...7).contains($0) }.sorted()
    }

    static func button(_ title: String, symbol: String? = nil, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
        let button = CommunityUI.button(title, symbol: symbol, action: action)
        button.configuration?.baseBackgroundColor = primary ? Theme.purple : Theme.lavender.withAlphaComponent(0.30)
        button.configuration?.baseForegroundColor = .black
        button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var result = incoming
            result.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 16, weight: .semibold))
            return result
        }
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        return button
    }

    static func card(_ child: UIView, purple: Bool = false) -> UIView {
        let card = CommunityUI.card(child, color: purple ? Theme.lavender.withAlphaComponent(0.30) : .white)
        card.layer.cornerRadius = 20
        card.layer.borderWidth = 0.75
        card.layer.borderColor = Theme.lavender.cgColor
        return card
    }

    static func introduction(_ title: String, detail: String) -> UIView {
        CommunityUI.stack([CommunityUI.label(title, size: 27, weight: .bold), CommunityUI.label(detail, size: 15, color: Theme.muted)], spacing: 7)
    }

    static func loading(_ text: String) -> UIView {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.color = .black
        indicator.startAnimating()
        let line = CommunityUI.stack([indicator, CommunityUI.label(text, size: 14, color: Theme.muted), UIView()], axis: .horizontal, spacing: 10)
        line.alignment = .center
        return line
    }

    static func state(_ title: String, detail: String, symbol: String) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .light)))
        icon.tintColor = Theme.color(0x8356AB)
        icon.contentMode = .scaleAspectFit
        icon.heightAnchor.constraint(equalToConstant: 42).isActive = true
        return card(CommunityUI.stack([icon, CommunityUI.label(title, size: 20, weight: .semibold), CommunityUI.label(detail, size: 15, color: Theme.muted)], spacing: 10))
    }

    static func failure(_ message: String, retry: @escaping () -> Void) -> UIView {
        card(CommunityUI.stack([CommunityUI.label(message, size: 15), button("Try again", symbol: "arrow.clockwise", action: retry)], spacing: 12))
    }

    static func weekPicker(_ monday: Date, change: @escaping (Date) -> Void) -> UIView {
        let previous = CommunityUI.icon("chevron.left", label: "Previous week") { change(PracticeDate.addingDays(-7, to: monday)) }
        let next = CommunityUI.icon("chevron.right", label: "Next week") { change(PracticeDate.addingDays(7, to: monday)) }
        let isCurrentWeek = PracticeDate.iso(monday) == PracticeDate.iso(PracticeDate.weekStart())
        let label = CommunityUI.label(isCurrentWeek ? "This week" : "Selected week", size: 13, weight: .semibold, color: Theme.muted)
        let dates = CommunityUI.label(PracticeDate.weekTitle(monday), size: 15, weight: .semibold)
        label.textAlignment = .center
        dates.textAlignment = .center
        let text = CommunityUI.stack([label, dates], spacing: 4)
        let line = CommunityUI.stack([previous, text, next], axis: .horizontal, spacing: 3)
        line.alignment = .center
        let stack = CommunityUI.stack([line], spacing: 7)
        if !isCurrentWeek {
            stack.addArrangedSubview(button("Back to this week") { change(PracticeDate.weekStart()) })
        }
        return card(stack)
    }

    static func fieldSection(_ title: String, field: UIView, hint: String? = nil) -> UIView {
        let stack = CommunityUI.stack([CommunityUI.label(title, size: 15, weight: .semibold), field], spacing: 8)
        if let hint { stack.addArrangedSubview(CommunityUI.label(hint, size: 13, color: Theme.muted)) }
        return stack
    }

    static func configureField(_ field: UITextField, label: String) {
        field.accessibilityLabel = label
        field.borderStyle = .none
        field.backgroundColor = .white
        field.layer.cornerRadius = 12
        field.layer.borderWidth = 0.75
        field.layer.borderColor = Theme.lavender.cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        field.leftViewMode = .always
        field.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        field.rightViewMode = .always
        field.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 16))
        field.adjustsFontForContentSizeCategory = true
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
    }

    static func configureChoice(_ button: UIButton, value: String, choices: [PracticeChoice], label: String, change: @escaping (String) -> Void) {
        var configuration = UIButton.Configuration.filled()
        configuration.title = choiceTitle(value, in: choices)
        configuration.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 10
        configuration.baseBackgroundColor = .white
        configuration.baseForegroundColor = Theme.text
        configuration.cornerStyle = .fixed
        configuration.background.cornerRadius = 12
        configuration.background.strokeWidth = 0.75
        configuration.background.strokeColor = Theme.lavender
        configuration.contentInsets = .init(top: 15, leading: 14, bottom: 15, trailing: 14)
        button.configuration = configuration
        button.contentHorizontalAlignment = .leading
        button.accessibilityLabel = label
        button.accessibilityValue = choiceTitle(value, in: choices)
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(children: choices.map { choice in
            UIAction(title: choice.title, state: choice.value == value ? .on : .off) { _ in change(choice.value) }
        })
    }

    static func options(label: String, edit: @escaping () -> Void, delete: @escaping () -> Void) -> UIButton {
        let button = CommunityUI.icon("ellipsis", label: label) {}
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(children: [
            UIAction(title: "Edit", image: UIImage(systemName: "pencil")) { _ in edit() },
            UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in delete() }
        ])
        return button
    }
}

/// Each pushed page belongs to the session that opened it, including its drafts.
/// Screen data never moves into a different account when a sign-in changes.
@MainActor
class PracticePrivateScreen: CommunityScreen {
    private var practiceAccountID = SessionStore.shared.user?.text("id") ?? ""
    private let practiceSessionGeneration = SessionStore.shared.generation
    private var deletionTask: Task<Void, Never>?
    private var sessionInvalidated = false
    private(set) var deletionInFlight = false

    var accountIsCurrent: Bool {
        !practiceAccountID.isEmpty && SessionStore.shared.isSignedIn && practiceAccountID == SessionStore.shared.user?.text("id") && practiceSessionGeneration == SessionStore.shared.generation
    }

    override init(nibName nibNameOrNil: String? = nil, bundle nibBundleOrNil: Bundle? = nil) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        hidesBottomBarWhenPushed = true
        configureContent(horizontal: 18, top: 18)
        content.spacing = 16
    }

    @discardableResult func requireCurrentAccount() -> Bool {
        guard accountIsCurrent else {
            if !sessionInvalidated { invalidateContent() }
            refresh.endRefreshing()
            navigationItem.rightBarButtonItem = nil
            clearContent()
            content.addArrangedSubview(PracticeUI.state("Open your practice again", detail: "Your session has changed. Return to Me to open your private plans and journal.", symbol: "lock"))
            content.addArrangedSubview(PracticeUI.button("Back to Me") { [weak self] in self?.navigationController?.popToRootViewController(animated: true) })
            return false
        }
        return true
    }

    override func invalidateContent() {
        sessionInvalidated = true
        practiceAccountID = ""
        deletionTask?.cancel()
        deletionTask = nil
        deletionInFlight = false
        navigationItem.prompt = nil
        content.isUserInteractionEnabled = true
        refresh.isEnabled = true
        viewIfLoaded?.endEditing(true)
        super.invalidateContent()
    }

    func openPracticePlans() {
        guard requireCurrentAccount(), let navigationController else { return }
        if let existing = navigationController.viewControllers.last(where: { $0 is PracticePlansViewController }) {
            navigationController.popToViewController(existing, animated: true)
        } else { push(PracticePlansViewController()) }
    }

    func openPracticeJournal() {
        guard requireCurrentAccount(), let navigationController else { return }
        if let existing = navigationController.viewControllers.last(where: { $0 is PracticeJournalViewController }) {
            navigationController.popToViewController(existing, animated: true)
        } else { push(PracticeJournalViewController()) }
    }

    func confirmDelete(action: String, id: String, title: String, message: String) {
        guard requireCurrentAccount(), !deletionInFlight, !id.isEmpty else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in self?.deleteRecord(action: action, id: id) })
        present(alert, animated: true)
    }

    private func deleteRecord(action: String, id: String) {
        guard requireCurrentAccount(), !deletionInFlight else { return }
        deletionInFlight = true
        navigationItem.prompt = "Deleting…"
        navigationItem.rightBarButtonItem?.isEnabled = false
        content.isUserInteractionEnabled = false
        refresh.isEnabled = false
        deletionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if accountIsCurrent {
                    deletionInFlight = false
                    navigationItem.prompt = nil
                    navigationItem.rightBarButtonItem?.isEnabled = true
                    content.isUserInteractionEnabled = true
                    refresh.isEnabled = true
                }
            }
            do {
                guard accountIsCurrent, !Task.isCancelled else { return }
                let result = try await APIClient.shared.call(action, ["id": id])
                guard accountIsCurrent, !Task.isCancelled else { return }
                guard result.flag("deleted") else { throw CommunityUI.error("The deletion could not be confirmed. Refresh to check your records.") }
                CommunityUI.notify()
            } catch {
                guard accountIsCurrent, !(error is CancellationError) else { return }
                let alert = UIAlertController(title: "Could not confirm deletion", message: error.localizedDescription + "\n\nRefresh to check your records, or try deleting again.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Refresh", style: .default) { [weak self] _ in self?.reload() })
                alert.addAction(UIAlertAction(title: "Try again", style: .destructive) { [weak self] _ in self?.deleteRecord(action: action, id: id) })
                if presentedViewController == nil { present(alert, animated: true) }
            }
        }
    }

    deinit { deletionTask?.cancel() }
}

@MainActor
final class PracticePlansViewController: PracticePrivateScreen {
    private var rows: [Row] = []
    private var monday = PracticeDate.weekStart()
    private var resultWeek: String?
    private var loaded = false
    private var loading = false
    private var loadError: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Practice plans"
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "New", primaryAction: UIAction { [weak self] _ in self?.newPlan() })
        navigationItem.rightBarButtonItem?.accessibilityLabel = "New practice plan"
    }

    override func invalidateContent() {
        rows = []
        loaded = false
        loading = false
        loadError = nil
        monday = PracticeDate.weekStart()
        resultWeek = nil
        super.invalidateContent()
    }

    override func reload() {
        guard requireCurrentAccount() else { return }
        let generation = beginLoad()
        let week = PracticeDate.iso(monday)
        loading = true
        loadError = nil
        render()
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let result = try await APIClient.shared.list("practice.plans.list", ["week_start": week])
                guard accepts(generation), accountIsCurrent else { return }
                rows = result
                resultWeek = week
                loaded = true
                loading = false
                render()
            } catch {
                guard accepts(generation), accountIsCurrent else { return }
                loading = false
                loadError = error.localizedDescription
                render()
            }
        }
    }

    private func render() {
        guard requireCurrentAccount() else { return }
        clearContent()
        content.addArrangedSubview(PracticeUI.introduction("Find your weekly rhythm", detail: "Choose the days that work for you. Your plans are private."))
        content.addArrangedSubview(PracticeUI.weekPicker(monday) { [weak self] date in
            guard let self, requireCurrentAccount(), !deletionInFlight else { return }
            monday = date
            reload()
        })
        content.addArrangedSubview(PracticeUI.button("Open practice journal", symbol: "book.closed") { [weak self] in
            self?.openPracticeJournal()
        })
        if loading { content.addArrangedSubview(PracticeUI.loading(loaded ? "Refreshing your plans…" : "Loading your plans…")) }
        if let loadError {
            content.addArrangedSubview(PracticeUI.failure("Could not refresh your plans.\n" + loadError) { [weak self] in self?.reload() })
        }
        if loaded, rows.isEmpty, !loading, loadError == nil {
            content.addArrangedSubview(PracticeUI.state("A rhythm that's yours", detail: "Create your first plan, choose practice days, and log each session when you're done.", symbol: "calendar"))
            content.addArrangedSubview(PracticeUI.button("Create a plan", symbol: "plus", primary: true) { [weak self] in self?.newPlan() })
        }
        for row in rows { content.addArrangedSubview(planCard(row)) }
        if loaded, !rows.isEmpty {
            content.addArrangedSubview(CommunityUI.label("\(rows.count) of 20 plans · Log a session to update your weekly progress.", size: 13, color: Theme.muted))
        }
        navigationItem.rightBarButtonItem?.isEnabled = !deletionInFlight
    }

    private func planCard(_ row: Row) -> UIView {
        let name = CommunityUI.label(row.text("title"), size: 20, weight: .semibold)
        let options = PracticeUI.options(label: "Options for \(row.text("title"))", edit: { [weak self] in
            guard let self, requireCurrentAccount() else { return }
            push(PracticePlanEditorViewController(plan: row))
        }, delete: { [weak self] in
            self?.confirmDelete(action: "practice.plans.delete", id: row.text("id"), title: "Delete this plan?", message: "Your journal entries will be kept. They will no longer be linked to this plan.")
        })
        let heading = CommunityUI.stack([name, options], axis: .horizontal, spacing: 8)
        heading.alignment = .top
        let days = PracticeUI.weekdays(row).map { String(PracticeUI.weekdayNames[$0 - 1].prefix(3)) }.joined(separator: " · ")
        let completed = row.number("completed_this_week")
        let progress = resultWeek == PracticeDate.iso(monday) ? "\(completed) \(completed == 1 ? "session" : "sessions") logged in this week" : (loading ? "Loading weekly progress…" : "Refresh to see this week's progress")
        let stack = CommunityUI.stack([
            heading,
            CommunityUI.label("\(PracticeUI.choiceTitle(row.text("focus"), in: PracticeUI.focuses)) · \(row.number("minutes")) min", size: 15, color: Theme.muted),
            CommunityUI.label(days, size: 15, weight: .medium),
            CommunityUI.label(progress, size: 14, color: Theme.color(0x704694)),
            PracticeUI.button("Log practice", symbol: "plus", primary: true) { [weak self] in
                guard let self, requireCurrentAccount() else { return }
                push(PracticeJournalEditorViewController(plan: row))
            }
        ], spacing: 10)
        return PracticeUI.card(stack)
    }

    private func newPlan() {
        guard requireCurrentAccount(), !deletionInFlight else { return }
        guard rows.count < 20 else { showError(CommunityUI.error("You can keep up to 20 plans. Edit or delete a plan before adding another.")); return }
        push(PracticePlanEditorViewController())
    }
}

@MainActor
final class PracticeJournalViewController: PracticePrivateScreen {
    private var rows: [Row] = []
    private var nextCursor: Row?
    private var summary: Row = [:]
    private var monday = PracticeDate.weekStart()
    private var summaryWeek: String?
    private var loaded = false
    private var loading = false
    private var loadError: String?
    private var failedAppend = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Practice journal"
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Log", primaryAction: UIAction { [weak self] _ in self?.newEntry() })
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Log practice"
    }

    override func invalidateContent() {
        rows = []
        nextCursor = nil
        summary = [:]
        loaded = false
        loading = false
        loadError = nil
        failedAppend = false
        monday = PracticeDate.weekStart()
        summaryWeek = nil
        super.invalidateContent()
    }

    override func reload() { load(append: false) }

    private func load(append: Bool) {
        guard requireCurrentAccount() else { return }
        if append, loading || nextCursor == nil { return }
        let week = PracticeDate.iso(monday)
        var payload: Row = ["week_start": week]
        if append, let nextCursor { payload["cursor"] = nextCursor }
        let generation = beginLoad()
        loading = true
        loadError = nil
        failedAppend = false
        render()
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accepts(generation) { refresh.endRefreshing() } }
            do {
                let result = try await APIClient.shared.call("practice.journal.list", payload)
                guard accepts(generation), accountIsCurrent else { return }
                let incoming = result.rows("items")
                if append {
                    var known = Set(rows.map { $0.text("id") })
                    rows += incoming.filter { known.insert($0.text("id")).inserted }
                } else { rows = incoming }
                let cursor = result.object("next_cursor")
                nextCursor = cursor.text("id").isEmpty || cursor.text("practiced_on").isEmpty ? nil : cursor
                summary = result.object("summary")
                summaryWeek = week
                loaded = true
                loading = false
                render()
            } catch {
                guard accepts(generation), accountIsCurrent else { return }
                loading = false
                loadError = error.localizedDescription
                failedAppend = append
                render()
            }
        }
    }

    private func render() {
        guard requireCurrentAccount() else { return }
        clearContent()
        content.addArrangedSubview(PracticeUI.introduction("A little time for you", detail: "Record your practice and how it felt. Only you can see these entries."))
        content.addArrangedSubview(PracticeUI.weekPicker(monday) { [weak self] date in
            guard let self, requireCurrentAccount(), !deletionInFlight else { return }
            monday = date
            load(append: false)
        })
        if loaded, summaryWeek == PracticeDate.iso(monday) { content.addArrangedSubview(summaryCard()) }
        if loading { content.addArrangedSubview(PracticeUI.loading(loaded ? "Refreshing your journal…" : "Loading your journal…")) }
        if let loadError, !failedAppend {
            content.addArrangedSubview(PracticeUI.failure("Could not refresh your journal.\n" + loadError) { [weak self] in self?.reload() })
        }
        if loaded, rows.isEmpty, !loading, loadError == nil {
            content.addArrangedSubview(PracticeUI.state("Every practice counts", detail: "Log your first session to start your private journal. Your minutes and weekly totals will appear here.", symbol: "book.closed"))
            content.addArrangedSubview(PracticeUI.button("Log practice", symbol: "plus", primary: true) { [weak self] in self?.newEntry() })
        }
        if !rows.isEmpty { content.addArrangedSubview(CommunityUI.label("All entries", size: 19, weight: .semibold)) }
        for row in rows { content.addArrangedSubview(entryCard(row)) }
        if let loadError, failedAppend {
            content.addArrangedSubview(PracticeUI.failure("Could not load older entries.\n" + loadError) { [weak self] in self?.load(append: true) })
        } else if nextCursor != nil {
            let more = PracticeUI.button(loading ? "Loading…" : "Load older entries", symbol: "arrow.down") { [weak self] in self?.load(append: true) }
            more.isEnabled = !loading
            content.addArrangedSubview(more)
        }
        content.addArrangedSubview(PracticeUI.button("Open practice plans", symbol: "calendar") { [weak self] in
            self?.openPracticePlans()
        })
        navigationItem.rightBarButtonItem?.isEnabled = !deletionInFlight
    }

    private func summaryCard() -> UIView {
        func metric(_ title: String, sessions: Int, minutes: Int) -> UIView {
            CommunityUI.stack([
                CommunityUI.label(title, size: 13, weight: .semibold, color: Theme.color(0x704694)),
                CommunityUI.label("\(minutes) min", size: 25, weight: .bold),
                CommunityUI.label("\(sessions) \(sessions == 1 ? "session" : "sessions")", size: 14, color: Theme.muted)
            ], spacing: 5)
        }
        let metrics = CommunityUI.stack([
            metric("Selected week", sessions: summary.number("this_week_sessions"), minutes: summary.number("this_week_minutes")),
            metric("All time", sessions: summary.number("sessions"), minutes: summary.number("minutes"))
        ], axis: traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal, spacing: 16)
        metrics.distribution = .fillEqually
        return PracticeUI.card(metrics, purple: true)
    }

    private func entryCard(_ row: Row) -> UIView {
        let name = CommunityUI.label(row.text("title"), size: 20, weight: .semibold)
        let options = PracticeUI.options(label: "Options for \(row.text("title"))", edit: { [weak self] in
            guard let self, requireCurrentAccount() else { return }
            push(PracticeJournalEditorViewController(entry: row))
        }, delete: { [weak self] in
            self?.confirmDelete(action: "practice.journal.delete", id: row.text("id"), title: "Delete this entry?", message: "This practice will be removed from your journal and totals. This cannot be undone.")
        })
        let heading = CommunityUI.stack([name, options], axis: .horizontal, spacing: 8)
        heading.alignment = .top
        let date = PracticeDate.parse(row.text("practiced_on")).map { PracticeDate.display($0) } ?? row.text("practiced_on")
        let stack = CommunityUI.stack([
            CommunityUI.label(date, size: 13, color: Theme.muted),
            heading,
            CommunityUI.label("\(row.number("duration_minutes")) min · \(PracticeUI.choiceTitle(row.text("style"), in: PracticeUI.styles))", size: 15, weight: .medium),
            CommunityUI.label("Feeling \(PracticeUI.choiceTitle(row.text("mood"), in: PracticeUI.moods).lowercased())", size: 14, color: Theme.color(0x704694))
        ], spacing: 9)
        if !row.text("plan_id").isEmpty {
            stack.addArrangedSubview(CommunityUI.label("Plan: \(row.text("plan_title").isEmpty ? "Linked plan" : row.text("plan_title"))", size: 14, color: Theme.muted))
        }
        if !row.text("notes").isEmpty { stack.addArrangedSubview(CommunityUI.label(row.text("notes"), size: 15)) }
        return PracticeUI.card(stack)
    }

    private func newEntry() {
        guard requireCurrentAccount(), !deletionInFlight else { return }
        push(PracticeJournalEditorViewController())
    }
}

@MainActor
class PracticeEditorScreen: PracticePrivateScreen, UITextFieldDelegate {
    let entryTitle = CommunityUI.field("Give your practice a name")
    let minutes = CommunityUI.field("Minutes")
    private let titleCount = CommunityUI.label("", size: 12, color: Theme.muted)
    private let formError = CommunityUI.label("", size: 14, color: .systemRed)
    private var saveButton: UIButton?
    private var saveTask: Task<Void, Never>?
    private var saving = false
    private var saved = false
    private var hasChanges = false
    private var saveUnconfirmed = false
    private var previousPopGestureEnabled: Bool?
    private(set) var recordID: String
    let editingExisting: Bool

    var saveAction: String { fatalError("An editor must supply its save action.") }
    var saveTitle: String { "Save" }

    init(record: Row?, title: String, duration: Int) {
        let existingID = record?.text("id") ?? ""
        recordID = existingID.isEmpty ? UUID().uuidString.lowercased() : existingID
        editingExisting = !existingID.isEmpty
        super.init(nibName: nil, bundle: nil)
        entryTitle.text = title
        minutes.text = String(duration)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.refreshControl = nil
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Cancel", primaryAction: UIAction { [weak self] _ in self?.cancelEditing() })
        PracticeUI.configureField(entryTitle, label: "Practice name")
        PracticeUI.configureField(minutes, label: "Duration in minutes")
        entryTitle.autocapitalizationType = .sentences
        entryTitle.returnKeyType = .next
        entryTitle.delegate = self
        entryTitle.accessibilityHint = "1 to 80 characters"
        entryTitle.addTarget(self, action: #selector(commonFieldsChanged), for: .editingChanged)
        minutes.keyboardType = .numberPad
        minutes.delegate = self
        minutes.addTarget(self, action: #selector(commonFieldsChanged), for: .editingChanged)
        let toolbar = UIToolbar()
        toolbar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(dismissKeyboard))]
        toolbar.sizeToFit()
        minutes.inputAccessoryView = toolbar
        formError.isHidden = true
        formError.accessibilityTraits.insert(.staticText)
        let save = PracticeUI.button(saveTitle, primary: true) { [weak self] in self?.saveDraft() }
        saveButton = save
        installBottomAccessory(save, bottom: 12)
        updateTitleCount()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Cancel is the single way to leave an unsaved form, so it can explain
        // an uncertain network save before the in-memory draft is discarded.
        if let gesture = navigationController?.interactivePopGestureRecognizer {
            previousPopGestureEnabled = gesture.isEnabled
            gesture.isEnabled = false
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        if let previousPopGestureEnabled { navigationController?.interactivePopGestureRecognizer?.isEnabled = previousPopGestureEnabled }
        previousPopGestureEnabled = nil
        super.viewWillDisappear(animated)
    }

    override func reload() {
        refresh.endRefreshing()
        if !requireCurrentAccount() { saveButton?.isHidden = true }
    }

    override func invalidateContent() {
        saveTask?.cancel()
        saveTask = nil
        recordID = ""
        entryTitle.text = ""
        minutes.text = ""
        titleCount.text = ""
        formError.text = ""
        formError.isHidden = true
        saveButton?.isHidden = true
        saveButton?.isEnabled = false
        navigationItem.leftBarButtonItem?.isEnabled = true
        saving = false
        hasChanges = false
        saveUnconfirmed = false
        super.invalidateContent()
    }

    func titleSection(_ heading: String) -> UIView {
        CommunityUI.stack([PracticeUI.fieldSection(heading, field: entryTitle), titleCount], spacing: 5)
    }

    func finishForm() { content.addArrangedSubview(formError) }

    func markChanged() {
        hasChanges = true
        if !saveUnconfirmed { formError.isHidden = true }
    }

    func commonPayload(minutesKey: String, allowedMinutes: ClosedRange<Int>) throws -> Row {
        let title = (entryTitle.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw CommunityUI.error("Enter a name for your practice.") }
        guard title.unicodeScalars.count <= 80 else { throw CommunityUI.error("Keep the name within 80 characters.") }
        let value = (minutes.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let duration = Int(value), allowedMinutes.contains(duration) else {
            throw CommunityUI.error("Enter a whole number from \(allowedMinutes.lowerBound) to \(allowedMinutes.upperBound) minutes.")
        }
        return ["id": recordID, "title": title, minutesKey: duration]
    }

    func savePayload() throws -> Row { fatalError("An editor must validate its payload.") }

    @objc private func commonFieldsChanged() {
        markChanged()
        updateTitleCount()
    }

    private func updateTitleCount() {
        let count = (entryTitle.text ?? "").unicodeScalars.count
        titleCount.text = "\(count) / 80 characters"
        titleCount.textColor = count > 80 ? .systemRed : Theme.muted
    }

    @objc private func dismissKeyboard() { view.endEditing(true) }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === entryTitle { minutes.becomeFirstResponder() }
        else { view.endEditing(true) }
        return false
    }

    private func showFormError(_ message: String) {
        formError.text = message
        formError.isHidden = false
        view.layoutIfNeeded()
        scrollView.scrollRectToVisible(formError.convert(formError.bounds, to: scrollView).insetBy(dx: 0, dy: -12), animated: true)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func setSaving(_ value: Bool) {
        saving = value
        content.isUserInteractionEnabled = !value
        navigationItem.leftBarButtonItem?.isEnabled = !value
        saveButton?.isEnabled = !value && accountIsCurrent && !saved
        saveButton?.configuration?.showsActivityIndicator = value
        let title = value ? "Saving…" : (saveUnconfirmed ? "Try saving again" : saveTitle)
        saveButton?.configuration?.title = title
        saveButton?.accessibilityLabel = title
    }

    private func saveDraft() {
        guard requireCurrentAccount(), !saving, !saved, !recordID.isEmpty else { return }
        let payload: Row
        do { payload = try savePayload() }
        catch { showFormError(error.localizedDescription); return }
        view.endEditing(true)
        formError.isHidden = true
        // The ID is fixed for this editor, including a timeout followed by edits
        // and another save. A retry updates the same row rather than adding one.
        let id = recordID
        let action = saveAction
        saveUnconfirmed = true
        setSaving(true)
        saveTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if accountIsCurrent { setSaving(false) } }
            do {
                guard accountIsCurrent, !Task.isCancelled else { return }
                let result = try await APIClient.shared.call(action, payload)
                guard accountIsCurrent, !Task.isCancelled else { return }
                guard result.text("id").lowercased() == id.lowercased() else { throw CommunityUI.error("The service could not confirm this save.") }
                saveUnconfirmed = false
                saved = true
                hasChanges = false
                CommunityUI.notify()
                navigationController?.popViewController(animated: true)
            } catch {
                guard accountIsCurrent, !(error is CancellationError) else { return }
                showFormError(error.localizedDescription + "\nYour draft is still here. Try again to safely confirm your save.")
            }
        }
    }

    private func cancelEditing() {
        guard !saving else { return }
        guard accountIsCurrent, hasChanges || saveUnconfirmed else { navigationController?.popViewController(animated: true); return }
        let alert = UIAlertController(title: saveUnconfirmed ? "Leave this draft?" : "Discard your changes?", message: saveUnconfirmed ? "The last save could not be confirmed. Check your practice list after leaving before adding this practice again." : "Your unsaved changes will be lost.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Keep editing", style: .cancel))
        alert.addAction(UIAlertAction(title: saveUnconfirmed ? "Leave draft" : "Discard", style: .destructive) { [weak self] _ in self?.navigationController?.popViewController(animated: true) })
        present(alert, animated: true)
    }

    deinit { saveTask?.cancel() }
}

@MainActor
final class PracticePlanEditorViewController: PracticeEditorScreen {
    private var focus: String
    private var selectedWeekdays: Set<Int>
    private let focusButton = UIButton(type: .system)
    private var weekdayButtons: [Int: UIButton] = [:]
    override var saveAction: String { "practice.plans.save" }
    override var saveTitle: String { "Save plan" }

    init(plan: Row? = nil) {
        focus = plan?.text("focus") ?? "general"
        let days = plan.map { PracticeUI.weekdays($0) } ?? [PracticeDate.todayWeekday]
        selectedWeekdays = Set(days)
        super.init(record: plan, title: plan?.text("title") ?? "", duration: plan?.number("minutes") ?? 20)
        title = plan == nil ? "New practice plan" : "Edit practice plan"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        entryTitle.placeholder = "e.g. Morning flow"
        content.addArrangedSubview(PracticeUI.introduction(editingExisting ? "Make it fit your week" : "Start with a little space", detail: "Plan a practice you can return to each week."))
        content.addArrangedSubview(titleSection("Plan name"))
        updateFocus()
        content.addArrangedSubview(PracticeUI.fieldSection("Focus", field: focusButton))
        content.addArrangedSubview(PracticeUI.fieldSection("Minutes per session", field: minutes, hint: "Choose 5–120 minutes."))
        let top = CommunityUI.stack(axis: .horizontal, spacing: 7)
        let bottom = CommunityUI.stack(axis: .horizontal, spacing: 7)
        top.distribution = .fillEqually
        bottom.distribution = .fillEqually
        for day in 1...7 {
            let button = UIButton(type: .system)
            button.accessibilityLabel = PracticeUI.weekdayNames[day - 1]
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
            button.addAction(UIAction { [weak self] _ in
                guard let self, requireCurrentAccount() else { return }
                if selectedWeekdays.contains(day) { selectedWeekdays.remove(day) } else { selectedWeekdays.insert(day) }
                markChanged()
                updateWeekdays()
            }, for: .touchUpInside)
            weekdayButtons[day] = button
            (day <= 4 ? top : bottom).addArrangedSubview(button)
        }
        updateWeekdays()
        content.addArrangedSubview(PracticeUI.fieldSection("Practice days", field: CommunityUI.stack([top, bottom], spacing: 7), hint: "Choose one or more days. Your plan repeats every week."))
        finishForm()
    }

    override func invalidateContent() {
        focus = "general"
        selectedWeekdays = []
        weekdayButtons = [:]
        focusButton.configuration?.title = ""
        focusButton.menu = nil
        super.invalidateContent()
    }

    private func updateFocus() {
        PracticeUI.configureChoice(focusButton, value: focus, choices: PracticeUI.focuses, label: "Practice focus") { [weak self] value in
            guard let self, requireCurrentAccount() else { return }
            focus = value
            markChanged()
            updateFocus()
        }
    }

    private func updateWeekdays() {
        for (day, button) in weekdayButtons {
            let selected = selectedWeekdays.contains(day)
            var configuration = UIButton.Configuration.filled()
            configuration.title = String(PracticeUI.weekdayNames[day - 1].prefix(3))
            configuration.baseBackgroundColor = selected ? Theme.purple : .white
            configuration.baseForegroundColor = .black
            configuration.cornerStyle = .fixed
            configuration.background.cornerRadius = 12
            configuration.background.strokeColor = Theme.lavender
            configuration.background.strokeWidth = 0.75
            configuration.contentInsets = .init(top: 12, leading: 6, bottom: 12, trailing: 6)
            button.configuration = configuration
            button.isSelected = selected
            button.accessibilityValue = selected ? "Selected" : "Not selected"
        }
    }

    override func savePayload() throws -> Row {
        var payload = try commonPayload(minutesKey: "minutes", allowedMinutes: 5...120)
        guard PracticeUI.focuses.contains(where: { $0.value == focus }) else { throw CommunityUI.error("Choose a practice focus.") }
        guard !selectedWeekdays.isEmpty else { throw CommunityUI.error("Choose at least one practice day.") }
        payload["focus"] = focus
        payload["weekdays"] = selectedWeekdays.sorted()
        return payload
    }
}

@MainActor
final class PracticeJournalEditorViewController: PracticeEditorScreen, UITextViewDelegate {
    private let datePicker = UIDatePicker()
    private let styleButton = UIButton(type: .system)
    private let moodButton = UIButton(type: .system)
    private let planButton = UIButton(type: .system)
    private let planHint = CommunityUI.label("", size: 13, color: Theme.muted)
    private let planError = CommunityUI.label("", size: 13, color: .systemRed)
    private var refreshPlansButton: UIButton?
    private let notes = UITextView()
    private let notesCount = CommunityUI.label("", size: 12, color: Theme.muted)
    private var style: String
    private var mood: String
    private var selectedPlanID: String?
    private var selectedPlanTitle: String
    private var ownPlans: [Row] = []
    private var loadingPlans = false
    private var loadedPlans = false
    private var plansLoadError: String?
    private var planNotice: String?
    override var saveAction: String { "practice.journal.save" }
    override var saveTitle: String { "Save practice" }

    init(entry: Row? = nil, plan: Row? = nil) {
        style = entry?.text("style") ?? "flow"
        mood = entry?.text("mood") ?? "balanced"
        let planID = entry?.text("plan_id") ?? plan?.text("id") ?? ""
        selectedPlanID = planID.isEmpty ? nil : planID
        selectedPlanTitle = entry?.text("plan_title") ?? plan?.text("title") ?? ""
        super.init(record: entry, title: entry?.text("title") ?? plan?.text("title") ?? "", duration: entry?.number("duration_minutes") ?? plan?.number("minutes") ?? 20)
        title = entry == nil ? "Log practice" : "Edit practice"
        datePicker.date = entry.flatMap { PracticeDate.parse($0.text("practiced_on")) } ?? Date()
        notes.text = entry?.text("notes") ?? ""
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.addArrangedSubview(PracticeUI.introduction(editingExisting ? "Your practice, in your words" : "How was your practice?", detail: "Save the time you spent and a few thoughts for yourself."))
        content.addArrangedSubview(titleSection("Practice name"))
        datePicker.datePickerMode = .date
        datePicker.preferredDatePickerStyle = .compact
        datePicker.locale = Locale(identifier: "en_US")
        datePicker.calendar = PracticeDate.calendar
        datePicker.timeZone = .current
        datePicker.maximumDate = PracticeDate.latestJournalDate()
        datePicker.accessibilityLabel = "Practice date"
        datePicker.addTarget(self, action: #selector(dateChanged), for: .valueChanged)
        content.addArrangedSubview(PracticeUI.fieldSection("Practice date", field: datePicker))
        content.addArrangedSubview(PracticeUI.fieldSection("Duration in minutes", field: minutes, hint: "Record 1–240 minutes of practice."))
        updateStyleAndMood()
        content.addArrangedSubview(PracticeUI.fieldSection("Style", field: styleButton))
        content.addArrangedSubview(PracticeUI.fieldSection("How you felt", field: moodButton))
        let refreshPlans = PracticeUI.button("Refresh plans", symbol: "arrow.clockwise") { [weak self] in self?.loadPlans() }
        refreshPlansButton = refreshPlans
        planError.isHidden = true
        content.addArrangedSubview(PracticeUI.fieldSection("Linked plan (optional)", field: CommunityUI.stack([planButton, planHint, planError, refreshPlans], spacing: 8)))
        updatePlanPicker()
        notes.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 16))
        notes.adjustsFontForContentSizeCategory = true
        notes.textColor = Theme.text
        notes.backgroundColor = .white
        notes.layer.cornerRadius = 12
        notes.layer.borderColor = Theme.lavender.cgColor
        notes.layer.borderWidth = 0.75
        notes.textContainerInset = .init(top: 14, left: 10, bottom: 14, right: 10)
        notes.isScrollEnabled = false
        notes.heightAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
        notes.accessibilityLabel = "Private notes"
        notes.accessibilityHint = "Optional. Up to 2,000 characters."
        notes.delegate = self
        notes.autocapitalizationType = .sentences
        updateNotesCount()
        content.addArrangedSubview(PracticeUI.fieldSection("Private notes (optional)", field: CommunityUI.stack([notes, notesCount], spacing: 5)))
        finishForm()
    }

    override func reload() {
        super.reload()
        guard accountIsCurrent, !loadedPlans, !loadingPlans else { return }
        loadPlans()
    }

    override func invalidateContent() {
        style = "flow"
        mood = "balanced"
        notes.text = ""
        notesCount.text = ""
        datePicker.date = Date()
        selectedPlanID = nil
        selectedPlanTitle = ""
        ownPlans = []
        loadingPlans = false
        loadedPlans = false
        plansLoadError = nil
        planNotice = nil
        planButton.menu = nil
        planButton.configuration?.title = ""
        styleButton.menu = nil
        moodButton.menu = nil
        planHint.text = ""
        planError.text = ""
        super.invalidateContent()
    }

    @objc private func dateChanged() { markChanged() }

    private func updateStyleAndMood() {
        PracticeUI.configureChoice(styleButton, value: style, choices: PracticeUI.styles, label: "Practice style") { [weak self] value in
            guard let self, requireCurrentAccount() else { return }
            style = value
            markChanged()
            updateStyleAndMood()
        }
        PracticeUI.configureChoice(moodButton, value: mood, choices: PracticeUI.moods, label: "How you felt") { [weak self] value in
            guard let self, requireCurrentAccount() else { return }
            mood = value
            markChanged()
            updateStyleAndMood()
        }
    }

    private func loadPlans() {
        guard requireCurrentAccount(), !loadingPlans else { return }
        let generation = beginLoad()
        loadingPlans = true
        plansLoadError = nil
        updatePlanPicker()
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let plans = try await APIClient.shared.list("practice.plans.list")
                guard accepts(generation), accountIsCurrent else { return }
                ownPlans = plans
                loadedPlans = true
                loadingPlans = false
                if let selectedPlanID {
                    if let selected = plans.first(where: { $0.text("id") == selectedPlanID }) { selectedPlanTitle = selected.text("title") }
                    else {
                        self.selectedPlanID = nil
                        selectedPlanTitle = ""
                        planNotice = "This plan is no longer available. You can save this practice without a linked plan."
                    }
                }
                updatePlanPicker()
            } catch {
                guard accepts(generation), accountIsCurrent else { return }
                loadingPlans = false
                plansLoadError = error.localizedDescription
                updatePlanPicker()
            }
        }
    }

    private func updatePlanPicker() {
        let value = selectedPlanID ?? "none"
        var choices = [PracticeChoice(value: "none", title: "No linked plan")]
        choices += ownPlans.map { PracticeChoice(value: $0.text("id"), title: $0.text("title")) }
        // Preserve an existing link during a failed refresh. The save RPC still
        // validates ownership and availability; unlinked logging stays usable.
        if let selectedPlanID, !ownPlans.contains(where: { $0.text("id") == selectedPlanID }) {
            choices.append(PracticeChoice(value: selectedPlanID, title: selectedPlanTitle.isEmpty ? "Linked plan" : selectedPlanTitle))
        }
        PracticeUI.configureChoice(planButton, value: value, choices: choices, label: "Linked practice plan") { [weak self] value in
            guard let self, requireCurrentAccount() else { return }
            selectedPlanID = value == "none" ? nil : value
            selectedPlanTitle = ownPlans.first(where: { $0.text("id") == value })?.text("title") ?? ""
            planNotice = nil
            markChanged()
            updatePlanPicker()
        }
        planButton.isEnabled = !loadingPlans
        planButton.configuration?.showsActivityIndicator = loadingPlans
        if loadingPlans { planButton.configuration?.title = "Loading your plans…" }
        planHint.text = planNotice ?? (loadedPlans && ownPlans.isEmpty ? "No plans yet. You can log a practice without one." : "Link a plan to count this session toward its weekly practice.")
        planError.isHidden = plansLoadError == nil
        planError.text = plansLoadError.map { "Plans could not be refreshed. You can still save this entry.\n" + $0 }
        refreshPlansButton?.isHidden = loadingPlans
        refreshPlansButton?.configuration?.title = plansLoadError == nil ? "Refresh plans" : "Try loading plans again"
    }

    func textViewDidChange(_ textView: UITextView) {
        markChanged()
        updateNotesCount()
    }

    private func updateNotesCount() {
        let count = (notes.text ?? "").unicodeScalars.count
        notesCount.text = "\(count) / 2,000 characters"
        notesCount.textColor = count > 2_000 ? .systemRed : Theme.muted
    }

    override func savePayload() throws -> Row {
        var payload = try commonPayload(minutesKey: "duration_minutes", allowedMinutes: 1...240)
        let date = PracticeDate.iso(datePicker.date)
        guard PracticeDate.parse(date) != nil, date <= PracticeDate.iso(PracticeDate.latestJournalDate()) else { throw CommunityUI.error("Choose a valid practice date that is not in the future.") }
        guard PracticeUI.styles.contains(where: { $0.value == style }), PracticeUI.moods.contains(where: { $0.value == mood }) else { throw CommunityUI.error("Choose your practice style and how you felt.") }
        let text = notes.text ?? ""
        guard text.unicodeScalars.count <= 2_000 else { throw CommunityUI.error("Keep your notes within 2,000 characters.") }
        payload["practiced_on"] = date
        payload["style"] = style
        payload["mood"] = mood
        payload["notes"] = text
        if let selectedPlanID { payload["plan_id"] = selectedPlanID }
        else { payload["plan_id"] = NSNull() }
        return payload
    }
}
