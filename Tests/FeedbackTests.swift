import Foundation
import XCTest
@testable import NingShen

final class FeedbackTests: XCTestCase {
    @MainActor func testUnchangedDraftRetainsItsRequestIDUntilContentOrConsentChanges() async throws {
        var draft = FeedbackClient.Draft()
        draft.message = "  Test feedback  "
        let original = try XCTUnwrap(draft.payloadForSubmission())
        XCTAssertEqual(original.message, "Test feedback")
        XCTAssertNil(original.appVersion)
        XCTAssertNil(original.diagnostics)
        XCTAssertEqual(draft.payloadForSubmission()?.id, original.id)

        draft.includeDiagnostics = true
        let withDiagnostics = try XCTUnwrap(draft.payloadForSubmission())
        XCTAssertNotEqual(withDiagnostics.id, original.id)
        XCTAssertNotNil(withDiagnostics.diagnostics)
        XCTAssertEqual(draft.payloadForSubmission()?.id, withDiagnostics.id)
        draft.message = "Revised feedback"
        XCTAssertNotEqual(draft.payloadForSubmission()?.id, withDiagnostics.id)
        draft.message = String(repeating: "🙂", count: 501)
        XCTAssertNil(draft.payloadForSubmission())
        draft.message = "  \n  "
        XCTAssertNil(draft.payloadForSubmission())
    }

    @MainActor func testFeedbackRequiresMatchingReceiptAndSuccessfulHTTPStatus() async throws {
        let payload = FeedbackClient.Payload(message: "Test feedback", includeDiagnostics: false)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FeedbackURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        func origin(_ scenario: String) throws -> URL {
            try XCTUnwrap(URL(string: "https://\(scenario).\(payload.id).invalid"))
        }

        let receipt = try await FeedbackClient.send(payload, to: origin("created"), session: session)
        XCTAssertEqual(receipt, payload.id)
        for scenario in ["wrong-id", "error-status", "oversized"] {
            do {
                _ = try await FeedbackClient.send(payload, to: origin(scenario), session: session)
                XCTFail("Accepted an invalid receipt for \(scenario)")
            } catch {
                XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
            }
        }
    }
}

private final class FeedbackURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(".invalid") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, url.path == "/v1/feedback", request.httpMethod == "POST",
              request.value(forHTTPHeaderField: "Content-Type") == "application/json",
              let host = url.host else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let parts = host.split(separator: ".")
        guard parts.count == 3 else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let scenario = parts[0]
        let id = scenario == "wrong-id" ? "different-id" : String(parts[1])
        let status = scenario == "error-status" ? 500 : 201
        let body = scenario == "oversized" ? String(repeating: "x", count: 4097) : "{\"id\":\"\(id)\"}"
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
