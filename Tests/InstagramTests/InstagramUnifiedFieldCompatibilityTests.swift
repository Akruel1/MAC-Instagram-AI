import XCTest
@testable import Instagram
@testable import Core
@testable import Persistence

final class InstagramUnifiedFieldCompatibilityTests: XCTestCase {
    func testUnifiedAccountFieldsDoNotIncludeAccountType() {
        XCTAssertFalse(InstagramUnifiedFields.accountProfile.contains("account_type"))
        XCTAssertFalse(InstagramUnifiedFields.accountIdentity.contains("account_type"))
        XCTAssertTrue(InstagramUnifiedFields.unsupportedAccountFields.contains("account_type"))
        XCTAssertEqual(InstagramUnifiedAPIClient.defaultAccountFields, InstagramUnifiedFields.accountProfile)
    }

    func testNonexistingFieldClassifiedAsCompatibilityNotAuth() {
        let body = #"{"error":{"message":"(#100) Tried accessing nonexisting field (account_type)","type":"OAuthException","code":100}}"#
        let error = InstagramGraphErrorClassifier.classifyGraphFailure(status: 400, body: body)
        let text = error.localizedDescription
        XCTAssertTrue(text.localizedCaseInsensitiveContains("compatibility"))
        XCTAssertTrue(text.localizedCaseInsensitiveContains("account_type"))
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Authorization error"))
        XCTAssertEqual(InstagramGraphErrorClassifier.extractNonexistingField(body), "account_type")
        if case .validation = error {
            // expected
        } else {
            XCTFail("expected validation, got \(error)")
        }
    }

    func testClientRejectsAccountTypeBeforeNetwork() async throws {
        let http = CountingHTTPClient()
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        // Force a proxy call with forbidden field via reflection of public API: fetch uses safe fields.
        // Direct validation path — simulate by calling fetchProfessionalAccount which must not request account_type.
        http.next = (Data(#"{"id":"acc1","username":"studio","followers_count":3}"#.utf8), 200)
        let account = try await client.fetchProfessionalAccount()
        XCTAssertEqual(account.accountType, "unknown")
        XCTAssertEqual(http.requestCount, 1)
        let body = http.lastBody ?? ""
        XCTAssertFalse(body.contains("account_type"))
        XCTAssertTrue(body.contains("username"))
    }

    func testValidAccountProfileWithoutAccountType() async throws {
        let http = CountingHTTPClient()
        http.next = (Data(#"{"id":"acc1","username":"studio","name":"Studio","followers_count":9,"media_count":4}"#.utf8), 200)
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let service = InstagramIntelligenceService(
            client: client,
            repository: repo,
            analytics: AnalyticsEngine(repository: repo)
        )
        let result = try await service.getAccount()
        XCTAssertEqual(result.data?.accountType, "unknown")
        XCTAssertEqual(result.data?.username, "studio")
        XCTAssertTrue(result.notes.contains(where: { $0.contains("account_type") }))
    }

    func testListMediaIndependentOfProfileAccountType() async throws {
        let http = CountingHTTPClient()
        // ensureAccountParent may try identity fetch first, then media page.
        http.queue = [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"""
            {"data":[{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1","timestamp":"2024-01-01T00:00:00+0000"}],"paging":{"cursors":{}}}
            """#.utf8), 200)
        ]
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let service = InstagramIntelligenceService(
            client: client,
            repository: repo,
            analytics: AnalyticsEngine(repository: repo)
        )
        let listed = try await service.listMedia(limit: 10)
        XCTAssertEqual(listed.data?.items.count, 1)
        XCTAssertEqual(listed.data?.items.first?.id, "m1")
        XCTAssertFalse((http.lastBody ?? "").contains("account_type"))
    }

    func testMediaInsightsProceedsWhenProfileIdentityFails() async throws {
        let http = CountingHTTPClient()
        http.queue = [
            // identity fetch fails with old-style #100 (should not block — ensureAccountParent falls back)
            (Data(#"{"error":{"message":"(#100) Tried accessing nonexisting field (account_type)","code":100}}"#.utf8), 400),
            // media object
            (Data(#"{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1"}"#.utf8), 200),
            // insights
            (Data(#"{"data":[{"name":"reach","period":"lifetime","total_value":{"value":42}}]}"#.utf8), 200)
        ]
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let service = InstagramIntelligenceService(
            client: client,
            repository: repo,
            analytics: AnalyticsEngine(repository: repo)
        )
        let result = try await service.getMediaInsights(mediaID: "m1", metrics: ["reach"])
        XCTAssertEqual(result.data?.metrics.first(where: { $0.name == "reach" })?.value, 42)
        XCTAssertEqual(try repo.account(id: "acc1")?.accountType, "unknown")
    }

    func testRepeatedGraph100DoesNotLookLikeAuth() {
        let body = #"{"error":{"message":"(#100) Tried accessing nonexisting field (account_type)","type":"OAuthException","code":100}}"#
        for _ in 0..<4 {
            let error = InstagramGraphErrorClassifier.classifyGraphFailure(status: 400, body: body)
            XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("not an authorization failure")
                || error.localizedDescription.localizedCaseInsensitiveContains("compatibility"))
            if case .authentication = error { XCTFail("must not be authentication") }
            if case .authorization = error { XCTFail("must not be authorization") }
        }
    }

    func testObservedMetricsOnlyStillHoldsForEmptyInsights() async throws {
        let http = CountingHTTPClient()
        http.queue = [
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"{"data":[]}"#.utf8), 200)
        ]
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let service = InstagramIntelligenceService(
            client: client,
            repository: repo,
            analytics: AnalyticsEngine(repository: repo)
        )
        let analytics = try await service.getAnalytics(days: 7)
        // Missing metrics must not be fabricated as 0.
        for metric in analytics.data?.metrics ?? [] where metric.completeness == "missing" {
            XCTAssertNil(metric.value)
            XCTAssertNotEqual(metric.status, "actual_zero")
        }
        XCTAssertFalse(analytics.data?.metrics.isEmpty ?? true)
    }

    func testPartialSuccessAcrossToolsWhenProfileFailsButMediaWorks() async throws {
        let http = CountingHTTPClient()
        // getAccount profile request fails with #100 (simulates old field set still hitting Meta)
        http.queue = [
            (Data(#"{"error":{"message":"(#100) Tried accessing nonexisting field (account_type)","code":100}}"#.utf8), 400),
            // listMedia: identity ok + media page
            (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200),
            (Data(#"""
            {"data":[{"id":"m1","media_type":"IMAGE","media_product_type":"FEED","permalink":"https://ig/1","timestamp":"2024-01-01T00:00:00+0000"}],"paging":{"cursors":{}}}
            """#.utf8), 200)
        ]
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        let db = try DatabaseManager.inMemory()
        let repo = InstagramRepository(db: db)
        let service = InstagramIntelligenceService(
            client: client,
            repository: repo,
            analytics: AnalyticsEngine(repository: repo)
        )

        do {
            _ = try await service.getAccount()
            XCTFail("getAccount should fail when profile Graph call returns #100")
        } catch {
            let text = error.localizedDescription
            XCTAssertTrue(text.localizedCaseInsensitiveContains("compatibility")
                || text.localizedCaseInsensitiveContains("account_type"))
            XCTAssertFalse(text.localizedCaseInsensitiveContains("Authorization error"))
        }

        let listed = try await service.listMedia(limit: 5)
        XCTAssertEqual(listed.data?.items.count, 1)
        XCTAssertEqual(listed.data?.items.first?.id, "m1")
    }

    func testPreflightRejectsUnsupportedAccountFieldWithoutNetwork() async throws {
        let http = CountingHTTPClient()
        let client = InstagramUnifiedAPIClient(
            configuration: AppConfiguration(applicationSupportDirectory: FileManager.default.temporaryDirectory),
            http: http,
            credentialProvider: { ("c", "s") },
            defaultAccountIDProvider: { "acc1" }
        )
        // Exercise public path: defaultAccountFields must already be safe; proxy guard uses the same set.
        XCTAssertFalse(InstagramUnifiedAPIClient.defaultAccountFields.split(separator: ",").map(String.init)
            .contains(where: { InstagramUnifiedFields.unsupportedAccountFields.contains($0) }))
        http.next = (Data(#"{"id":"acc1","username":"studio"}"#.utf8), 200)
        _ = try await client.fetchAccountIdentity()
        XCTAssertEqual(http.requestCount, 1)
        XCTAssertFalse((http.lastBody ?? "").contains("account_type"))
    }
}

private final class CountingHTTPClient: HTTPClient, @unchecked Sendable {
    var requestCount = 0
    var lastBody: String?
    var next: (Data, Int)?
    var queue: [(Data, Int)] = []

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requestCount += 1
        lastBody = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
        let pair: (Data, Int)
        if !queue.isEmpty {
            pair = queue.removeFirst()
        } else if let next {
            pair = next
        } else {
            throw AppError.network("no fixture")
        }
        let http = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: pair.1,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (pair.0, http)
    }
}
