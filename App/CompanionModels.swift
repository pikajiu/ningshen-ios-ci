import Foundation

enum CompanionPolicy {
    static let currentVersion = "2026-12-v1"
    static let presenceTTLSeconds: TimeInterval = 120
    static let heartbeatIntervalSeconds: TimeInterval = 30
    static let validCoats: Set<String> = [
        "snow", "wisteria", "moon", "autumn", "apricot", "dai", "maple", "jade"
    ]
    static let validPresenceStates: Set<String> = ["online", "focusing", "paused", "finished"]
}

enum CompanionInteractionType: String, CaseIterable, Identifiable, Codable {
    case tea
    case woodfish
    case petEar = "pet_ear"
    case incense

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tea: return "递一盏茶"
        case .woodfish: return "轻敲木鱼"
        case .petEar: return "摸摸狐耳"
        case .incense: return "燃一炷香"
        }
    }

    func notice(from partnerName: String) -> String {
        let who = partnerName.isEmpty ? "同桌" : partnerName
        switch self {
        case .tea: return "\(who)递来一盏温茶"
        case .woodfish: return "\(who)替你轻敲了一声木鱼"
        case .petEar: return "\(who)轻轻摸了摸狐耳"
        case .incense: return "\(who)在案头燃起一炷清香"
        }
    }
}

enum CompanionInteractionMode: String, CaseIterable, Identifiable, Codable {
    case live
    case roundEnd = "round_end"
    case muted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .live: return "实时轻提示"
        case .roundEnd: return "轮末可见"
        case .muted: return "静音"
        }
    }
}

enum CompanionReportReason: String, CaseIterable, Identifiable, Codable {
    case harassment
    case spam
    case impersonation
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .harassment: return "骚扰或不当行为"
        case .spam: return "刷屏打扰"
        case .impersonation: return "冒充他人"
        case .other: return "其他原因"
        }
    }
}

enum CompanionError: Error, Equatable {
    case consentRequired
    case unconfiguredOrigin
    case unauthorized
    case invalidPayload(String)
    case serverError(status: Int, code: String)
    case networkError

    var localizedMessage: String {
        switch self {
        case .consentRequired:
            return "请先阅读并同意联网共修隐私说明"
        case .unconfiguredOrigin:
            return "共修服务地址尚未配置"
        case .unauthorized:
            return "登录已过期，请用恢复码重新找回或重新开启"
        case .invalidPayload(let msg):
            return msg
        case .serverError(_, let code):
            return CompanionProtocol.localizedErrorMessage(for: code)
        case .networkError:
            return "暂时连不上服务器，单人专注不受影响"
        }
    }
}

struct CompanionUser: Codable, Equatable {
    let id: String
    let nickname: String
    let foxCoat: String
    let foxTails: Int
    let consentedPolicyVersion: String?
    let consentedAt: Int64?
    let createdAt: Int64
}

struct CompanionPartner: Codable, Equatable {
    let id: String
    let nickname: String
    let foxCoat: String
    let foxTails: Int
}

struct CompanionSpace: Codable, Equatable {
    let id: String
    let seatRole: String
    let partner: CompanionPartner?
    let sharingEnabled: Bool
    let interactionMode: String
    let createdAt: Int64
}

struct CompanionEntitlement: Codable, Equatable {
    let status: String
    let seatRole: String
    let source: String?
    let productId: String
    let startedAt: Int64?
    let expiresAt: Int64?
    let canInvite: Bool
}

struct CompanionMeResponse: Codable, Equatable {
    let user: CompanionUser
    let space: CompanionSpace?
    let entitlement: CompanionEntitlement
}

struct CompanionGuestAuthResponse: Codable, Equatable {
    let token: String
    let recoveryCode: String
    let user: CompanionUser
}

struct CompanionRecoverResponse: Codable, Equatable {
    let token: String
    let recoveryCode: String
    let user: CompanionUser
}

struct CompanionInviteCreated: Codable, Equatable {
    let inviteId: String
    let code: String
    let expiresAt: Int64
}

struct CompanionInvitePreview: Codable, Equatable {
    let inviteId: String
    let inviterNickname: String
    let inviterFoxCoat: String
    let inviterFoxTails: Int
    let note: String
    let expiresAt: Int64
}

struct CompanionClaimResponse: Codable, Equatable {
    let space: CompanionSpace
    let entitlement: CompanionEntitlement
}

struct CompanionPresenceSelf: Codable, Equatable {
    let state: String
    let sessionId: String?
    let startedAt: Int64?
    let elapsedSeconds: Int
    let updatedAt: Int64?
    let stale: Bool
}

struct CompanionPresencePartner: Codable, Equatable {
    let nickname: String?
    let foxCoat: String?
    let foxTails: Int?
    let state: String
    let sessionId: String?
    let startedAt: Int64?
    let elapsedSeconds: Int?
    let updatedAt: Int64?
    let stale: Bool
    let sharingEnabled: Bool?
}

struct CompanionPresenceResponse: Codable, Equatable {
    let selfState: CompanionPresenceSelf?
    let partner: CompanionPresencePartner?
    let blocked: Bool?
    let entitlementStatus: String?
    let serverTime: Int64

    enum CodingKeys: String, CodingKey {
        case selfState = "self"
        case partner, blocked, entitlementStatus, serverTime
    }
}

struct CompanionInteractionCreated: Codable, Equatable {
    let id: String
    let type: String
    let suppressed: Bool
    let deferredUntilRoundEnd: Bool
    let createdAt: Int64
}

struct CompanionInteractionItem: Codable, Equatable, Identifiable {
    let id: String
    let type: String
    let createdAt: Int64
}

struct CompanionInteractionsResponse: Codable, Equatable {
    let items: [CompanionInteractionItem]
    let mode: String?
    let deferred: Bool?
    let blocked: Bool?
}

struct CompanionWeeklyRoundResult: Codable, Equatable {
    let recorded: Bool
    let idempotent: Bool
    let weekKey: String
}

struct CompanionWeeklyShareCard: Codable, Equatable {
    let title: String
    let summary: String
    let containsPersonalBreakdown: Bool
    let containsInviteCode: Bool
}

struct CompanionWeeklySummary: Codable, Equatable {
    let weekKey: String
    let totalMinutes: Int
    let sharedRounds: Int
    let shareCard: CompanionWeeklyShareCard
}

// MARK: - Strict Whitelist Request Payloads

struct CompanionGuestAuthRequest: Encodable {
    let nickname: String
    let consentPolicyVersion: String
    let foxCoat: String
    let foxTails: Int

    init(nickname: String, coat: String, tails: Int) throws {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 24 else {
            throw CompanionError.invalidPayload("昵称需为 1–24 个字")
        }
        guard CompanionPolicy.validCoats.contains(coat) else {
            throw CompanionError.invalidPayload("无效的毛色编号")
        }
        guard (1...9).contains(tails) else {
            throw CompanionError.invalidPayload("尾数需为 1–9")
        }
        self.nickname = trimmed
        self.consentPolicyVersion = CompanionPolicy.currentVersion
        self.foxCoat = coat
        self.foxTails = tails
    }
}

struct CompanionRecoverRequest: Encodable {
    let recoveryCode: String

    init(rawCode: String) throws {
        guard let normalized = CompanionProtocol.normalizeRecoveryCode(rawCode) else {
            throw CompanionError.invalidPayload("请输入正确的恢复码（形如 NS-XXXX-XXXX）")
        }
        self.recoveryCode = normalized
    }
}

struct CompanionProfileUpdateRequest: Encodable {
    let nickname: String?
    let foxCoat: String?
    let foxTails: Int?

    init(nickname: String? = nil, coat: String? = nil, tails: Int? = nil) throws {
        if let nickname {
            let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 24 else {
                throw CompanionError.invalidPayload("昵称需为 1–24 个字")
            }
            self.nickname = trimmed
        } else {
            self.nickname = nil
        }
        if let coat {
            guard CompanionPolicy.validCoats.contains(coat) else {
                throw CompanionError.invalidPayload("无效的毛色编号")
            }
            self.foxCoat = coat
        } else {
            self.foxCoat = nil
        }
        if let tails {
            guard (1...9).contains(tails) else {
                throw CompanionError.invalidPayload("尾数需为 1–9")
            }
            self.foxTails = tails
        } else {
            self.foxTails = nil
        }
    }
}

struct CompanionPresenceUpdateRequest: Encodable {
    let state: String
    let sessionId: String?
    let startedAt: Int64?
    let elapsedSeconds: Int

    init(state: String, sessionId: String? = nil, startedAt: Int64? = nil, elapsedSeconds: Int = 0) throws {
        guard CompanionPolicy.validPresenceStates.contains(state) else {
            throw CompanionError.invalidPayload("无效的专注状态")
        }
        guard (0...86_400).contains(elapsedSeconds) else {
            throw CompanionError.invalidPayload("无效的专注时长")
        }
        if let sessionId, !CompanionProtocol.isValidSessionId(sessionId) {
            throw CompanionError.invalidPayload("无效的轮次标识")
        }
        self.state = state
        self.sessionId = sessionId
        self.startedAt = startedAt
        self.elapsedSeconds = elapsedSeconds
    }
}

struct CompanionInteractionRequest: Encodable {
    let type: String

    init(_ type: CompanionInteractionType) {
        self.type = type.rawValue
    }
}

struct CompanionWeeklyRoundRequest: Encodable {
    let sessionId: String
    let endedAt: Int64
    let effectiveMinutes: Int
    let tzOffsetMinutes: Int

    init(sessionId: String, endedAt: Int64, effectiveMinutes: Int, tzOffsetMinutes: Int) throws {
        guard CompanionProtocol.isValidSessionId(sessionId) else {
            throw CompanionError.invalidPayload("无效的轮次标识")
        }
        guard (1...720).contains(effectiveMinutes) else {
            throw CompanionError.invalidPayload("有效分钟数超出范围")
        }
        guard endedAt > 0 else {
            throw CompanionError.invalidPayload("无效的结束时间")
        }
        guard (-720...840).contains(tzOffsetMinutes) else {
            throw CompanionError.invalidPayload("无效的时区偏移")
        }
        self.sessionId = sessionId
        self.endedAt = endedAt
        self.effectiveMinutes = effectiveMinutes
        self.tzOffsetMinutes = tzOffsetMinutes
    }
}

struct CompanionReportRequest: Encodable {
    let targetUserId: String
    let reason: String
    let note: String?

    init(targetUserId: String, reason: CompanionReportReason, note: String = "") throws {
        let target = targetUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CompanionError.invalidPayload("缺少举报对象")
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedNote.count <= 300 else {
            throw CompanionError.invalidPayload("补充说明最多 300 字")
        }
        self.targetUserId = target
        self.reason = reason.rawValue
        self.note = trimmedNote.isEmpty ? nil : trimmedNote
    }
}

struct CompanionConsentGate {
    static func assertAllowed(consentedPolicyVersion: String?) throws {
        guard consentedPolicyVersion == CompanionPolicy.currentVersion else {
            throw CompanionError.consentRequired
        }
    }
}

enum CompanionProtocol {
    private static let allowedRecoveryChars = CharacterSet(charactersIn: "ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func sanitizeCoat(_ coat: String) -> String {
        CompanionPolicy.validCoats.contains(coat) ? coat : "snow"
    }

    static func sanitizeTails(_ tails: Int) -> Int {
        min(9, max(1, tails))
    }

    static func normalizeRecoveryCode(_ raw: String) -> String? {
        let compact = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard compact.count == 10, compact.hasPrefix("NS") else { return nil }
        let body = String(compact.dropFirst(2))
        guard body.unicodeScalars.allSatisfy({ allowedRecoveryChars.contains($0) }) else { return nil }
        let prefix = body.prefix(4)
        let suffix = body.suffix(4)
        return "NS-\(prefix)-\(suffix)"
    }

    static func isValidInviteCode(_ code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count == 6 && trimmed.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
    }

    static func isValidSessionId(_ id: String) -> Bool {
        guard (8...80).contains(id.count) else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
                || ("0"..."9").contains(scalar) || scalar == "_" || scalar == "-"
        }
    }

    static func isValidOrigin(_ raw: String, allowLocalhost: Bool = false) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        guard let url = URL(string: normalized), let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(), !host.isEmpty else { return false }
        if scheme == "https" {
            return host.contains(".") && url.user == nil && url.password == nil
        }
        if allowLocalhost && scheme == "http" {
            return host == "127.0.0.1" || host == "localhost"
        }
        return false
    }

    static func parseDeepLink(_ url: URL) -> (isCompanion: Bool, inviteCode: String?) {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            return (false, nil)
        }
        let matchesCustom = (scheme == "ningshen" && host == "companion")
        let matchesAppLink = (scheme == "https" && host == "ningshen.drcn.agconnect.link"
            && url.path.hasPrefix("/companion"))
        guard matchesCustom || matchesAppLink else { return (false, nil) }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let rawCode = components?.queryItems?.first(where: { $0.name == "code" })?.value ?? ""
        return (true, isValidInviteCode(rawCode) ? rawCode : nil)
    }

    static func isPartnerStale(updatedAtMs: Int64?, nowMs: Int64) -> Bool {
        guard let updatedAtMs, updatedAtMs > 0 else { return true }
        return (nowMs - updatedAtMs) > Int64(CompanionPolicy.presenceTTLSeconds * 1000)
    }

    static func effectivePartnerState(
        state: String,
        updatedAtMs: Int64?,
        nowMs: Int64,
        sharingEnabled: Bool,
        entitlementStatus: String
    ) -> String {
        if entitlementStatus == "dormant" { return "dormant" }
        if !sharingEnabled { return "offline" }
        if isPartnerStale(updatedAtMs: updatedAtMs, nowMs: nowMs) { return "offline" }
        if CompanionPolicy.validPresenceStates.contains(state) { return state }
        return "offline"
    }

    static func formatElapsed(_ seconds: Int) -> String {
        let safe = max(0, seconds)
        let mins = safe / 60
        let hours = mins / 60
        let rem = mins % 60
        if hours > 0 { return rem == 0 ? "\(hours) 小时" : "\(hours) 小时 \(rem) 分" }
        if mins > 0 { return "\(mins) 分钟" }
        return "刚刚开始"
    }

    static func formatUpdatedAgo(updatedAtMs: Int64, nowMs: Int64) -> String {
        guard updatedAtMs > 0 else { return "尚未同步" }
        let diffSec = max(0, Int((nowMs - updatedAtMs) / 1000))
        if diffSec < 30 { return "刚刚更新" }
        if diffSec < 60 { return "\(diffSec) 秒前更新" }
        let diffMin = diffSec / 60
        if diffMin < 60 { return "\(diffMin) 分钟前更新" }
        let diffHour = diffMin / 60
        if diffHour < 24 { return "\(diffHour) 小时前更新" }
        return "较久未更新"
    }

    static func partnerStateLabel(state: String, elapsedSeconds: Int) -> String {
        switch state {
        case "focusing": return "正在专注 · \(formatElapsed(elapsedSeconds))"
        case "paused": return "暂离案前"
        case "finished": return "本轮已完成"
        case "online": return "在案前准备中"
        case "dormant": return "共修权益已休眠"
        default: return "当前离线"
        }
    }

    static func makeSessionId(nowMs: Int64) -> String {
        let suffix = String(format: "%06d", Int.random(in: 0..<1_000_000))
        return "ios_\(nowMs)_\(suffix)"
    }

    static func localizedErrorMessage(for code: String) -> String {
        switch code {
        case "consent_required": return "请先阅读并同意联网共修隐私说明"
        case "unauthorized": return "登录已过期，请用恢复码重新找回"
        case "invalid_recovery_code": return "恢复码无效或已轮换，请核对后重试"
        case "invalid_code": return "请输入 6 位数字邀请码"
        case "invite_not_found": return "未找到该邀请码，请核对后重试"
        case "invite_used": return "这个邀请码已被使用"
        case "invite_expired": return "邀请码已超过 10 分钟有效期"
        case "invite_revoked": return "对方已撤销该邀请码"
        case "self_invite": return "不能认领自己生成的邀请码"
        case "already_paired": return "你已有同桌，请先退出后再配对"
        case "space_full": return "对方已有同桌了"
        case "blocked": return "双方存在拉黑关系，无法互动或配对"
        case "entitlement_required": return "当前共修权益已休眠，单人专注不受影响"
        case "rate_limited": return "操作太频繁了，稍歇片刻再试"
        case "sharing_disabled": return "已关闭状态共享"
        default: return "操作未完成，请稍后重试"
        }
    }
}
