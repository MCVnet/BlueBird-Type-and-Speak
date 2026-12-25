import Foundation

@main
struct Benchmark {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 3 else {
            FileHandle.standardError.write(Data("Usage: benchmark /path/to/llama-server /path/to/model.gguf\n".utf8))
            Foundation.exit(2)
        }
        let model = URL(fileURLWithPath: args[2])
        let runtime = URL(fileURLWithPath: args[1])
        let engine = LocalModel()
        let correction = "Haben Sie zeit, das wir Morgen um 14 Uhr über das Projekt Nord sprechen? Die Unterlagen sind schon fertig."
        let invitation = "Können Sie den Termin am Dienstag um 14 Uhr bestätigen? Der Raum 312 ist reserviert."
        let plain = "Der Club startet das Training am Montag. Die erste Runde dauert rund 20 Minuten. Genauere Details folgen in einer Nachricht."
        let long = (1...24).map {
            "Abschnitt \($0): Am Montag traf sich das Team für die Planung. Können Sie bitte den Bericht prüfen? Die Präsentation ist für Freitag geplant."
        }.joined(separator: "\n\n")
        let cases: [(String, ModelRequest)] = [
            ("cold-de", .text(correction, action: .correct, style: .personal, language: .english, profile: "")),
            ("warm-de", .text(correction, action: .correct, style: .personal, language: .english, profile: "")),
            ("english", .text(invitation, action: .translate, style: .personal, language: .english, profile: "")),
            ("spanish", .text(invitation, action: .translate, style: .personal, language: .spanish, profile: "")),
            ("french", .text(invitation, action: .translate, style: .personal, language: .french, profile: "")),
            ("personal", .text(plain, action: .revise, style: .personal, language: .english, profile: "")),
            ("professional", .text(correction, action: .revise, style: .professional, language: .english, profile: "")),
            ("sporty", .text(plain, action: .revise, style: .sporty, language: .english, profile: "")),
            ("custom", .text(plain, action: .revise, style: .custom, language: .english, profile: "Schreibe kurze Hauptsätze. Nutze das Wort Team nur wenn es bereits vorkommt. Ruhiger Ton.")),
            ("quotes", .text("Bitte sagen Sie: „Haben Sie Zeit?“ Termin: 14 Uhr.", action: .translate, style: .personal, language: .french, profile: "")),
            ("profile", .profile(["Heute ist der Anfang. Der nächste Schritt ist klar.", "Du hast die Wahl. Nimm dir kurz Zeit."])),
            ("long", .text(long, action: .correct, style: .personal, language: .english, profile: ""))
        ]
        for (name, request) in cases {
            let start = ContinuousClock.now
            do {
                let output: String
                switch name {
                case "long":
                    output = try await engine.transform(long, action: .correct, style: .personal, language: .english,
                                                        profile: "", model: model, runtime: runtime, keepWarm: true)
                case "quotes":
                    output = try await engine.transform(request.input, action: .translate, style: .personal, language: .french,
                                                        profile: "", model: model, runtime: runtime, keepWarm: true)
                default:
                    output = try await engine.complete(request, model: model, runtime: runtime, keepWarm: true)
                }
                let time = start.duration(to: .now).components
                let seconds = Double(time.seconds) + Double(time.attoseconds) / 1e18
                let bytes = try JSONSerialization.data(withJSONObject: [
                    "case": name, "seconds": seconds, "inputBytes": request.input.utf8.count, "output": output
                ], options: [.sortedKeys, .withoutEscapingSlashes])
                FileHandle.standardOutput.write(bytes + Data("\n".utf8))
            } catch {
                FileHandle.standardError.write(Data("\(name): \(error.localizedDescription)\n".utf8))
            }
        }
        let probe = Task {
            try await engine.complete(cases.last!.1, model: model, runtime: runtime, keepWarm: true)
        }
        try await Task.sleep(for: .milliseconds(50))
        probe.cancel()
        do {
            _ = try await probe.value
            FileHandle.standardError.write(Data("Cancellation failed: request completed\n".utf8))
        } catch {
            print("Cancellation observed: \(probe.isCancelled)")
        }
        await engine.unload()
    }
}
