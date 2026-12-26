import SwiftUI
import ServiceManagement

private typealias ViewState<Value> = State<Value>
enum SettingsPage: String, CaseIterable, Identifiable {
    case history, setup, shortcuts, writing, languages, model, privacy
    var id: Self { self }

    var title: String {
        switch self {
        case .history: String(localized: "Verlauf")
        case .setup: String(localized: "Einrichtung")
        case .shortcuts: String(localized: "Kurzbefehle & Vorschau")
        case .writing: String(localized: "Schreibstile")
        case .languages: String(localized: "Übersetzung")
        case .model: String(localized: "Lokales Modell")
        case .privacy: String(localized: "Verlauf & Datenschutz")
        }
    }

    var icon: String {
        switch self {
        case .history: "clock.arrow.circlepath"
        case .setup: "checkmark.shield"
        case .shortcuts: "keyboard"
        case .writing: "pencil.line"
        case .languages: "globe"
        case .model: "cpu"
        case .privacy: "lock"
        }
    }
}

struct MainScreen: View {
    @Bindable var controller: Controller

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<SettingsPage?>(
                get: { controller.page },
                set: { if let page = $0 { controller.clearRecording(); controller.page = page } }
            )) {
                Section {
                    sidebarRow(.history)
                }
                Section("Einstellungen") {
                    ForEach(SettingsPage.allCases.filter { $0 != .history }) { sidebarRow($0) }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if controller.persistenceError {
                    Label("Lokale Änderungen konnten nicht gespeichert werden.", systemImage: "exclamationmark.triangle")
                        .padding(12)
                }
                if controller.page == .history {
                    HistoryScreen(controller: controller)
                } else {
                    Form {
                        switch controller.page {
                        case .history: EmptyView()
                        case .setup: setup
                        case .shortcuts: shortcuts
                        case .writing: writing
                        case .languages: languages
                        case .model: models
                        case .privacy: privacy
                        }
                        if let message = controller.settingsMessage {
                            Text(message).foregroundStyle(.secondary)
                        }
                    }
                    .formStyle(.grouped)
                }
            }
            .navigationTitle(controller.page.title)
        }
        .tint(.orange)
    }

    private func sidebarRow(_ page: SettingsPage) -> some View {
        Label(page.title, systemImage: page.icon).tag(page)
    }

    private var setup: some View {
        Group {
            Section("Bluebird Type & Speak einrichten") {
                Text("Markiere Text in deiner Mac-App. Verwende einen Kurzbefehl zum Korrigieren, Überarbeiten oder Übersetzen.")
                LabeledContent("Bedienungshilfen") {
                    Label(controller.trusted ? "Erlaubt" : "Erlaubnis fehlt",
                          systemImage: controller.trusted ? "checkmark.circle" : "exclamationmark.circle")
                }
                Button("Datenschutz-Einstellungen öffnen") { controller.askForAccessibility() }
                if #available(macOS 27.3, *) {
                    Text("Öffne „Umgehen von Schutzfunktionen für System und Apps“. Füge Bluebird Type & Speak über + hinzu. Wähle anschließend „Apps“ und erlaube den Zugriff für deine Quell-Apps.")
                        .foregroundStyle(.secondary)
                } else if !controller.trusted {
                    Text("Erlaube den Zugriff unter „Bedienungshilfen“, damit Bluebird Type & Speak markierten Text lesen und an derselben Stelle ersetzen kann.")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Lokales Modell") {
                    if controller.modelReady {
                        Label("Ausgewählt", systemImage: "checkmark.circle")
                    } else {
                        Button("Modell einrichten") { controller.page = .model }
                    }
                }
                if !controller.configuration.onboarding {
                    Button("Einrichtung abschließen") {
                        controller.configuration.onboarding = true
                        controller.page = .history
                    }
                    .disabled(!controller.trusted || !controller.modelReady)
                }
            }
            Section("Menüleiste") {
                Text("Öffne Bluebird Type & Speak über die Sprechblase in der Menüleiste. Das Fensterschließen beendet die App nicht. Über das Symbol im Dock kannst du das Fenster wieder öffnen.")
                Toggle("Bei der Anmeldung starten", isOn: Binding(
                    get: { controller.loginStatus == .enabled || controller.loginStatus == .requiresApproval },
                    set: { controller.setLogin($0) }))
                if controller.loginStatus == .requiresApproval {
                    Button("Anmeldeobjekte öffnen") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
        }
    }

    private var shortcuts: some View {
        Group {
            Section("Globale Kurzbefehle") {
                ForEach(ShortcutAction.allCases) { shortcut in
                    HStack(spacing: 8) {
                        Text(shortcut.title)
                        Spacer()
                        HStack(spacing: 8) {
                            if controller.shortcutConflicts.contains(shortcut) {
                                Image(systemName: "exclamationmark.triangle").help("Kurzbefehl ist belegt")
                            }
                            if controller.shortcutCapture == shortcut {
                                Text("Tastenkombination drücken").foregroundStyle(.secondary)
                                Button("Abbrechen") { controller.clearRecording() }
                            } else {
                                Button(controller.configuration.bindings[shortcut]?.display ?? String(localized: "Belegen")) {
                                    controller.beginRecording(shortcut)
                                }
                                .accessibilityLabel(Text("Kurzbefehl für \(shortcut.title) aufnehmen"))
                                Button {
                                    controller.setBinding(nil, shortcut)
                                } label: { Image(systemName: "xmark.circle") }
                                .help("Kurzbefehl entfernen")
                                .disabled(controller.configuration.bindings[shortcut] == nil)
                            }
                        }
                    }
                }
            }
            Section("Direkt ersetzen") {
                ForEach(TextAction.allCases) { action in
                    Toggle(action.title, isOn: Binding(
                        get: { controller.configuration.direct.contains(action) },
                        set: {
                            if $0 { controller.configuration.direct.insert(action) }
                            else { controller.configuration.direct.remove(action) }
                        }
                    ))
                }
                Text("Bei geänderter Auswahl oder in einem schreibgeschützten Feld öffnet Bluebird Type & Speak die Vorschau.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var writing: some View {
        Group {
            Section("Standard") {
                Picker("Schreibstil", selection: $controller.configuration.style) {
                    ForEach(WritingStyle.allCases) { Text($0.title).tag($0) }
                }
                Text("Bluebird Type & Speak verwendet bei direkter Ansprache in allen Stilen die Du-Form.")
                    .foregroundStyle(.secondary)
            }
            Section("Eigenes Stilprofil") {
                Text("Bearbeite Wortwahl, Satzlänge, Ton und typische Formulierungen. Aus deinen Beispielen kannst du lokal ein neues Profil ableiten.")
                    .foregroundStyle(.secondary)
                TextEditor(text: $controller.profile.text)
                    .frame(minHeight: 115).accessibilityLabel("Stilprofil")
                HStack {
                    if controller.styleAnalysis {
                        ProgressView().controlSize(.small)
                        Button("Analyse abbrechen") { controller.cancelWork() }
                    } else {
                        Button("Profil aus Beispielen ableiten") { controller.analyzeStyle() }
                            .disabled(!controller.modelReady || controller.running || controller.downloading
                                      || !controller.profile.examples.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                    }
                    Button("Profil löschen", role: .destructive) { controller.profile.text = "" }
                        .disabled(controller.profile.text.isEmpty || controller.styleAnalysis)
                }
            }
            Section("Stilbeispiele") {
                ForEach(controller.profile.examples) { example in
                    VStack(alignment: .leading, spacing: 8) {
                        TextEditor(text: Binding(
                            get: { controller.profile.examples.first(where: { $0.id == example.id })?.text ?? "" },
                            set: { text in
                                guard let index = controller.profile.examples.firstIndex(where: { $0.id == example.id }) else { return }
                                controller.profile.examples[index].text = text
                            }
                        ))
                        .frame(minHeight: 75).accessibilityLabel("Stilbeispiel")
                        Button("Beispiel löschen", role: .destructive) {
                            controller.profile.examples.removeAll { $0.id == example.id }
                        }
                    }
                }
                Button("Beispiel hinzufügen", systemImage: "plus") {
                    controller.profile.examples.append(StyleExample(text: ""))
                }
            }
        }
    }

    private var languages: some View {
        Section("Übersetzung") {
            Picker("Zielsprache für den Kurzbefehl", selection: $controller.configuration.lastLanguage) {
                ForEach(TargetLanguage.allCases) { Text($0.title).tag($0) }
            }
            Text("Bluebird Type & Speak erkennt die Ausgangssprache automatisch. Wähle im Aktionsmenü eine andere Zielsprache. Sie gilt danach auch für den Kurzbefehl.")
                .foregroundStyle(.secondary)
        }
    }

    private var models: some View {
        Group {
            Section("GGUF-Modell") {
                LabeledContent("Ausgewählt") {
                    Text(controller.configuration.modelPath.map { URL(fileURLWithPath: $0).lastPathComponent }
                         ?? String(localized: "Kein Modell"))
                        .lineLimit(1).truncationMode(.middle)
                }
                if controller.downloading {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Modell wird heruntergeladen oder geprüft …")
                        Button("Abbrechen") { controller.cancelDownload() }
                    }
                } else {
                    Button("Standardmodell laden · Qwen3.5 4B Q4_K_M · 3,01 GB") { controller.startDownload() }
                        .disabled(controller.running || controller.styleAnalysis)
                    Button("Vorhandenes GGUF-Modell auswählen …") { controller.chooseModel() }
                        .disabled(controller.running || controller.styleAnalysis)
                    Text("Der Download verbindet sich mit Hugging Face. Nach der Einrichtung läuft die Verarbeitung auf deinem Mac.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Laufzeit") {
                LabeledContent("llama.cpp mit Metal") {
                    Text(controller.configuration.runtimePath == nil ? "Mitgelieferte Laufzeit" : "Eigene Laufzeit")
                }
                Button("llama-server auswählen …") { controller.chooseRuntime() }
                    .disabled(controller.running || controller.styleAnalysis || controller.downloading)
                Toggle("Modell für Folgeanfragen im Speicher behalten", isOn: Binding(
                    get: { controller.configuration.keepWarm },
                    set: { controller.configuration.keepWarm = $0; if !$0 && !controller.running && !controller.styleAnalysis { controller.unloadModel() } }))
                .disabled(controller.running || controller.styleAnalysis)
                Button("Modell aus dem Speicher entladen") { controller.unloadModel() }
                    .disabled(controller.running || controller.styleAnalysis)
            }
        }
    }

    private var privacy: some View {
        Section("Speicherung auf diesem Mac") {
            Toggle("Originaltext und Ergebnis im Verlauf speichern", isOn: Binding(
                get: { controller.configuration.saveTexts },
                set: { controller.setSaveTexts($0) }))
            Text("Wenn du diese Option ausschaltest, entfernt Bluebird Type & Speak auch die gespeicherten Texte aus bisherigen Einträgen.")
                .foregroundStyle(.secondary)
            Picker("Verlauf aufbewahren", selection: Binding(
                get: { controller.configuration.retentionDays },
                set: { controller.configuration.retentionDays = $0; controller.pruneHistory() })) {
                Text("7 Tage").tag(7)
                Text("30 Tage").tag(30)
                Text("90 Tage").tag(90)
                Text("Unbegrenzt").tag(0)
            }
        }
    }
}

private struct HistoryScreen: View {
    let controller: Controller
    @ViewState private var search = ""
    @ViewState private var action: TextAction?
    @ViewState private var status: Outcome?
    @ViewState private var selected: UUID?
    @ViewState private var confirmClear = false

    private var filtered: [HistoryEntry] {
        controller.history.filter {
            (action == nil || action == $0.action) && (status == nil || status == $0.outcome) &&
            (search.isEmpty || [$0.app, $0.action.title, $0.variant, $0.outcome.title, $0.original, $0.result]
                .compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Verlauf durchsuchen", text: $search)
                Picker("Aktion", selection: $action) {
                    Text("Alle").tag(nil as TextAction?)
                    ForEach(TextAction.allCases) { Text($0.title).tag(Optional($0)) }
                }.fixedSize()
                Picker("Status", selection: $status) {
                    Text("Alle").tag(nil as Outcome?)
                    ForEach(Outcome.allCases) { Text($0.title).tag(Optional($0)) }
                }.fixedSize()
            }.padding(16)
            if filtered.isEmpty {
                ContentUnavailableView(controller.history.isEmpty ? "Noch kein Verlauf" : "Keine Treffer",
                                       systemImage: controller.history.isEmpty ? "clock" : "magnifyingglass")
            } else {
                Table(filtered, selection: $selected) {
                    TableColumn("Zeit") { Text($0.date, format: .dateTime.day().month().hour().minute()) }.width(min: 90, ideal: 120)
                    TableColumn("Quell-App", value: \.app).width(min: 64, ideal: 100)
                    TableColumn("Aktion") { Text($0.action.title) }.width(min: 74, ideal: 100)
                    TableColumn("Stil / Sprache", value: \.variant).width(min: 68, ideal: 105)
                    TableColumn("Status") { Text($0.outcome.title) }.width(min: 76, ideal: 110)
                    TableColumn("Dauer") { Text("\($0.seconds, format: .number.precision(.fractionLength(2))) s") }
                        .width(min: 52, ideal: 60)
                }
                if let entry = filtered.first(where: { $0.id == selected }), let original = entry.original {
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Original").font(.headline)
                            Text(original).textSelection(.enabled)
                            if let result = entry.result {
                                Text("Ergebnis").font(.headline)
                                Text(result).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }.frame(maxHeight: 200)
                }
            }
            HStack(spacing: 8) {
                Button("Eintrag löschen", role: .destructive) {
                    controller.history.removeAll { $0.id == selected }
                    selected = nil
                }.disabled(selected == nil || !filtered.contains { $0.id == selected })
                Spacer()
                Button("Verlauf leeren …", role: .destructive) { confirmClear = true }
                    .disabled(controller.history.isEmpty)
            }.padding(16)
        }
        .confirmationDialog("Verlauf leeren?", isPresented: $confirmClear) {
            Button("Verlauf leeren", role: .destructive) { controller.history.removeAll(); selected = nil }
            Button("Abbrechen", role: .cancel) {}
        }
    }
}

struct PreviewScreen: View {
    let source: String
    let action: String
    let original: String
    let result: String
    let canReplace: Bool
    let numbersChanged: Bool
    let apply: () -> Void
    let copy: () -> Void
    let save: () -> Void
    let cancel: () -> Void
    @ViewState private var showOriginal = false
    @ViewState private var exampleSaved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(action) · \(source)").font(.headline)
                Spacer()
                Toggle("Original", isOn: $showOriginal).toggleStyle(.checkbox)
            }
            ScrollView {
                Text(showOriginal ? original : result)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            if !canReplace {
                Label("Die ursprüngliche Auswahl ist nicht sicher erreichbar. Du kannst das Ergebnis kopieren.",
                      systemImage: "info.circle").foregroundStyle(.secondary)
            }
            if numbersChanged {
                Label("Prüfe die Zahlen vor dem Übernehmen. Das Modell hat mindestens eine verändert.",
                      systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(exampleSaved ? "Beispiel gespeichert" : "Als Stilbeispiel speichern") { save(); exampleSaved = true }
                    .disabled(exampleSaved)
                Spacer()
                Button("Abbrechen", action: cancel).keyboardShortcut(.cancelAction)
                Button("Kopieren", action: copy)
                Button("Übernehmen", action: apply).keyboardShortcut(.defaultAction).disabled(!canReplace)
            }
        }
        .padding(20)
        .tint(.orange)
    }
}
