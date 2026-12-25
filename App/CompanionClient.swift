import Foundation

final class CompanionClient {
    private struct ErrorBody: Decodable {
        let error: String?
    }

    private struct EmptyBody: Encodable {}
    private struct InviteCreateBody: Encodable { let note: String? }
    private struct InviteCodeBody: Encodable { let code: String }
    private struct PreferencesBody: Encodable {
        let sharingEnabled: Bool?
        let interactionMode: String?
    }
    private struct BlockBody: Encodable { let targetUserId: String }
    private struct LeaveSpaceBody: Decodable { let left: Bool; let spaceId: String }
    private struct PresenceAckBody: Decodable { let state: String; let updatedAt: Int64? }
    private struct UserWrapper: Decodable { let user: CompanionUser }
    private struct OkBody: Decodable { let ok: Bool? }

    let origin: URL
    let consentedPolicyVersion: String?
    let token: String?
    let allowLocalhost: Bool
    private let session: URLSession

    init(
        origin: URL,
        consentedPolicyVersion: String?,
        token: String?,
        allowLocalhost: Bool = false,
        session: URLSession = .shared
    ) {
        self.origin = origin
        self.consentedPolicyVersion = consentedPolicyVersion
        self.token = token
        self.allowLocalhost = allowLocalhost
        self.session = session
    }

    static var configuredOrigin: URL? {
        #if DEBUG
        if let envOrigin = ProcessInfo.processInfo.environment["NINGSHEN_COMPANION_ORIGIN"],
           CompanionProtocol.isValidOrigin(envOrigin, allowLocalhost: true) {
            return URL(string: envOrigin)
        }
        #endif
        let plistValue = Bundle.main.object(forInfoDictionaryKey: "NingShenCompanionOrigin") as? String ?? ""
        guard CompanionProtocol.isValidOrigin(plistValue, allowLocalhost: false) else {
            return nil
        }
        return URL(string: plistValue)
    }

    private func send<Body: Encodable, Result: Decodable>(
        method: String,
        path: String,
        body: Body? = Optional<EmptyBody>.none,
        requiresAuth: Bool = true
    ) async throws -> Result {
        // Hard circuit breaker: zero network requests before explicit consent.
        try CompanionConsentGate.assertAllowed(consentedPolicyVersion: consentedPolicyVersion)
        guard CompanionProtocol.isValidOrigin(origin.absoluteString, allowLocalhost: allowLocalhost) else {
            throw CompanionError.unconfiguredOrigin
        }
        if requiresAuth, (token ?? "").isEmpty {
            throw CompanionError.unauthorized
        }

        let normalizedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let components = normalizedPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var url = origin.appendingPathComponent(String(components[0]))
        if components.count == 2,
           var urlComponents = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            urlComponents.percentEncodedQuery = String(components[1])
            if let composed = urlComponents.url { url = composed }
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if requiresAuth, let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw CompanionError.networkError
        }

        guard let http = response as? HTTPURLResponse else {
            throw CompanionError.networkError
        }
        guard (200...299).contains(http.statusCode) else {
            let parsed = try? JSONDecoder().decode(ErrorBody.self, from: data)
            let code = parsed?.error ?? "http_error"
            if http.statusCode == 401 {
                throw CompanionError.unauthorized
            }
            throw CompanionError.serverError(status: http.statusCode, code: code)
        }

        do {
            return try JSONDecoder().decode(Result.self, from: data)
        } catch {
            throw CompanionError.networkError
        }
    }

    func loginGuest(nickname: String, coat: String, tails: Int) async throws -> CompanionGuestAuthResponse {
        let req = try CompanionGuestAuthRequest(nickname: nickname, coat: coat, tails: tails)
        return try await send(method: "POST", path: "/v1/auth/guest", body: req, requiresAuth: false)
    }

    func recoverGuest(rawCode: String) async throws -> CompanionRecoverResponse {
        let req = try CompanionRecoverRequest(rawCode: rawCode)
        return try await send(method: "POST", path: "/v1/auth/recover", body: req, requiresAuth: false)
    }

    func getMe() async throws -> CompanionMeResponse {
        try await send(method: "GET", path: "/v1/me")
    }

    func updateProfile(nickname: String? = nil, coat: String? = nil, tails: Int? = nil) async throws -> CompanionUser {
        let req = try CompanionProfileUpdateRequest(nickname: nickname, coat: coat, tails: tails)
        let wrapper: UserWrapper = try await send(method: "PATCH", path: "/v1/me/profile", body: req)
        return wrapper.user
    }

    func createInvite(note: String) async throws -> CompanionInviteCreated {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await send(
            method: "POST",
            path: "/v1/invites",
            body: InviteCreateBody(note: trimmed.isEmpty ? nil : trimmed)
        )
    }

    func revokeInvite(id: String) async throws {
        let _: OkBody = try await send(
            method: "DELETE",
            path: "/v1/invites/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)"
        )
    }

    func previewInvite(code: String) async throws -> CompanionInvitePreview {
        guard CompanionProtocol.isValidInviteCode(code) else {
            throw CompanionError.invalidPayload("请输入 6 位数字邀请码")
        }
        return try await send(
            method: "POST",
            path: "/v1/invites/preview",
            body: InviteCodeBody(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
        )
    }

    func claimInvite(code: String) async throws -> CompanionClaimResponse {
        guard CompanionProtocol.isValidInviteCode(code) else {
            throw CompanionError.invalidPayload("请输入 6 位数字邀请码")
        }
        return try await send(
            method: "POST",
            path: "/v1/invites/claim",
            body: InviteCodeBody(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
        )
    }

    func leaveSpace() async throws {
        let _: LeaveSpaceBody = try await send(method: "POST", path: "/v1/spaces/leave")
    }

    func updatePreferences(sharingEnabled: Bool? = nil, interactionMode: CompanionInteractionMode? = nil) async throws -> CompanionSpace {
        try await send(
            method: "PATCH",
            path: "/v1/spaces/preferences",
            body: PreferencesBody(sharingEnabled: sharingEnabled, interactionMode: interactionMode?.rawValue)
        )
    }

    func updatePresence(state: String, sessionId: String? = nil, startedAt: Int64? = nil, elapsedSeconds: Int = 0) async throws {
        let req = try CompanionPresenceUpdateRequest(
            state: state,
            sessionId: sessionId,
            startedAt: startedAt,
            elapsedSeconds: elapsedSeconds
        )
        let _: PresenceAckBody = try await send(method: "PUT", path: "/v1/presence", body: req)
    }

    func getPresence() async throws -> CompanionPresenceResponse {
        try await send(method: "GET", path: "/v1/presence")
    }

    func sendInteraction(_ type: CompanionInteractionType) async throws -> CompanionInteractionCreated {
        try await send(method: "POST", path: "/v1/interactions", body: CompanionInteractionRequest(type))
    }

    func listInteractions() async throws -> CompanionInteractionsResponse {
        try await send(method: "GET", path: "/v1/interactions")
    }

    func recordWeeklyRound(sessionId: String, endedAt: Int64, effectiveMinutes: Int, tzOffsetMinutes: Int) async throws -> CompanionWeeklyRoundResult {
        let req = try CompanionWeeklyRoundRequest(
            sessionId: sessionId,
            endedAt: endedAt,
            effectiveMinutes: effectiveMinutes,
            tzOffsetMinutes: tzOffsetMinutes
        )
        return try await send(method: "POST", path: "/v1/weekly/rounds", body: req)
    }

    func getWeeklySummary(weekKey: String? = nil) async throws -> CompanionWeeklySummary {
        let query = weekKey.map { "?week=\($0)" } ?? ""
        return try await send(method: "GET", path: "/v1/weekly/summary\(query)")
    }

    func blockUser(targetUserId: String) async throws {
        let _: [String: AnyCodableIgnorable] = try await send(
            method: "POST",
            path: "/v1/safety/block",
            body: BlockBody(targetUserId: targetUserId)
        )
    }

    func reportAbuse(targetUserId: String, reason: CompanionReportReason, note: String) async throws {
        let req = try CompanionReportRequest(targetUserId: targetUserId, reason: reason, note: note)
        let _: [String: String] = try await send(method: "POST", path: "/v1/safety/report", body: req)
    }

    func logout() async throws {
        let _: OkBody = try await send(method: "POST", path: "/v1/auth/logout")
    }

    func deleteAccount() async throws {
        let _: [String: Bool] = try await send(method: "DELETE", path: "/v1/account")
    }
}

private struct AnyCodableIgnorable: Decodable {
    init(from decoder: Decoder) throws {
        _ = try? decoder.singleValueContainer()
    }
}
