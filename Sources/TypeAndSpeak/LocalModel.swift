import Foundation
import CryptoKit

struct ModelFiles {
    static let downloadURL = URL(string: "https://huggingface.co/bartowski/Qwen_Qwen3.5-4B-GGUF/resolve/4168f45a16a1290d65a4ec0fa312ae917a4c15d6/Qwen_Qwen3.5-4B-Q4_K_M.gguf")!
    static let downloadDigest = "13c16f426047e2de38cd075bdade4a7bcbc8c774384876f677740cda65f8a983"
    static let downloadName = "Qwen3.5-4B-Q4_K_M.gguf"

    static func validate(_ url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard try handle.read(upToCount: 4) == Data("GGUF".utf8) else { throw ActionError.invalidModel }
    }

    static func verify(_ url: URL, sha256 expected: String) throws {
        try validate(url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while let block = try handle.read(upToCount: 1_048_576), !block.isEmpty {
            try Task.checkCancellation()
            digest.update(data: block)
        }
        let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
        guard hash == expected else { throw ActionError.download }
    }
}

private final class LoopbackOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor LocalModel {
    private struct Server {
        let process: Process
        let endpoint: URL
        let key: String
        let model: URL
        let runtime: URL
    }

    private struct Completion: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    private var server: Server?
    private var running = false
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 300
        session = URLSession(configuration: configuration, delegate: LoopbackOnly(), delegateQueue: nil)
    }

    func unload() {
        if let process = server?.process, process.isRunning { process.terminate() }
        server = nil
    }

    func transform(_ text: String, action: TextAction, style: WritingStyle, language: TargetLanguage, profile: String,
                   model: URL, runtime: URL, keepWarm: Bool) async throws -> String {
        guard text.utf8.count <= 27_000 else { throw ActionError.limit }
        defer { if !keepWarm || Task.isCancelled { unload() } }
        var result = ""
        for (section, needsInference) in OutputReview.sections(text) {
            try Task.checkCancellation()
            let trim = section.trimmingCharacters(in: .whitespacesAndNewlines)
            guard needsInference, !trim.isEmpty, let range = section.range(of: trim) else {
                result += section
                continue
            }
            let protected = OutputReview.protect(trim)
            let request = ModelRequest.text(protected.text, action: action, style: style, language: language, profile: profile)
            let processed = try await complete(request, model: model, runtime: runtime, keepWarm: true)
            let restored = try protected.restore(processed.trimmingCharacters(in: .whitespacesAndNewlines))
            result += section[..<range.lowerBound] + restored + section[range.upperBound...]
        }
        return result
    }

    func complete(_ input: ModelRequest, model: URL, runtime: URL, keepWarm: Bool) async throws -> String {
        guard !running else { throw ActionError.busy }
        running = true
        defer {
            running = false
            if !keepWarm || Task.isCancelled { unload() }
        }
        guard input.input.utf8.count <= 27_000 else { throw ActionError.limit }
        let server = try await launch(model: model, runtime: runtime)
        try Task.checkCancellation()
        var request = makeRequest(server, path: "v1/chat/completions")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "messages": [
                ["role": "system", "content": input.system],
                ["role": "user", "content": input.input]
            ],
            "max_tokens": input.tokenLimit, "temperature": 0.1, "seed": 1234,
            "chat_template_kwargs": ["enable_thinking": false],
            "reasoning_budget": 0, "stream": false
        ])
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ActionError.backend }
        let choice = try JSONDecoder().decode(Completion.self, from: data).choices.first
        guard choice?.finish_reason == "stop", let text = choice?.message.content,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ActionError.incomplete
        }
        return text
    }

    private func makeRequest(_ server: Server, path: String) -> URLRequest {
        var request = URLRequest(url: server.endpoint.appending(path: path))
        request.setValue("Bearer " + server.key, forHTTPHeaderField: "Authorization")
        return request
    }

    private func launch(model: URL, runtime: URL) async throws -> Server {
        if let server, server.process.isRunning, server.model == model, server.runtime == runtime {
            return server
        }
        unload()
        try ModelFiles.validate(model)
        guard FileManager.default.isExecutableFile(atPath: runtime.path) else { throw ActionError.runtime }
        let process = Process()
        let port = Int.random(in: 49152...65534)
        let key = UUID().uuidString
        let server = Server(process: process, endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                            key: key, model: model, runtime: runtime)
        process.executableURL = runtime
        process.currentDirectoryURL = runtime.deletingLastPathComponent()
        process.arguments = ["-m", model.path, "--host", "127.0.0.1", "--port", String(port),
                             "--api-key", key, "-c", "16384", "-np", "1", "-ngl", "99", "--no-webui", "--no-slots", "--reasoning", "off"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        self.server = server
        do {
            let deadline = ContinuousClock.now.advanced(by: .seconds(90))
            while ContinuousClock.now < deadline, process.isRunning {
                try Task.checkCancellation()
                var health = makeRequest(server, path: "health")
                health.timeoutInterval = 2
                if let (_, response) = try? await session.data(for: health),
                   (response as? HTTPURLResponse)?.statusCode == 200, process.isRunning {
                    return server
                }
                try await Task.sleep(for: .milliseconds(150))
            }
            throw ActionError.backend
        } catch {
            unload()
            throw error
        }
    }
}
