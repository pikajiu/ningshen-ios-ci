import Foundation
import WidgetKit

@MainActor
final class CompanionCoordinator: ObservableObject {
    private let defaults: UserDefaults

    @Published var originText: String
    @Published var consentedVersion: String?
    @Published var userId: String?
    @Published var nickname: String
    @Published var paired: Bool
    @Published var partnerId: String?
    @Published var partnerNickname: String
    @Published var partnerCoat: String
    @Published var partnerTails: Int
    @Published var partnerState: String
    @Published var partnerElapsed: Int
    @Published var partnerUpdatedAtMs: Int64
    @Published var sharingEnabled: Bool
    @Published var interactionMode: CompanionInteractionMode
    @Published var entitlementStatus: String

    @Published var pendingRecoveryCode: String?
    @Published var pendingInviteCode: String?
    @Published var createdInvite: CompanionInviteCreated?
    @Published var invitePreview: CompanionInvitePreview?
    @Published var weeklySummary: CompanionWeeklySummary?
    @Published var statusMessage: String?
    @Published var isBusy = false

    private var activeSessionId: String?
    private var activeSessionStartedAt: Int64 = 0
    private var lastHeartbeatAt: Date = .distantPast
    private var lastInteractionId: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedOrigin = defaults.string(forKey: "companion.origin")
            ?? CompanionClient.configuredOrigin?.absoluteString ?? ""
        self.originText = savedOrigin
        self.consentedVersion = defaults.string(forKey: "companion.consentedVersion")
        self.userId = defaults.string(forKey: "companion.userId")
        self.nickname = defaults.string(forKey: "companion.nickname") ?? ""
        self.paired = defaults.bool(forKey: "companion.paired")
        self.partnerId = defaults.string(forKey: "companion.partnerId")
        self.partnerNickname = defaults.string(forKey: "companion.partnerNickname") ?? ""
        self.partnerCoat = CompanionProtocol.sanitizeCoat(defaults.string(forKey: "companion.partnerCoat") ?? "snow")
        self.partnerTails = CompanionProtocol.sanitizeTails(defaults.integer(forKey: "companion.partnerTails"))
        self.partnerState = defaults.string(forKey: "companion.partnerState") ?? "offline"
        self.partnerElapsed = defaults.integer(forKey: "companion.partnerElapsed")
        self.partnerUpdatedAtMs = Int64(defaults.double(forKey: "companion.partnerUpdatedAtMs"))
        self.sharingEnabled = defaults.object(forKey: "companion.sharingEnabled") as? Bool ?? true
        let modeRaw = defaults.string(forKey: "companion.interactionMode") ?? CompanionInteractionMode.live.rawValue
        self.interactionMode = CompanionInteractionMode(rawValue: modeRaw) ?? .live
        self.entitlementStatus = defaults.string(forKey: "companion.entitlementStatus") ?? "none"
    }

    var isConsented: Bool { consentedVersion == CompanionPolicy.currentVersion }
    var isLoggedIn: Bool { isConsented && !(CompanionKeychain.loadToken() ?? "").isEmpty }

    var effectivePartnerState: String {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return CompanionProtocol.effectivePartnerState(
            state: partnerState,
            updatedAtMs: partnerUpdatedAtMs,
            nowMs: nowMs,
            sharingEnabled: true,
            entitlementStatus: entitlementStatus
        )
    }

    var capsuleText: String {
        guard paired else { return "案前同桌 · 邀熟人共修" }
        let name = partnerNickname.isEmpty ? "同桌" : partnerNickname
        return "\(name) · \(CompanionProtocol.partnerStateLabel(state: effectivePartnerState, elapsedSeconds: partnerElapsed))"
    }

    var widgetSnapshot: CompanionWidgetSnapshot? {
        guard isConsented, paired else { return nil }
        return CompanionWidgetSnapshot(
            paired: paired,
            partnerNickname: partnerNickname,
            partnerState: effectivePartnerState,
            partnerCoat: partnerCoat,
            partnerTails: partnerTails,
            partnerElapsed: partnerElapsed,
            partnerUpdatedAtMs: partnerUpdatedAtMs,
            entitlementStatus: entitlementStatus,
            sharingEnabled: sharingEnabled
        )
    }

    private var allowLocalhost: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    private func makeClient(requiresToken: Bool = true) -> CompanionClient? {
        guard isConsented else { return nil }
        guard CompanionProtocol.isValidOrigin(originText, allowLocalhost: allowLocalhost),
              let origin = URL(string: originText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let token = requiresToken ? CompanionKeychain.loadToken() : nil
        if requiresToken && (token ?? "").isEmpty { return nil }
        return CompanionClient(
            origin: origin,
            consentedPolicyVersion: consentedVersion,
            token: token,
            allowLocalhost: allowLocalhost
        )
    }

    private func persist() {
        defaults.set(originText, forKey: "companion.origin")
        defaults.set(consentedVersion, forKey: "companion.consentedVersion")
        defaults.set(userId, forKey: "companion.userId")
        defaults.set(nickname, forKey: "companion.nickname")
        defaults.set(paired, forKey: "companion.paired")
        defaults.set(partnerId, forKey: "companion.partnerId")
        defaults.set(partnerNickname, forKey: "companion.partnerNickname")
        defaults.set(partnerCoat, forKey: "companion.partnerCoat")
        defaults.set(partnerTails, forKey: "companion.partnerTails")
        defaults.set(partnerState, forKey: "companion.partnerState")
        defaults.set(partnerElapsed, forKey: "companion.partnerElapsed")
        defaults.set(Double(partnerUpdatedAtMs), forKey: "companion.partnerUpdatedAtMs")
        defaults.set(sharingEnabled, forKey: "companion.sharingEnabled")
        defaults.set(interactionMode.rawValue, forKey: "companion.interactionMode")
        defaults.set(entitlementStatus, forKey: "companion.entitlementStatus")
        WidgetCenter.shared.reloadTimelines(ofKind: FocusWidgetSnapshot.kind)
    }

    private func setError(_ error: Error) {
        if let err = error as? CompanionError {
            statusMessage = err.localizedMessage
        } else {
            statusMessage = "操作未完成，请稍后重试"
        }
    }

    func agreeAndCreateGuest(nickname: String, coat: String, tails: Int) async {
        let trimmedOrigin = originText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CompanionProtocol.isValidOrigin(trimmedOrigin, allowLocalhost: allowLocalhost),
              let origin = URL(string: trimmedOrigin) else {
            statusMessage = "请先填写有效的 HTTPS 共修服务地址"
            return
        }
        isBusy = true
        statusMessage = nil
        defer { isBusy = false }
        do {
            let client = CompanionClient(
                origin: origin,
                consentedPolicyVersion: CompanionPolicy.currentVersion,
                token: nil,
                allowLocalhost: allowLocalhost
            )
            let res = try await client.loginGuest(
                nickname: nickname.isEmpty ? "静坐书友" : nickname,
                coat: CompanionProtocol.sanitizeCoat(coat),
                tails: CompanionProtocol.sanitizeTails(tails)
            )
            originText = trimmedOrigin
            consentedVersion = CompanionPolicy.currentVersion
            CompanionKeychain.saveToken(res.token)
            userId = res.user.id
            self.nickname = res.user.nickname
            pendingRecoveryCode = res.recoveryCode
            persist()
            await refresh()
        } catch {
            setError(error)
        }
    }

    func agreeAndRecover(rawCode: String) async {
        let trimmedOrigin = originText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CompanionProtocol.isValidOrigin(trimmedOrigin, allowLocalhost: allowLocalhost),
              let origin = URL(string: trimmedOrigin) else {
            statusMessage = "请先填写有效的 HTTPS 共修服务地址"
            return
        }
        isBusy = true
        statusMessage = nil
        defer { isBusy = false }
        do {
            let client = CompanionClient(
                origin: origin,
                consentedPolicyVersion: CompanionPolicy.currentVersion,
                token: nil,
                allowLocalhost: allowLocalhost
            )
            let res = try await client.recoverGuest(rawCode: rawCode)
            originText = trimmedOrigin
            consentedVersion = CompanionPolicy.currentVersion
            CompanionKeychain.saveToken(res.token)
            userId = res.user.id
            nickname = res.user.nickname
            pendingRecoveryCode = res.recoveryCode
            persist()
            await refresh()
            statusMessage = "已找回账号并生成新恢复码，请妥善保存"
        } catch {
            setError(error)
        }
    }

    func dismissRecoveryCode() {
        pendingRecoveryCode = nil
    }

    func refresh() async {
        guard let client = makeClient() else { return }
        do {
            let me = try await client.getMe()
            userId = me.user.id
            nickname = me.user.nickname
            entitlementStatus = me.entitlement.status
            if let space = me.space, let partner = space.partner {
                paired = true
                partnerId = partner.id
                partnerNickname = partner.nickname
                partnerCoat = CompanionProtocol.sanitizeCoat(partner.foxCoat)
                partnerTails = CompanionProtocol.sanitizeTails(partner.foxTails)
                sharingEnabled = space.sharingEnabled
                interactionMode = CompanionInteractionMode(rawValue: space.interactionMode) ?? .live
                let presence = try await client.getPresence()
                if let p = presence.partner {
                    partnerState = CompanionProtocol.effectivePartnerState(
                        state: p.state,
                        updatedAtMs: p.updatedAt,
                        nowMs: presence.serverTime,
                        sharingEnabled: p.sharingEnabled ?? true,
                        entitlementStatus: presence.entitlementStatus ?? entitlementStatus
                    )
                    partnerElapsed = p.elapsedSeconds ?? 0
                    partnerUpdatedAtMs = p.updatedAt ?? 0
                }
            } else {
                paired = false
                partnerId = nil
                partnerNickname = ""
                partnerState = "offline"
                partnerElapsed = 0
                partnerUpdatedAtMs = 0
            }
            persist()
        } catch {
            if let err = error as? CompanionError, err == .unauthorized {
                statusMessage = err.localizedMessage
            }
        }
    }

    func syncProfile(nickname: String, coat: String, tails: Int) async {
        guard let client = makeClient() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let user = try await client.updateProfile(
                nickname: nickname,
                coat: CompanionProtocol.sanitizeCoat(coat),
                tails: CompanionProtocol.sanitizeTails(tails)
            )
            self.nickname = user.nickname
            persist()
            statusMessage = "已同步昵称与白狐装扮"
        } catch {
            setError(error)
        }
    }

    func createInvite(note: String) async {
        guard let client = makeClient() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            createdInvite = try await client.createInvite(note: note)
            statusMessage = "邀请码已生成，10 分钟内有效"
        } catch {
            setError(error)
        }
    }

    func revokeInvite() async {
        guard let client = makeClient(), let id = createdInvite?.inviteId else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await client.revokeInvite(id: id)
            createdInvite = nil
            statusMessage = "已撤销邀请码"
        } catch {
            setError(error)
        }
    }

    func previewInvite(code: String) async {
        guard let client = makeClient() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            invitePreview = try await client.previewInvite(code: code)
            statusMessage = nil
        } catch {
            invitePreview = nil
            setError(error)
        }
    }

    func claimInvite(code: String) async {
        guard let client = makeClient() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let res = try await client.claimInvite(code: code)
            invitePreview = nil
            createdInvite = nil
            pendingInviteCode = nil
            paired = true
            entitlementStatus = res.entitlement.status
            if let partner = res.space.partner {
                partnerId = partner.id
                partnerNickname = partner.nickname
                partnerCoat = CompanionProtocol.sanitizeCoat(partner.foxCoat)
                partnerTails = CompanionProtocol.sanitizeTails(partner.foxTails)
            }
            sharingEnabled = res.space.sharingEnabled
            interactionMode = CompanionInteractionMode(rawValue: res.space.interactionMode) ?? .live
            persist()
            await refresh()
            statusMessage = "配对成功，一起静坐吧"
        } catch {
            setError(error)
        }
    }

    func sendInteraction(_ type: CompanionInteractionType) async {
        guard let client = makeClient() else { return }
        do {
            let res = try await client.sendInteraction(type)
            if res.suppressed {
                statusMessage = "已送出「\(type.label)」（对方当前静音）"
            } else if res.deferredUntilRoundEnd {
                statusMessage = "已送出「\(type.label)」（对方轮末可见）"
            } else {
                statusMessage = "已向同桌\(type.label)"
            }
        } catch {
            setError(error)
        }
    }

    func updatePreferences(sharingEnabled: Bool? = nil, interactionMode: CompanionInteractionMode? = nil) async {
        guard let client = makeClient() else { return }
        do {
            let space = try await client.updatePreferences(sharingEnabled: sharingEnabled, interactionMode: interactionMode)
            self.sharingEnabled = space.sharingEnabled
            self.interactionMode = CompanionInteractionMode(rawValue: space.interactionMode) ?? .live
            persist()
            await refresh()
        } catch {
            setError(error)
        }
    }

    func leaveSpace() async {
        guard let client = makeClient() else { return }
        do {
            try await client.leaveSpace()
            await refresh()
            statusMessage = "已退出当前同桌空间"
        } catch {
            setError(error)
        }
    }

    func blockPartner() async {
        guard let client = makeClient(), let partnerId else { return }
        do {
            try await client.blockUser(targetUserId: partnerId)
            await refresh()
            statusMessage = "已拉黑该用户并阻断状态与互动"
        } catch {
            setError(error)
        }
    }

    func reportPartner(reason: CompanionReportReason, note: String) async {
        guard let client = makeClient(), let partnerId else { return }
        do {
            try await client.reportAbuse(targetUserId: partnerId, reason: reason, note: note)
            statusMessage = "举报已提交，不会附带任何学习明细"
        } catch {
            setError(error)
        }
    }

    func loadWeeklySummary() async {
        guard let client = makeClient() else { return }
        do {
            weeklySummary = try await client.getWeeklySummary()
        } catch {
            setError(error)
        }
    }

    func deleteAccount() async {
        isBusy = true
        defer { isBusy = false }
        if let client = makeClient() {
            do {
                try await client.deleteAccount()
            } catch {
                setError(error)
                return
            }
        }
        CompanionKeychain.clearToken()
        consentedVersion = nil
        userId = nil
        paired = false
        partnerId = nil
        partnerNickname = ""
        partnerCoat = "snow"
        partnerTails = 1
        partnerState = "offline"
        partnerElapsed = 0
        partnerUpdatedAtMs = 0
        entitlementStatus = "none"
        pendingRecoveryCode = nil
        createdInvite = nil
        invitePreview = nil
        weeklySummary = nil
        persist()
        statusMessage = "同桌账号与联网数据已清除"
    }

    // MARK: - Focus Session Sync Hooks

    func focusStarted() {
        guard isLoggedIn, paired, sharingEnabled, let client = makeClient() else {
            activeSessionId = nil
            return
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let sessionId = CompanionProtocol.makeSessionId(nowMs: nowMs)
        activeSessionId = sessionId
        activeSessionStartedAt = nowMs
        lastHeartbeatAt = Date()
        Task {
            try? await client.updatePresence(state: "focusing", sessionId: sessionId, startedAt: nowMs, elapsedSeconds: 0)
        }
    }

    func focusHeartbeat(elapsedSeconds: Int) {
        guard isLoggedIn, paired, sharingEnabled, let sessionId = activeSessionId,
              Date().timeIntervalSince(lastHeartbeatAt) >= CompanionPolicy.heartbeatIntervalSeconds,
              let client = makeClient() else { return }
        lastHeartbeatAt = Date()
        let startedAt = activeSessionStartedAt
        Task {
            try? await client.updatePresence(
                state: "focusing",
                sessionId: sessionId,
                startedAt: startedAt,
                elapsedSeconds: max(0, elapsedSeconds)
            )
        }
    }

    func focusPaused(elapsedSeconds: Int) {
        guard isLoggedIn, paired, sharingEnabled, let sessionId = activeSessionId,
              let client = makeClient() else { return }
        let startedAt = activeSessionStartedAt
        Task {
            try? await client.updatePresence(
                state: "paused",
                sessionId: sessionId,
                startedAt: startedAt,
                elapsedSeconds: max(0, elapsedSeconds)
            )
        }
    }

    func focusFinished(effectiveMinutes: Int) {
        guard let sessionId = activeSessionId else { return }
        let startedAt = activeSessionStartedAt
        activeSessionId = nil
        activeSessionStartedAt = 0
        guard isLoggedIn, paired, let client = makeClient() else { return }
        let shouldShare = sharingEnabled
        let safeMinutes = max(0, effectiveMinutes)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let tzOffset = TimeZone.current.secondsFromGMT(for: Date()) / 60
        Task {
            if shouldShare {
                try? await client.updatePresence(
                    state: "finished",
                    sessionId: sessionId,
                    startedAt: startedAt,
                    elapsedSeconds: safeMinutes * 60
                )
            }
            if safeMinutes >= 1 {
                _ = try? await client.recordWeeklyRound(
                    sessionId: sessionId,
                    endedAt: nowMs,
                    effectiveMinutes: safeMinutes,
                    tzOffsetMinutes: tzOffset
                )
            }
        }
    }

    func pollLiveInteraction() async -> String? {
        guard isLoggedIn, paired, interactionMode == .live, let client = makeClient() else { return nil }
        guard let res = try? await client.listInteractions(), let newest = res.items.first else { return nil }
        if lastInteractionId == nil {
            lastInteractionId = newest.id
            return nil
        }
        guard newest.id != lastInteractionId else { return nil }
        lastInteractionId = newest.id
        return CompanionInteractionType(rawValue: newest.type)?.notice(from: partnerNickname)
    }
}
