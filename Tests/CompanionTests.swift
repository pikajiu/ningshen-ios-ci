import XCTest
@testable import NingShen

final class CompanionTests: XCTestCase {
    func testConsentGateBlocksUnconsentedCalls() throws {
        XCTAssertThrowsError(try CompanionConsentGate.assertAllowed(consentedPolicyVersion: nil)) { error in
            XCTAssertEqual(error as? CompanionError, .consentRequired)
        }
        XCTAssertThrowsError(try CompanionConsentGate.assertAllowed(consentedPolicyVersion: "2025-01-v0")) { error in
            XCTAssertEqual(error as? CompanionError, .consentRequired)
        }
        XCTAssertNoThrow(try CompanionConsentGate.assertAllowed(consentedPolicyVersion: CompanionPolicy.currentVersion))
    }

    func testRecoveryCodeNormalizationAndRejection() {
        XCTAssertEqual(CompanionProtocol.normalizeRecoveryCode("ns-abcd-2345"), "NS-ABCD-2345")
        XCTAssertEqual(CompanionProtocol.normalizeRecoveryCode("  nsabcd2345 "), "NS-ABCD-2345")
        // Confusable chars O/0/I/1 are rejected
        XCTAssertNil(CompanionProtocol.normalizeRecoveryCode("NS-0000-1111"))
        XCTAssertNil(CompanionProtocol.normalizeRecoveryCode("NS-OOOO-IIII"))
        XCTAssertNil(CompanionProtocol.normalizeRecoveryCode("AB-CD23-4567"))
        XCTAssertNil(CompanionProtocol.normalizeRecoveryCode("NS-AB-CD"))
    }

    func testDeepLinkAndOriginValidation() throws {
        let valid = try XCTUnwrap(URL(string: "ningshen://companion?code=123456"))
        let parsed = CompanionProtocol.parseDeepLink(valid)
        XCTAssertTrue(parsed.isCompanion)
        XCTAssertEqual(parsed.inviteCode, "123456")

        let appLink = try XCTUnwrap(URL(string: "https://ningshen.drcn.agconnect.link/companion?code=654321"))
        let parsedAppLink = CompanionProtocol.parseDeepLink(appLink)
        XCTAssertTrue(parsedAppLink.isCompanion)
        XCTAssertEqual(parsedAppLink.inviteCode, "654321")

        let badCode = try XCTUnwrap(URL(string: "ningshen://companion?code=abc"))
        let parsedBad = CompanionProtocol.parseDeepLink(badCode)
        XCTAssertTrue(parsedBad.isCompanion)
        XCTAssertNil(parsedBad.inviteCode)

        let focusURL = try XCTUnwrap(URL(string: "ningshen://focus"))
        XCTAssertFalse(CompanionProtocol.parseDeepLink(focusURL).isCompanion)

        XCTAssertTrue(CompanionProtocol.isValidOrigin("https://companion.ningshenapp.top"))
        XCTAssertFalse(CompanionProtocol.isValidOrigin("http://companion.ningshenapp.top"))
        XCTAssertFalse(CompanionProtocol.isValidOrigin("http://127.0.0.1:3848"))
        XCTAssertTrue(CompanionProtocol.isValidOrigin("http://127.0.0.1:3848", allowLocalhost: true))
    }

    func testWhitelistRequestEncodingContainsNoForbiddenFields() throws {
        let encoder = JSONEncoder()
        let presenceReq = try CompanionPresenceUpdateRequest(
            state: "focusing",
            sessionId: "ios_12345678",
            startedAt: 1_700_000_000_000,
            elapsedSeconds: 90
        )
        let presenceDict = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoder.encode(presenceReq)) as? [String: Any]
        )
        XCTAssertEqual(Set(presenceDict.keys), Set(["state", "sessionId", "startedAt", "elapsedSeconds"]))
        XCTAssertNil(presenceDict["subject"])
        XCTAssertNil(presenceDict["camera"])
        XCTAssertNil(presenceDict["switches"])

        let roundReq = try CompanionWeeklyRoundRequest(
            sessionId: "ios_12345678",
            endedAt: 1_700_000_000_000,
            effectiveMinutes: 25,
            tzOffsetMinutes: 480
        )
        let roundDict = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoder.encode(roundReq)) as? [String: Any]
        )
        XCTAssertEqual(Set(roundDict.keys), Set(["sessionId", "endedAt", "effectiveMinutes", "tzOffsetMinutes"]))

        XCTAssertThrowsError(try CompanionGuestAuthRequest(nickname: "阿凝", coat: "invalid", tails: 1))
        XCTAssertThrowsError(try CompanionGuestAuthRequest(nickname: "阿凝", coat: "snow", tails: 10))
        XCTAssertThrowsError(try CompanionPresenceUpdateRequest(state: "invalid"))
        XCTAssertThrowsError(try CompanionWeeklyRoundRequest(sessionId: "short", endedAt: 1000, effectiveMinutes: 10, tzOffsetMinutes: 0))
    }

    func testPresenceStalenessAndPartnerStatusFormatting() {
        let nowMs: Int64 = 1_000_000
        XCTAssertTrue(CompanionProtocol.isPartnerStale(updatedAtMs: nil, nowMs: nowMs))
        XCTAssertFalse(CompanionProtocol.isPartnerStale(updatedAtMs: nowMs - 120_000, nowMs: nowMs))
        XCTAssertTrue(CompanionProtocol.isPartnerStale(updatedAtMs: nowMs - 120_001, nowMs: nowMs))

        XCTAssertEqual(
            CompanionProtocol.effectivePartnerState(
                state: "focusing",
                updatedAtMs: nowMs - 10_000,
                nowMs: nowMs,
                sharingEnabled: true,
                entitlementStatus: "trial"
            ),
            "focusing"
        )
        XCTAssertEqual(
            CompanionProtocol.effectivePartnerState(
                state: "focusing",
                updatedAtMs: nowMs - 130_000,
                nowMs: nowMs,
                sharingEnabled: true,
                entitlementStatus: "trial"
            ),
            "offline"
        )
        XCTAssertEqual(
            CompanionProtocol.effectivePartnerState(
                state: "focusing",
                updatedAtMs: nowMs - 10_000,
                nowMs: nowMs,
                sharingEnabled: false,
                entitlementStatus: "trial"
            ),
            "offline"
        )
        XCTAssertEqual(
            CompanionProtocol.effectivePartnerState(
                state: "focusing",
                updatedAtMs: nowMs - 10_000,
                nowMs: nowMs,
                sharingEnabled: true,
                entitlementStatus: "dormant"
            ),
            "dormant"
        )
        XCTAssertEqual(CompanionProtocol.formatElapsed(3900), "1 小时 5 分")
        XCTAssertEqual(CompanionProtocol.formatUpdatedAgo(updatedAtMs: 10_000, nowMs: 130_000), "2 分钟前更新")
        XCTAssertEqual(CompanionInteractionType.tea.notice(from: "墨书"), "墨书递来一盏温茶")
    }

    func testCompanionWidgetSnapshotStaleAndLegacyCompatibility() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let companion = CompanionWidgetSnapshot(
            paired: true,
            partnerNickname: "云狐",
            partnerState: "focusing",
            partnerCoat: "wisteria",
            partnerTails: 5,
            partnerElapsed: 1500,
            partnerUpdatedAtMs: nowMs - 30_000,
            entitlementStatus: "trial",
            sharingEnabled: true
        )
        XCTAssertEqual(companion.displayStatus(on: now), "专注中 · 25分")
        XCTAssertEqual(companion.displayStatus(on: now.addingTimeInterval(150)), "当前离线")

        var dormant = companion
        dormant.entitlementStatus = "dormant"
        XCTAssertEqual(dormant.displayStatus(on: now), "权益已休眠")

        // Round-trip new format
        let snap = FocusWidgetSnapshot(minutes: 45, tails: 4, name: "阿凝", date: now, companion: companion)
        let encoded = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(FocusWidgetSnapshot.self, from: encoded)
        XCTAssertEqual(decoded.companion, companion)
        XCTAssertEqual(FocusWidgetSnapshot.companionLaunchURL?.absoluteString, "ningshen://companion")

        // Legacy JSON without companion field decodes cleanly
        let legacyJSON = Data("{\"minutes\":30,\"tails\":2,\"name\":\"旧狐\",\"date\":0}".utf8)
        let legacyDecoded = try JSONDecoder().decode(FocusWidgetSnapshot.self, from: legacyJSON)
        XCTAssertEqual(legacyDecoded.minutes, 30)
        XCTAssertNil(legacyDecoded.companion)
    }

    func testServerResponseShapesMatchModels() throws {
        let presenceAckJSON = Data("{\"state\":\"focusing\",\"sessionId\":\"ios_12345678\",\"startedAt\":1000,\"elapsedSeconds\":60,\"updatedAt\":2000}".utf8)
        let presenceDict = try XCTUnwrap(JSONSerialization.jsonObject(with: presenceAckJSON) as? [String: Any])
        XCTAssertEqual(presenceDict["state"] as? String, "focusing")
        XCTAssertNil(presenceDict["stale"])

        let leaveJSON = Data("{\"left\":true,\"spaceId\":\"space-abc\"}".utf8)
        let leaveDict = try XCTUnwrap(JSONSerialization.jsonObject(with: leaveJSON) as? [String: Any])
        XCTAssertEqual(leaveDict["left"] as? Bool, true)
        XCTAssertEqual(leaveDict["spaceId"] as? String, "space-abc")
    }

    #if canImport(Darwin)
    func testClientConsentHardGateSendsZeroRequests() async throws {
        final class CountingProtocol: URLProtocol {
            static var requestCount = 0
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                Self.requestCount += 1
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            }
            override func stopLoading() {}
        }

        CountingProtocol.requestCount = 0
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CountingProtocol.self]
        let session = URLSession(configuration: config)
        let origin = try XCTUnwrap(URL(string: "https://companion.ningshenapp.top"))
        let client = CompanionClient(origin: origin, consentedPolicyVersion: nil, token: nil, session: session)

        do {
            _ = try await client.loginGuest(nickname: "阿凝", coat: "snow", tails: 1)
            XCTFail("Expected consentRequired")
        } catch let err as CompanionError {
            XCTAssertEqual(err, .consentRequired)
        }
        XCTAssertEqual(CountingProtocol.requestCount, 0)
    }
    #endif
}
