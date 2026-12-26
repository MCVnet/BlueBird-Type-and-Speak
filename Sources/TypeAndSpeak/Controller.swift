import AppKit
import SwiftUI
import ServiceManagement

@MainActor
@Observable
final class Controller: NSObject, NSWindowDelegate {
    private struct Result {
        let snapshot: SelectionSnapshot
        let date: Date
        let action: TextAction
        let style: WritingStyle
        let language: TargetLanguage
        let text: String
        let seconds: Double
    }

    private let store: LocalStore
    private let model = LocalModel()
    private let hotkeys = Hotkeys()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var window: NSWindow?
    private var preview: NSPanel?
    private var feedback: NSPanel?
    private var heartbeat: Timer?
    private var activationObserver: NSObjectProtocol?
    private var activationCount = 0
    private var work: Task<Void, Never>?
    private var download: Task<Void, Never>?
    private var current: Result?
    private var recording: Any?

    var configuration: Configuration {
        didSet { save(configuration, name: "settings.json") }
    }
    var profile: StyleProfile {
        didSet { save(profile, name: "style.json") }
    }
    var history: [HistoryEntry] {
        didSet { save(history, name: "history.json") }
    }
    var trusted = AXIsProcessTrusted()
    var loginStatus = SMAppService.mainApp.status
    var page: SettingsPage = .setup
    var running = false
    var downloading = false
    var styleAnalysis = false
    var shortcutCapture: ShortcutAction?
    var shortcutConflicts: Set<ShortcutAction> = []
    var settingsMessage: String?
    var persistenceError = false

    override init() {
        let directory = ProcessInfo.processInfo.environment["TYPE_AND_SPEAK_STORE"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        } ?? URL.applicationSupportDirectory.appending(path: "Bluebird Type & Speak", directoryHint: .isDirectory)
        let store = LocalStore(directory: directory)
        self.store = store
        configuration = store.read("settings.json", default: Configuration())
        profile = store.read("style.json", default: StyleProfile())
        history = store.read("history.json", default: [HistoryEntry]())
        super.init()
    }

    func launch() {
        if configuration.onboarding { page = .history }
        if !configuration.saveTexts, history.contains(where: { $0.original != nil || $0.result != nil }) {
            setSaveTexts(false)
        }
        pruneHistory()
        hotkeys.callback = { [weak self] shortcut in self?.handle(shortcut) }
        for shortcut in ShortcutAction.allCases {
            if !hotkeys.register(configuration.bindings[shortcut], for: shortcut) { shortcutConflicts.insert(shortcut) }
        }
        status.button?.target = self
        status.button?.action = #selector(menuPressed)
        setStatus()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.activationCount += 1 }
        }
        heartbeat = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.trusted = AXIsProcessTrusted()
                self.loginStatus = SMAppService.mainApp.status
                self.pruneHistory()
            }
        }
        if !configuration.onboarding { showWindow(.setup) }
    }

    func stop() {
        heartbeat?.invalidate()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        clearRecording()
        hotkeys.stop()
        work?.cancel()
        download?.cancel()
    }

    func stopRuntime() async { await model.unload() }

    func showWindow(_ page: SettingsPage) {
        clearRecording()
        self.page = page
        if window == nil {
            let frame = NSRect(x: 0, y: 0, width: 900, height: 610)
            let window = NSWindow(contentRect: frame,
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Bluebird Type & Speak"
            window.minSize = .init(width: 710, height: 480)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: MainScreen(controller: self))
            window.center()
            window.setFrameAutosaveName("TypeAndSpeakMainWindow")
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { clearRecording() }

    func askForAccessibility() {
        AccessibilityAccess.prepare()
        if let preferences = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(preferences)
        }
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginStatus = SMAppService.mainApp.status
            settingsMessage = nil
        } catch { settingsMessage = String(localized: "Die Anmeldeoption ließ sich nicht ändern.") }
    }

    func beginRecording(_ shortcut: ShortcutAction) {
        clearRecording()
        settingsMessage = nil
        shortcutCapture = shortcut
        recording = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let binding = KeyBinding(event: event)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                if binding.code == 53 && binding.modifiers == 0 {
                    self.clearRecording()
                } else if binding.safe {
                    self.setBinding(binding, shortcut)
                    self.clearRecording()
                } else {
                    self.settingsMessage = String(localized: "Halte ⌘, ⌥ oder ⌃ und drücke eine weitere Taste.")
                }
                return true
            }
            return handled ? nil : event
        }
    }

    func clearRecording() {
        if let recording { NSEvent.removeMonitor(recording) }
        recording = nil
        shortcutCapture = nil
    }

    func setBinding(_ binding: KeyBinding?, _ shortcut: ShortcutAction) {
        if let binding, configuration.bindings.contains(where: { $0.key != shortcut && $0.value == binding }) {
            settingsMessage = String(localized: "Dieser Kurzbefehl ist bereits in Bluebird Type & Speak belegt.")
            return
        }
        guard hotkeys.register(binding, for: shortcut, fallback: configuration.bindings[shortcut]) else {
            settingsMessage = String(localized: "Dieser Kurzbefehl ist systemweit bereits belegt oder nicht verfügbar.")
            return
        }
        configuration.bindings[shortcut] = binding
        settingsMessage = nil
        shortcutConflicts.remove(shortcut)
    }

    var runtimeURL: URL? {
        if let path = configuration.runtimePath { return URL(fileURLWithPath: path) }
        return Bundle.main.privateFrameworksURL?.appending(path: "llama-server")
    }
    var modelReady: Bool {
        guard let model = configuration.modelPath, FileManager.default.isReadableFile(atPath: model),
              let runtimeURL, FileManager.default.isExecutableFile(atPath: runtimeURL.path) else { return false }
        return true
    }

    func chooseRuntime() {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Wähle die ausführbare Datei llama-server im entpackten Laufzeitordner.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.lastPathComponent == "llama-server", FileManager.default.isExecutableFile(atPath: url.path) else {
            settingsMessage = ActionError.runtime.localizedDescription
            return
        }
        configuration.runtimePath = url.path
        settingsMessage = nil
        Task { await model.unload() }
    }

    func chooseModel() {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Wähle ein GGUF-Modell auf deinem Mac.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ModelFiles.validate(url)
            configuration.modelPath = url.path
            settingsMessage = nil
            Task { await model.unload() }
        } catch { settingsMessage = ActionError.invalidModel.localizedDescription }
    }

    func unloadModel() { Task { await model.unload() } }

    func startDownload() {
        guard download == nil else { return }
        downloading = true
        settingsMessage = nil
        let directory = store.directory.appending(path: "Models", directoryHint: .isDirectory)
        download = Task {
            defer { downloading = false; download = nil }
            do {
                let session = URLSession(configuration: .ephemeral)
                defer { session.finishTasksAndInvalidate() }
                let destination = directory.appending(path: ModelFiles.downloadName)
                // Move the URLSession temporary file while the download callback still owns it.
                let staging = directory.appending(path: UUID().uuidString + ".download")
                defer { try? FileManager.default.removeItem(at: staging) }
                try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let (temp, response) = try await session.download(from: ModelFiles.downloadURL)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ActionError.download }
                try FileManager.default.moveItem(at: temp, to: staging)
                let verify = Task.detached(priority: .utility) {
                    try ModelFiles.verify(staging, sha256: ModelFiles.downloadDigest)
                }
                try await withTaskCancellationHandler { try await verify.value } onCancel: { verify.cancel() }
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: destination.path) {
                    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
                } else {
                    try FileManager.default.moveItem(at: staging, to: destination)
                }
                configuration.modelPath = destination.path
                await model.unload()
                settingsMessage = String(localized: "Das Modell ist bereit.")
            } catch {
                settingsMessage = Task.isCancelled ? String(localized: "Download abgebrochen.") : ActionError.download.localizedDescription
            }
        }
    }

    func cancelDownload() { download?.cancel() }

    func analyzeStyle() {
        guard work == nil, !downloading else { return }
        let examples = profile.examples.map(\.text).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !examples.isEmpty else { return }
        styleAnalysis = true
        settingsMessage = nil
        let request = ModelRequest.profile(examples)
        work = Task {
            defer { styleAnalysis = false; work = nil; setStatus() }
            do {
                let text = try await infer(request)
                try Task.checkCancellation()
                guard examples == profile.examples.map(\.text).filter({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                else { return }
                profile.text = text
            } catch {
                settingsMessage = Task.isCancelled ? String(localized: "Analyse abgebrochen.") : error.localizedDescription
            }
        }
        setStatus()
    }

    func cancelWork() { work?.cancel() }

    func setSaveTexts(_ value: Bool) {
        configuration.saveTexts = value
        if !value {
            history = history.map { entry in
                var entry = entry
                entry.original = nil
                entry.result = nil
                return entry
            }
        }
    }

    func pruneHistory() {
        guard configuration.retentionDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(configuration.retentionDays) * 86_400)
        if history.contains(where: { $0.date < cutoff }) { history.removeAll { $0.date < cutoff } }
    }

    private func save<T: Encodable>(_ value: T, name: String) {
        do { try store.write(value, to: name) }
        catch { persistenceError = true }
    }

    private func infer(_ request: ModelRequest) async throws -> String {
        guard let path = configuration.modelPath else { throw ActionError.model }
        guard let runtime = runtimeURL else { throw ActionError.runtime }
        return try await model.complete(request, model: URL(fileURLWithPath: path), runtime: runtime,
                                        keepWarm: configuration.keepWarm)
    }

    private func setStatus() {
        let busy = work != nil
        status.button?.image = busy
            ? NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Bluebird Type & Speak")
            : Bundle.main.image(forResource: "MenuIcon") ?? NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Bluebird Type & Speak")
        status.button?.image?.isTemplate = true
        status.button?.toolTip = busy ? String(localized: "Bluebird Type & Speak verarbeitet lokal …") : "Bluebird Type & Speak"
    }

    private func handle(_ shortcut: ShortcutAction) {
        guard shortcutCapture == nil else { return }
        if let action = shortcut.action { perform(action, configuration.style, configuration.lastLanguage) }
        else { showMenu() }
    }

    @objc private func menuPressed() { showMenu() }

    private func showMenu() {
        let menu = NSMenu()
        if work != nil {
            menu.addItem(ActionMenuItem(String(localized: "Verarbeitung abbrechen")) { [weak self] in self?.cancelWork() })
        } else if current != nil {
            menu.addItem(ActionMenuItem(String(localized: "Vorschau zeigen")) { [weak self] in self?.preview?.makeKeyAndOrderFront(nil) })
        } else {
            for action in TextAction.allCases {
                let group = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
                let choices = NSMenu()
                if action == .translate {
                    for language in TargetLanguage.allCases {
                        let item = ActionMenuItem(language.title) { [weak self] in
                            guard let self else { return }
                            self.deferAction(action, self.configuration.style, language)
                        }
                        if language == configuration.lastLanguage { item.state = .on }
                        choices.addItem(item)
                    }
                } else {
                    for style in WritingStyle.allCases {
                        let item = ActionMenuItem(style.title) { [weak self] in
                            guard let self else { return }
                            self.deferAction(action, style, self.configuration.lastLanguage)
                        }
                        if style == configuration.style { item.state = .on }
                        choices.addItem(item)
                    }
                }
                group.submenu = choices
                menu.addItem(group)
            }
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(String(localized: "Verlauf öffnen")) { [weak self] in self?.showWindow(.history) })
        menu.addItem(ActionMenuItem(String(localized: "Einstellungen öffnen"), key: ",") { [weak self] in self?.showWindow(.setup) })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(String(localized: "Bluebird Type & Speak beenden"), key: "q") { NSApp.terminate(nil) })
        if let button = status.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
        }
    }

    private func deferAction(_ action: TextAction, _ style: WritingStyle, _ language: TargetLanguage) {
        Task { self.perform(action, style, language) }
    }

    func perform(_ action: TextAction, _ style: WritingStyle, _ language: TargetLanguage) {
        guard work == nil, current == nil else {
            notify(String(localized: "Schließe zuerst die laufende Aktion ab."), icon: "info.circle")
            return
        }
        guard !downloading else {
            notify(String(localized: "Warte, bis das Modell geladen ist."), icon: "arrow.down.circle")
            return
        }
        if action == .translate { configuration.lastLanguage = language }
        let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? String(localized: "Unbekannte App")
        let start = ContinuousClock.now
        let date = Date()
        let activation = activationCount
        running = true
        work = Task {
            var snapshot: SelectionSnapshot?
            defer { running = false; work = nil; setStatus() }
            do {
                let selected = try await SelectionSnapshot.capture()
                snapshot = selected
                notify(String(localized: "Text wird lokal verarbeitet …"), icon: "ellipsis.circle")
                try Task.checkCancellation()
                guard let path = configuration.modelPath else { throw ActionError.model }
                guard let runtime = runtimeURL else { throw ActionError.runtime }
                let result = try await model.transform(selected.selected, action: action, style: style,
                                                       language: language, profile: profile.text,
                                                       model: URL(fileURLWithPath: path), runtime: runtime,
                                                       keepWarm: configuration.keepWarm)
                try Task.checkCancellation()
                let item = Result(snapshot: selected, date: date, action: action, style: style,
                                  language: language, text: result, seconds: elapsed(start))
                if configuration.direct.contains(action), activation == activationCount, selected.matches(),
                   OutputReview.preservesNumbers(selected.selected, result) {
                    do {
                        let outcome = try await selected.replace(with: result, allowReturning: false)
                        finish(item, outcome)
                        notifyOutcome(outcome)
                        return
                    } catch is CancellationError { throw CancellationError() }
                    catch { }
                }
                current = item
                showPreview(item)
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError
                addHistory(date, snapshot?.app ?? source, action, style, language,
                           cancelled ? .cancelled : .failed, elapsed(start), snapshot?.selected, nil)
                notify(cancelled ? String(localized: "Aktion abgebrochen.") : error.localizedDescription,
                       icon: cancelled ? "xmark.circle" : "exclamationmark.triangle")
            }
        }
        setStatus()
    }

    private func showPreview(_ item: Result) {
        let canReplace = item.snapshot.matches()
        let panel = KeyPanel(contentRect: .init(x: 0, y: 0, width: 565, height: 345),
                             styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.title = String(localized: "Ergebnisvorschau")
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.minSize = .init(width: 420, height: 300)
        panel.onClose = { [weak self] in self?.dismissPreview(.cancelled) }
        panel.contentView = NSHostingView(rootView: PreviewScreen(
            source: item.snapshot.app, action: item.action.title, original: item.snapshot.selected, result: item.text,
            canReplace: canReplace, numbersChanged: !OutputReview.preservesNumbers(item.snapshot.selected, item.text),
            apply: { [weak self] in self?.applyPreview() },
            copy: { [weak self] in Clipboard.put(item.text); self?.dismissPreview(.copied) },
            save: { [weak self] in self?.profile.examples.append(StyleExample(text: item.text)) },
            cancel: { [weak self] in self?.dismissPreview(.cancelled) }))
        panel.center()
        preview = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func applyPreview() {
        guard let item = current, work == nil else { return }
        preview?.orderOut(nil)
        work = Task {
            defer { work = nil; setStatus() }
            do {
                let outcome = try await item.snapshot.replace(with: item.text, allowReturning: true)
                dismissPreview(outcome)
                notifyOutcome(outcome)
            } catch {
                showPreview(item)
                notify(ActionError.target.localizedDescription, icon: "exclamationmark.triangle")
            }
        }
        setStatus()
    }

    private func dismissPreview(_ outcome: Outcome) {
        guard let item = current else { return }
        current = nil
        preview?.orderOut(nil)
        preview = nil
        finish(item, outcome)
    }

    private func finish(_ item: Result, _ outcome: Outcome) {
        addHistory(item.date, item.snapshot.app, item.action, item.style, item.language, outcome,
                   item.seconds, item.snapshot.selected, item.text)
    }

    private func addHistory(_ date: Date, _ app: String, _ action: TextAction, _ style: WritingStyle,
                            _ language: TargetLanguage, _ outcome: Outcome, _ seconds: Double,
                            _ original: String?, _ result: String?) {
        history.insert(.init(date: date, app: app, action: action, style: style, language: language,
                             outcome: outcome, seconds: seconds,
                             original: configuration.saveTexts ? original : nil,
                             result: configuration.saveTexts ? result : nil), at: 0)
    }

    private func elapsed(_ start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) + Double(duration.attoseconds) / 1e18
    }

    private func notifyOutcome(_ outcome: Outcome) {
        notify(outcome == .replaced ? String(localized: "Text ersetzt.") : String(localized: "Einfügen an die Quell-App gesendet."),
               icon: outcome == .replaced ? "checkmark.circle" : "doc.on.clipboard")
    }

    private func notify(_ message: String, icon: String) {
        feedback?.orderOut(nil)
        let panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 335, height: 66),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: Label(message, systemImage: icon)
            .padding(12).frame(width: 335).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)))
        if let frame = status.button?.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(.init(x: frame.maxX - 355, y: frame.maxY - 80))
        }
        feedback = panel
        panel.orderFrontRegardless()
        Task {
            try? await Task.sleep(for: .seconds(3))
            panel.orderOut(nil)
            if feedback === panel { feedback = nil }
        }
    }
}

@MainActor
private final class KeyPanel: NSPanel {
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func close() { onClose?() }
    override func cancelOperation(_ sender: Any?) { onClose?() }
}

@MainActor
private final class ActionMenuItem: NSMenuItem {
    let run: () -> Void
    init(_ title: String, key: String = "", run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        target = self
    }
    required init(coder: NSCoder) { fatalError("NSMenuItem is constructed in code") }
    @objc private func invoke() { run() }
}
