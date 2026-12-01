import Foundation
import Core
import Persistence

/// Read-only Instagram intelligence for Claude tools (Unified Login via Worker proxy).
public actor InstagramIntelligenceService {
    public static let maxDays = 90
    public static let maxPageSize = 25
    public static let maxPagesForRanking = 4
    public static let maxInsightsBatch = 25
    public static let metaDelayNote =
        "Meta Insights may lag up to 48 hours. Empty datasets mean unavailable/missing — never treat as zero."

    private let client: InstagramUnifiedAPIClient
    private let repository: InstagramRepository
    private let analytics: AnalyticsEngine
    private let provenance = "instagram.unified.graph.facebook"

    public init(
        client: InstagramUnifiedAPIClient,
        repository: InstagramRepository,
        analytics: AnalyticsEngine
    ) {
        self.client = client
        self.repository = repository
        self.analytics = analytics
    }

    // MARK: - Account

    public func getAccount() async throws -> InstagramToolEnvelope<InstagramAccountToolData> {
        let me = try await client.fetchProfessionalAccount()
        let account = InstagramAccountRecord(
            id: me.id,
            username: me.username,
            accountType: me.accountType ?? InstagramUnifiedFields.unknownAccountType
        )
        try repository.upsertAccount(account)
        var notes: [String] = []
        if me.accountType == nil || me.accountType == InstagramUnifiedFields.unknownAccountType {
            notes.append(
                "account_type is not available on Instagram Unified Login IG User objects; reported as 'unknown' (not invented as business)."
            )
        }
        let data = InstagramAccountToolData(
            accountId: me.id,
            username: me.username,
            accountType: me.accountType ?? InstagramUnifiedFields.unknownAccountType,
            name: me.name,
            biography: CaptionSanitizer.sanitizeForModel(me.biography, maxLength: 400),
            website: me.website,
            followersCount: me.followersCount,
            followsCount: me.followsCount,
            mediaCount: me.mediaCount,
            boundAccountOnly: true
        )
        return envelope(tool: "get_instagram_account", completeness: "complete", data: data, notes: notes)
    }

    public func getAnalytics(days: Int) async throws -> InstagramToolEnvelope<InstagramAnalyticsToolData> {
        let window = try clampDays(days)
        let end = Date()
        let start = Calendar.current.date(byAdding: .day, value: -window, to: end) ?? end
        let account = try await ensureAccountParent()
        let requested = ["reach", "views", "likes", "comments", "saves", "shares"]
        let insights = try await client.fetchAccountInsights(
            accountID: account.id,
            metrics: requested,
            period: "day",
            since: start,
            until: end
        )
        _ = try analytics.persistInsights(
            account: account,
            media: nil,
            insights: insights,
            provenance: provenance
        )
        let facts = requested.map { name -> ObservedMetricFact in
            if let hit = insights.first(where: { $0.name == name }) {
                let value = hit.resolvedValue
                let completeness: MetricCompleteness
                if hit.values.isEmpty && hit.totalValue == nil {
                    completeness = .missing
                } else if value == nil {
                    completeness = .unavailable
                } else {
                    completeness = .complete
                }
                return ObservedMetricFact(name: name, value: value, period: hit.period, completeness: completeness)
            }
            return ObservedMetricFact(name: name, value: nil, period: "day", completeness: .missing)
        }
        let missing = facts.filter { $0.completeness != "complete" }.map(\.name)
        let data = InstagramAnalyticsToolData(
            accountId: account.id,
            periodStart: start,
            periodEnd: end,
            days: window,
            metrics: facts,
            missingMetrics: missing,
            metaDelayNote: Self.metaDelayNote
        )
        let completeness = missing.isEmpty ? "complete" : (missing.count == requested.count ? "missing" : "partial")
        return envelope(tool: "get_instagram_analytics", completeness: completeness, data: data, notes: [Self.metaDelayNote])
    }

    public func comparePeriods(metric: String, days: Int) async throws -> InstagramToolEnvelope<InstagramComparePeriodsToolData> {
        let window = try clampDays(days)
        let metricName = metric.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !metricName.isEmpty else { throw AppError.validation("metric is required") }
        let end = Date()
        let mid = Calendar.current.date(byAdding: .day, value: -window, to: end) ?? end
        let start = Calendar.current.date(byAdding: .day, value: -window * 2, to: end) ?? end
        let account = try await ensureAccountParent()

        let currentInsights = try await client.fetchAccountInsights(
            accountID: account.id, metrics: [metricName], period: "day", since: mid, until: end
        )
        let previousInsights = try await client.fetchAccountInsights(
            accountID: account.id, metrics: [metricName], period: "day", since: start, until: mid
        )
        _ = try analytics.persistInsights(account: account, media: nil, insights: currentInsights, provenance: provenance)
        _ = try analytics.persistInsights(account: account, media: nil, insights: previousInsights, provenance: provenance)

        let current = fact(from: currentInsights.first, name: metricName, period: "day")
        let previous = fact(from: previousInsights.first, name: metricName, period: "day")
        let delta: Double?
        if let c = current.value, let p = previous.value { delta = c - p } else { delta = nil }
        var notes = [Self.metaDelayNote]
        if delta == nil {
            notes.append("Delta unavailable because one or both periods lack a complete observed value.")
        }
        let data = InstagramComparePeriodsToolData(
            accountId: account.id,
            metricName: metricName,
            current: current,
            previous: previous,
            delta: delta,
            notes: notes
        )
        return envelope(tool: "compare_instagram_periods", completeness: delta == nil ? "partial" : "complete", data: data, notes: notes)
    }

    public func getAudienceInsights() async throws -> InstagramToolEnvelope<InstagramAudienceToolData> {
        let account = try await ensureAccountParent()
        let (rows, rawNotes) = try await client.fetchAudienceInsights(accountID: account.id)
        let facts: [ObservedMetricFact]
        if rows.isEmpty {
            facts = InstagramAudienceInsightsCatalog.attemptedMetrics.map {
                ObservedMetricFact(name: $0, value: nil, period: "lifetime", completeness: .unavailable)
            }
        } else {
            facts = rows.map { fact(from: $0, name: $0.name, period: $0.period) }
        }
        let available = facts.contains { $0.completeness == "complete" }
        let data = InstagramAudienceToolData(
            accountId: account.id,
            metrics: facts,
            rawNotes: rawNotes,
            available: available
        )
        var notes = rawNotes
        notes.append("Audience demographics require Insights permission and sufficient follower data. Empty ≠ zero.")
        return envelope(
            tool: "get_instagram_audience_insights",
            completeness: available ? "partial" : "unavailable",
            data: data,
            notes: notes
        )
    }

    // MARK: - Media

    public func listMedia(limit: Int = 25, after: String? = nil) async throws -> InstagramToolEnvelope<InstagramMediaListToolData> {
        // Independent of optional profile metadata (e.g. account_type).
        let account = try await ensureAccountParent()
        let page = try await client.fetchMediaPage(accountID: account.id, limit: min(max(limit, 1), Self.maxPageSize), after: after)
        for item in page.data {
            try repository.upsertMedia(mediaRecord(from: item, accountId: account.id))
        }
        let items = page.data.map { mediaToolItem(from: $0) }
        let data = InstagramMediaListToolData(
            accountId: account.id,
            items: items,
            nextCursor: page.nextCursor,
            hasMore: page.hasMore,
            limit: min(max(limit, 1), Self.maxPageSize)
        )
        return envelope(tool: "list_instagram_media", completeness: "complete", data: data)
    }

    public func getMedia(mediaID: String) async throws -> InstagramToolEnvelope<InstagramMediaToolItem> {
        let account = try await ensureAccountParent()
        let item = try await client.fetchMediaItem(mediaID: mediaID)
        try repository.upsertMedia(mediaRecord(from: item, accountId: account.id))
        return envelope(tool: "get_instagram_media", completeness: "complete", data: mediaToolItem(from: item))
    }

    public func getMediaInsights(
        mediaID: String,
        metrics: [String]? = nil
    ) async throws -> InstagramToolEnvelope<InstagramMediaInsightsToolData> {
        let account = try await ensureAccountParent()
        let item = try await client.fetchMediaItem(mediaID: mediaID)
        let media = mediaRecord(from: item, accountId: account.id)
        try repository.upsertMedia(media)

        let outcome = await loadMediaInsights(
            account: account,
            item: item,
            media: media,
            requestedMetrics: metrics,
            suppressedSignature: nil
        )
        let completeness: String
        if outcome.data.failureKind != nil, outcome.data.metrics.allSatisfy({ $0.completeness != "complete" }) {
            completeness = "missing"
        } else {
            let completeCount = outcome.data.metrics.filter { $0.completeness == "complete" }.count
            let supportedCount = outcome.data.metrics.filter { $0.status != "unsupported" }.count
            completeness = completeCount == 0
                ? "missing"
                : (completeCount >= supportedCount ? "complete" : "partial")
        }
        return envelope(
            tool: "get_instagram_media_insights",
            completeness: completeness,
            data: outcome.data,
            notes: outcome.data.notes,
            error: outcome.data.failureKind == nil ? nil : outcome.data.notes.last
        )
    }

    public func rankMedia(
        metric: String,
        limit: Int = 25,
        mediaProductFilter: String? = nil
    ) async throws -> InstagramToolEnvelope<InstagramRankToolData> {
        let metricName = (metric == "saves" ? "saved" : metric)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !metricName.isEmpty else { throw AppError.validation("metric is required") }

        let account = try await ensureAccountParent()

        var collected: [InstagramMediaDTO] = []
        var cursor: String? = nil
        var incomplete = false
        for _ in 0..<Self.maxPagesForRanking {
            let page = try await client.fetchMediaPage(accountID: account.id, limit: Self.maxPageSize, after: cursor)
            for item in page.data {
                try repository.upsertMedia(mediaRecord(from: item, accountId: account.id))
            }
            collected.append(contentsOf: page.data)
            if !page.hasMore { break }
            cursor = page.nextCursor
            if cursor == nil { incomplete = true; break }
        }
        if collected.count >= Self.maxPagesForRanking * Self.maxPageSize {
            incomplete = true
        }

        let filter = mediaProductFilter?.uppercased()
        let candidates = collected.filter { item in
            guard let filter, !filter.isEmpty else { return true }
            let product = InstagramMediaInsightsCatalog.productType(
                mediaType: item.mediaType,
                mediaProductType: item.mediaProductType
            )
            return product.rawValue == filter || item.mediaType.uppercased() == filter
        }

        var ranked: [InstagramMediaRankItem] = []
        var excluded: [String] = []
        var failureReasons: [String: Int] = [:]
        var successful = 0
        var failed = 0
        var suppressed = false
        var lastFailureSignature: String?
        var stopRepeated = false
        var notes: [String] = [
            Self.metaDelayNote,
            "Ranking uses Media Insights only — never Account Reach for per-post ranking."
        ]

        let batch = Array(candidates.prefix(Self.maxInsightsBatch))
        for item in batch {
            let product = InstagramMediaInsightsCatalog.productType(
                mediaType: item.mediaType,
                mediaProductType: item.mediaProductType
            )
            let filtered = InstagramMediaInsightsCatalog.filterRequested([metricName], for: product)
            guard filtered.supported.first != nil else {
                excluded.append(item.id)
                failed += 1
                failureReasons["unsupported_metric", default: 0] += 1
                continue
            }
            if stopRepeated {
                excluded.append(item.id)
                failed += 1
                failureReasons["suppressed_repeated_invalid_parameter", default: 0] += 1
                suppressed = true
                continue
            }

            let media = mediaRecord(from: item, accountId: account.id)
            let outcome = await loadMediaInsights(
                account: account,
                item: item,
                media: media,
                requestedMetrics: [metricName],
                suppressedSignature: lastFailureSignature
            )
            if outcome.suppressed {
                stopRepeated = true
                suppressed = true
                excluded.append(item.id)
                failed += 1
                failureReasons["suppressed_repeated_invalid_parameter", default: 0] += 1
                continue
            }
            if let kind = outcome.data.failureKind {
                excluded.append(item.id)
                failed += 1
                failureReasons[kind, default: 0] += 1
                if let sig = outcome.data.querySignature {
                    if sig == lastFailureSignature {
                        stopRepeated = true
                        suppressed = true
                        notes.append(
                            "Stopped repeating identical Media Insights failure (\(kind)) after matching query signature."
                        )
                    }
                    lastFailureSignature = sig
                }
                continue
            }
            guard let value = outcome.data.metrics.first(where: {
                $0.name == metricName || ($0.name == "saved" && metricName == "saved")
            })?.value else {
                excluded.append(item.id)
                failed += 1
                failureReasons["missing_metric_value", default: 0] += 1
                continue
            }
            successful += 1
            ranked.append(
                InstagramMediaRankItem(
                    mediaId: item.id,
                    permalink: item.permalink,
                    mediaType: item.mediaType,
                    productClass: product.rawValue,
                    captionPreview: CaptionSanitizer.sanitizeForModel(item.caption, maxLength: 160),
                    metricName: metricName,
                    metricValue: value,
                    completeness: "complete"
                )
            )
        }

        if suppressed {
            notes.append("Repeated identical Graph failures were suppressed to avoid 10× duplicate errors.")
        }

        ranked.sort { $0.metricValue > $1.metricValue }
        let top = Array(ranked.prefix(max(1, min(limit, 25))))
        let examined = batch.count
        let coverage = examined == 0 ? 0.0 : (Double(successful) / Double(examined) * 100.0)
        let data = InstagramRankToolData(
            accountId: account.id,
            metricName: metricName,
            ranked: top,
            excludedWithoutMetric: excluded,
            sampledMediaCount: candidates.count,
            incompleteSample: incomplete || candidates.count > Self.maxInsightsBatch,
            successfulInsights: successful,
            failedInsights: failed,
            coveragePercent: coverage,
            failureReasons: failureReasons,
            suppressedRepeatedFailures: suppressed,
            notes: notes
        )
        let completeness = top.isEmpty ? "missing" : (failed == 0 && !incomplete ? "complete" : "partial")
        return envelope(tool: "rank_instagram_media", completeness: completeness, data: data, notes: notes)
    }

    public func compareMedia(
        mediaIDs: [String],
        metrics: [String]? = nil
    ) async throws -> InstagramToolEnvelope<InstagramMediaInsightsBatchSummary> {
        var seen = Set<String>()
        let unique = mediaIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { throw AppError.validation("media_ids required") }
        guard unique.count <= 10 else { throw AppError.validation("compare at most 10 media ids") }

        let account = try await ensureAccountParent()
        var rows: [InstagramMediaInsightsToolData] = []
        var failureReasons: [String: Int] = [:]
        var missingMetrics = Set<String>()
        var successful = 0
        var failed = 0
        var suppressed = false
        var lastFailureSignature: String?
        var stopRepeated = false
        var notes: [String] = [Self.metaDelayNote]

        for id in unique {
            if stopRepeated {
                failed += 1
                failureReasons["suppressed_repeated_invalid_parameter", default: 0] += 1
                rows.append(
                    InstagramMediaInsightsToolData(
                        accountId: account.id,
                        mediaId: id,
                        mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(id),
                        mediaType: "UNKNOWN",
                        mediaProductType: nil,
                        productClass: "UNKNOWN",
                        permalink: nil,
                        captionPreview: nil,
                        metrics: [],
                        unsupportedMetrics: [],
                        notes: ["Skipped: identical Media Insights failure already observed in this batch."],
                        querySignature: lastFailureSignature,
                        failureKind: InstagramGraphFailureKind.invalidParameter.rawValue,
                        diagnostics: nil
                    )
                )
                suppressed = true
                continue
            }

            do {
                let item = try await client.fetchMediaItem(mediaID: id)
                let media = mediaRecord(from: item, accountId: account.id)
                try repository.upsertMedia(media)
                let outcome = await loadMediaInsights(
                    account: account,
                    item: item,
                    media: media,
                    requestedMetrics: metrics,
                    suppressedSignature: lastFailureSignature
                )
                rows.append(outcome.data)
                if outcome.suppressed {
                    stopRepeated = true
                    suppressed = true
                    failed += 1
                    failureReasons["suppressed_repeated_invalid_parameter", default: 0] += 1
                    continue
                }
                if let kind = outcome.data.failureKind {
                    failed += 1
                    failureReasons[kind, default: 0] += 1
                    if let sig = outcome.data.querySignature {
                        lastFailureSignature = sig
                    }
                    if kind == InstagramGraphFailureKind.invalidParameter.rawValue
                        || kind == InstagramGraphFailureKind.unsupportedMetric.rawValue {
                        stopRepeated = true
                        suppressed = true
                        notes.append(
                            "Batch fail-fast: Media Insights \(kind) — remaining media skipped with the same reason."
                        )
                    }
                } else if outcome.data.metrics.contains(where: { $0.completeness == "complete" }) {
                    successful += 1
                    for metric in outcome.data.metrics where metric.completeness != "complete" && metric.status != "unsupported" {
                        missingMetrics.insert(metric.name)
                    }
                } else {
                    // Empty Meta dataset is not a fabricated zero and not a successful observation.
                    failed += 1
                    failureReasons[InstagramGraphFailureKind.unavailableInsights.rawValue, default: 0] += 1
                    if var last = rows.popLast() {
                        last.failureKind = InstagramGraphFailureKind.unavailableInsights.rawValue
                        last.notes.append("Empty insights dataset — counted as unavailable, not success.")
                        rows.append(last)
                    }
                }
            } catch {
                failed += 1
                let kind = InstagramGraphFailureKind.networkError.rawValue
                failureReasons[kind, default: 0] += 1
                rows.append(
                    InstagramMediaInsightsToolData(
                        accountId: account.id,
                        mediaId: id,
                        mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(id),
                        mediaType: "UNKNOWN",
                        mediaProductType: nil,
                        productClass: "UNKNOWN",
                        permalink: nil,
                        captionPreview: nil,
                        metrics: [],
                        unsupportedMetrics: [],
                        notes: [error.localizedDescription],
                        querySignature: nil,
                        failureKind: kind,
                        diagnostics: nil
                    )
                )
            }
        }

        if suppressed {
            notes.append("Repeated identical Graph failures were suppressed — Claude receives one summary, not N duplicate JSON errors.")
        }

        let coverage = unique.isEmpty ? 0.0 : (Double(successful) / Double(unique.count) * 100.0)
        let summary = InstagramMediaInsightsBatchSummary(
            accountId: account.id,
            totalMediaExamined: unique.count,
            successfulMedia: successful,
            failedMedia: failed,
            coveragePercent: coverage,
            missingMetrics: Array(missingMetrics).sorted(),
            failureReasons: failureReasons,
            suppressedRepeatedFailures: suppressed,
            items: rows,
            notes: notes
        )
        let completeness = successful == 0 ? "missing" : (failed == 0 ? "complete" : "partial")
        return envelope(
            tool: "compare_instagram_media",
            completeness: completeness,
            data: summary,
            notes: notes,
            error: successful == 0 ? (failureReasons.keys.sorted().first) : nil
        )
    }

    // MARK: - Helpers

    private struct MediaInsightsLoadOutcome: Sendable {
        var data: InstagramMediaInsightsToolData
        var suppressed: Bool
    }

    /// Typed Media Insights fetch with product-aware plans, partial keep, and repeated-failure guard.
    private func loadMediaInsights(
        account: InstagramAccountRecord,
        item: InstagramMediaDTO,
        media: InstagramMediaRecord,
        requestedMetrics: [String]?,
        suppressedSignature: String?
    ) async -> MediaInsightsLoadOutcome {
        let product = InstagramMediaInsightsCatalog.productType(
            mediaType: item.mediaType,
            mediaProductType: item.mediaProductType
        )
        let requested = requestedMetrics?.isEmpty == false
            ? requestedMetrics!
            : InstagramMediaInsightsCatalog.supportedMetrics(for: product)
        let filtered = InstagramMediaInsightsCatalog.filterRequested(requested, for: product)
        let plans = InstagramInsightsQueryBuilder.mediaAttemptPlans(
            product: product,
            requestedMetrics: requested
        )

        var notes: [String] = [Self.metaDelayNote]
        if item.mediaType.uppercased() == "CAROUSEL_ALBUM" {
            notes.append("Carousel child media do not expose Insights; metrics refer to the parent album object when available.")
        }
        if product == .story {
            notes.append("Story insights are typically available for ~24 hours only.")
        }
        notes.append("Media Insights query omits period (Meta auto-lifetime) and never sends metric_type=total_value.")

        if filtered.supported.isEmpty {
            notes.append("No supported metrics for product \(product.rawValue).")
            let data = InstagramMediaInsightsToolData(
                accountId: account.id,
                mediaId: item.id,
                mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(item.id),
                mediaType: item.mediaType,
                mediaProductType: item.mediaProductType,
                productClass: product.rawValue,
                permalink: item.permalink,
                captionPreview: CaptionSanitizer.sanitizeForModel(item.caption),
                metrics: filtered.unsupported.map { ObservedMetricFact.unsupported($0, period: "lifetime") },
                unsupportedMetrics: filtered.unsupported,
                notes: notes,
                querySignature: nil,
                failureKind: InstagramGraphFailureKind.unsupportedMetric.rawValue,
                diagnostics: nil
            )
            return MediaInsightsLoadOutcome(data: data, suppressed: false)
        }

        if let suppressedSignature,
           plans.contains(where: { $0.signature == suppressedSignature }) {
            notes.append("Suppressed repeated Media Insights request with identical failing signature.")
            let data = InstagramMediaInsightsToolData(
                accountId: account.id,
                mediaId: item.id,
                mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(item.id),
                mediaType: item.mediaType,
                mediaProductType: item.mediaProductType,
                productClass: product.rawValue,
                permalink: item.permalink,
                captionPreview: CaptionSanitizer.sanitizeForModel(item.caption),
                metrics: [],
                unsupportedMetrics: filtered.unsupported,
                notes: notes,
                querySignature: suppressedSignature,
                failureKind: InstagramGraphFailureKind.invalidParameter.rawValue,
                diagnostics: nil
            )
            return MediaInsightsLoadOutcome(data: data, suppressed: true)
        }

        var lastError: Error?
        var lastDiagnostics: InstagramGraphDiagnostics?
        var lastSignature: String?
        var insights: [InsightMetricDTO] = []
        var usedPlan: InstagramInsightsQueryPlan?

        for plan in plans {
            do {
                insights = try await client.fetchMediaInsights(mediaID: item.id, plan: plan)
                usedPlan = plan
                lastError = nil
                if plan.metrics.count < filtered.supported.count {
                    notes.append(
                        "Partial metric set used after broader Media Insights plan failed (\(plan.metrics.joined(separator: ",")))."
                    )
                }
                break
            } catch {
                lastError = error
                lastSignature = plan.signature
                let kind = InstagramGraphErrorClassifier.failureKind(
                    status: 400,
                    message: error.localizedDescription,
                    surface: .mediaInsights
                )
                lastDiagnostics = InstagramGraphDiagnostics(
                    kind: kind,
                    httpStatus: 400,
                    metaCode: 100,
                    metaSubcode: nil,
                    message: String(error.localizedDescription.prefix(220)),
                    fbtraceId: nil,
                    endpoint: "GET /\(InstagramGraphDiagnostics.maskMediaID(item.id))/insights",
                    mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(item.id),
                    mediaType: item.mediaType,
                    mediaProductType: item.mediaProductType,
                    requestedMetrics: plan.metrics,
                    queryParameters: plan.queryItems(),
                    querySignature: plan.signature
                )
                // Only climb the fallback ladder for query-shape / metric compatibility failures.
                if kind == .invalidParameter || kind == .unsupportedMetric {
                    notes.append(
                        "Plan \(plan.signature) failed (\(kind.rawValue)); trying narrower compatible metric set."
                    )
                    continue
                }
                break
            }
        }

        if let error = lastError, usedPlan == nil {
            notes.append(error.localizedDescription)
            if lastDiagnostics?.metaSubcode == 2108006 || lastDiagnostics?.kind == .expiredMedia {
                notes.append(ObservedMetricDisplay.metaPreConversionExplanation)
            }
            if let coverageHint = ObservedMetricDisplay.explainFailureKind(lastDiagnostics?.kind.rawValue) {
                if !notes.contains(coverageHint) {
                    notes.append(coverageHint)
                }
            }
            let data = InstagramMediaInsightsToolData(
                accountId: account.id,
                mediaId: item.id,
                mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(item.id),
                mediaType: item.mediaType,
                mediaProductType: item.mediaProductType,
                productClass: product.rawValue,
                permalink: item.permalink,
                captionPreview: CaptionSanitizer.sanitizeForModel(item.caption),
                metrics: filtered.unsupported.map { ObservedMetricFact.unsupported($0, period: "lifetime") },
                unsupportedMetrics: filtered.unsupported,
                notes: notes,
                querySignature: lastSignature,
                failureKind: lastDiagnostics?.kind.rawValue ?? InstagramGraphFailureKind.invalidParameter.rawValue,
                diagnostics: lastDiagnostics
            )
            return MediaInsightsLoadOutcome(data: data, suppressed: false)
        }

        if !insights.isEmpty {
            _ = try? analytics.persistInsights(
                account: account,
                media: media,
                insights: insights,
                provenance: provenance
            )
        } else {
            notes.append("Meta returned an empty insights dataset (unavailable/missing — not zero).")
        }

        let observedNames = Set(insights.map(\.name))
        let requestedNames = usedPlan?.metrics ?? filtered.supported
        var facts = requestedNames.map { name -> ObservedMetricFact in
            if let hit = insights.first(where: { $0.name == name }) {
                return fact(from: hit, name: name, period: hit.period.isEmpty ? "lifetime" : hit.period)
            }
            // Empty response for a requested metric → missing, never fabricate 0.
            return ObservedMetricFact(name: name, value: nil, period: "lifetime", completeness: .missing)
        }
        for name in filtered.supported where !observedNames.contains(name) && !requestedNames.contains(name) {
            facts.append(ObservedMetricFact(name: name, value: nil, period: "lifetime", completeness: .missing))
        }
        for unsupported in filtered.unsupported {
            facts.append(ObservedMetricFact.unsupported(unsupported, period: "lifetime"))
        }

        let data = InstagramMediaInsightsToolData(
            accountId: account.id,
            mediaId: item.id,
            mediaIdMasked: InstagramGraphDiagnostics.maskMediaID(item.id),
            mediaType: item.mediaType,
            mediaProductType: item.mediaProductType,
            productClass: product.rawValue,
            permalink: item.permalink,
            captionPreview: CaptionSanitizer.sanitizeForModel(item.caption),
            metrics: facts,
            unsupportedMetrics: filtered.unsupported,
            notes: notes,
            querySignature: usedPlan?.signature,
            failureKind: nil,
            diagnostics: nil
        )
        return MediaInsightsLoadOutcome(data: data, suppressed: false)
    }

    /// Ensures FK parent exists without depending on optional Unified profile fields.
    /// Uses local cache when possible; otherwise a minimal `id,username` Graph fetch.
    /// Optional profile metadata failures must not block media/insights tools.
    private func ensureAccountParent() async throws -> InstagramAccountRecord {
        let boundID = try await client.resolveBoundAccountID()
        if let existing = try repository.account(id: boundID) {
            return existing
        }
        if let identity = try? await client.fetchAccountIdentity(accountID: boundID) {
            let record = InstagramAccountRecord(
                id: identity.id,
                username: identity.username.isEmpty ? boundID : identity.username,
                accountType: InstagramUnifiedFields.unknownAccountType
            )
            try repository.upsertAccount(record)
            return record
        }
        // Local placeholder — Worker still enforces media ownership for media paths.
        let placeholder = InstagramAccountRecord(
            id: boundID,
            username: boundID,
            accountType: InstagramUnifiedFields.unknownAccountType
        )
        try repository.upsertAccount(placeholder)
        return placeholder
    }

    private func clampDays(_ days: Int) throws -> Int {
        guard (1...Self.maxDays).contains(days) else {
            throw AppError.validation("days must be 1...\(Self.maxDays)")
        }
        return days
    }

    private func fact(from insight: InsightMetricDTO?, name: String, period: String) -> ObservedMetricFact {
        guard let insight else {
            return ObservedMetricFact(name: name, value: nil, period: period, completeness: .missing)
        }
        let value = insight.resolvedValue
        let completeness: MetricCompleteness
        if insight.values.isEmpty && insight.totalValue == nil {
            completeness = .missing
        } else if value == nil {
            completeness = .unavailable
        } else {
            completeness = .complete
        }
        return ObservedMetricFact(name: name, value: value, period: insight.period.isEmpty ? period : insight.period, completeness: completeness)
    }

    private func mediaRecord(from item: InstagramMediaDTO, accountId: String) -> InstagramMediaRecord {
        let published: Date?
        if let ts = item.timestamp {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let basic = ISO8601DateFormatter()
            basic.formatOptions = [.withInternetDateTime]
            published = fractional.date(from: ts) ?? basic.date(from: ts)
        } else {
            published = nil
        }
        return InstagramMediaRecord(
            id: item.id,
            accountId: accountId,
            mediaType: item.mediaType,
            caption: item.caption,
            permalink: item.permalink,
            publishedAt: published
        )
    }

    private func mediaToolItem(from item: InstagramMediaDTO) -> InstagramMediaToolItem {
        let product = InstagramMediaInsightsCatalog.productType(
            mediaType: item.mediaType,
            mediaProductType: item.mediaProductType
        )
        return InstagramMediaToolItem(
            id: item.id,
            mediaType: item.mediaType,
            mediaProductType: item.mediaProductType,
            productClass: product.rawValue,
            captionPreview: CaptionSanitizer.sanitizeForModel(item.caption),
            permalink: item.permalink,
            timestamp: item.timestamp,
            childrenCount: item.childrenCount,
            carouselChildrenInsightsUnavailable: item.mediaType.uppercased() == "CAROUSEL_ALBUM"
        )
    }

    private func envelope<T: Codable & Sendable>(
        tool: String,
        completeness: String,
        data: T?,
        notes: [String] = [],
        error: String? = nil
    ) -> InstagramToolEnvelope<T> {
        InstagramToolEnvelope(
            ok: error == nil && data != nil,
            tool: tool,
            provenance: provenance,
            completeness: completeness,
            notes: notes,
            data: data,
            error: error
        )
    }
}

extension InstagramIntelligenceService {
    public func encodeEnvelope<T: Codable>(_ envelope: InstagramToolEnvelope<T>) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(envelope)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
