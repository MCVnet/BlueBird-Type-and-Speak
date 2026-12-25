import AppKit
import Foundation

private struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@main
struct TypeAndSpeakTests {
    @MainActor static func main() throws {
        try defaults()
        try prompts()
        try quotesAndParagraphs()
        try files()
        try clipboard()
        print("PASS: defaults, actions and styles, quotes and paragraphs, local storage, GGUF, clipboard.")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        guard condition else { throw TestFailure(message: message) }
    }

    private static func defaults() throws {
        let config = Configuration()
        try expect(!config.saveTexts, "Originals and results must be opt-in")
        try expect(config.direct.isEmpty, "Preview must be the default")
        try expect(config.retentionDays == 30, "Default retention changed")
        try expect(Set(config.bindings.keys) == Set(ShortcutAction.allCases), "A shortcut is missing")
    }

    private static func prompts() throws {
        for style in WritingStyle.allCases {
            let request = ModelRequest.text("Could you help us with the text by Monday?", action: .revise, style: style,
                                            language: .english, profile: "Use short sentences.")
            try expect(request.system.contains("informal second person"), "Informal address missing")
            try expect(request.system.contains(style.instruction), "Style missing")
            try expect(request.system.contains("Use short sentences.") == (style == .custom), "Custom profile leaked")
        }
        for language in TargetLanguage.allCases {
            let request = ModelRequest.text("Ich bin bereit.", action: .translate, style: .custom,
                                            language: language, profile: "Kurze Hauptsätze.")
            try expect(request.system.contains(language.instruction), "Target language missing")
            try expect(!request.system.contains("Kurze Hauptsätze."), "Style prompt altered translation")
        }
    }

    private static func quotesAndParagraphs() throws {
        let source = "Sie sagte: „Sind Sie da?“ 〔Q1〕. «Encore !»"
        let protected = OutputReview.protect(source)
        try expect(protected.text.contains("〔Q2〕") && protected.text.contains("〔Q3〕"), "Marker collision")
        let restored = try protected.restore("She said: 〔Q2〕 〔Q1〕. 〔Q3〕")
        try expect(OutputReview.quotationsIntact(source, restored), "Quotation restoration failed")
        do {
            _ = try protected.restore("She said: 〔Q2〕.")
            throw TestFailure(message: "Dropped quotation went undetected")
        } catch ActionError.incomplete {}
        try expect(OutputReview.sections("A\n \nB\nC\n\nD").map(\.0) == ["A", "\n \n", "B\nC", "\n\n", "D"],
                   "Paragraph spacing changed")
        try expect(!OutputReview.preservesNumbers("14 Uhr in Raum 312.", "15 Uhr in Raum 312."),
                   "Changed numeric literal went undetected")
    }

    private static func files() throws {
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let store = LocalStore(directory: temporary)
        let entry = HistoryEntry(date: .now, app: "TextEdit", action: .correct, style: .personal,
                                 language: .english, outcome: .replaced, seconds: 1.25)
        try store.write([entry], to: "history.json")
        let loaded: [HistoryEntry] = store.read("history.json", default: [])
        try expect(loaded.first?.id == entry.id && loaded.first?.seconds == 1.25, "History round trip failed")
        let json = try String(contentsOf: temporary.appending(path: "history.json"), encoding: .utf8)
        try expect(!json.contains("original") && !json.contains("result"), "Text persisted without consent")
        let modelFile = temporary.appending(path: "model.gguf")
        try Data("fake".utf8).write(to: modelFile)
        do {
            try ModelFiles.validate(modelFile)
            throw TestFailure(message: "Invalid GGUF accepted")
        } catch ActionError.invalidModel {}
        try Data("GGUF".utf8).write(to: modelFile)
        try ModelFiles.validate(modelFile)
        do {
            try ModelFiles.verify(modelFile, sha256: "wrong")
            throw TestFailure(message: "Invalid digest accepted")
        } catch ActionError.download {}
    }

    @MainActor private static func clipboard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let initial = NSPasteboardItem()
        initial.setString("Before", forType: .string)
        let custom = NSPasteboard.PasteboardType("de.mcvnet.typeandspeak.test")
        initial.setData(Data([4, 8, 15, 16, 23, 42]), forType: custom)
        board.writeObjects([initial])
        let backup = Clipboard.Backup(board)
        board.clearContents()
        board.setString("Temporary", forType: .string)
        let lease = board.changeCount
        backup.restore(board, ifUnchanged: lease)
        try expect(board.string(forType: .string) == "Before", "Clipboard string restoration failed")
        try expect(board.data(forType: custom) == Data([4, 8, 15, 16, 23, 42]), "Clipboard data restoration failed")
        board.clearContents()
        board.setString("User changed", forType: .string)
        backup.restore(board, ifUnchanged: lease)
        try expect(board.string(forType: .string) == "User changed", "Clipboard overwrote a newer owner")
    }
}
