import Foundation

enum FeedbackClient {
    struct Payload: Encodable {
        var id = UUID().uuidString.lowercased()
        let message: String
        let appVersion: String?
        let diagnostics: [String]?

        @MainActor init(message: String, includeDiagnostics: Bool) {
            self.message = message
            if includeDiagnostics, let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                appVersion = String((build.map { "\(version) (\($0))" } ?? version).prefix(64))
            } else {
                appVersion = nil
            }
            diagnostics = includeDiagnostics ? SupportDiagnostics.recent : nil
        }
    }

    struct Draft {
        static let maxLength = 1000
        var message = "" { didSet { if oldValue != message { pending = nil } } }
        var includeDiagnostics = false { didSet { if oldValue != includeDiagnostics { pending = nil } } }
        private var pending: Payload?

        var canSubmit: Bool {
            message.utf16.count <= Self.maxLength && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        @MainActor mutating func payloadForSubmission() -> Payload? {
            guard canSubmit else { return nil }
            if let pending { return pending }
            let payload = Payload(message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                  includeDiagnostics: includeDiagnostics)
            pending = payload
            return payload
        }
    }

    private struct Receipt: Decodable { let id: String }

    static var origin: URL? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NINGSHEN_UI_FEEDBACK_CONFIGURED"] == "1" {
            return URL(string: "https://feedback.ningshen.test")
        }
        #endif
        let configured = Bundle.main.object(forInfoDictionaryKey: "NingShenFeedbackOrigin") as? String ?? ""
        guard configured.range(of: #"^https://[a-z0-9-]+(\.[a-z0-9-]+)+$"#, options: .regularExpression) != nil else {
            return nil
        }
        return URL(string: configured)
    }

    static func send(_ payload: Payload, to origin: URL, session: URLSession = .shared) async throws -> String {
        var request = URLRequest(url: origin.appendingPathComponent("v1/feedback"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, [200, 201].contains(response.statusCode),
              data.count <= 4096 else { throw URLError(.badServerResponse) }
        let receipt = try JSONDecoder().decode(Receipt.self, from: data)
        guard receipt.id == payload.id else { throw URLError(.badServerResponse) }
        return receipt.id
    }
}

@MainActor
enum SupportDiagnostics {
    private(set) static var recent: [String] = []

    static func record(_ message: String) {
        recent.append(message)
        if recent.count > 10 { recent.removeFirst() }
    }
}
