import EmpleoCore
import Foundation

public actor EmpleoRepository {
    private let db: SQLiteDatabase
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(databaseURL: URL = AppPaths.databaseURL) async throws {
        self.db = try SQLiteDatabase(url: databaseURL)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
        try await migrate()
    }

    private func migrate() async throws {
        try await db.execute("""
            CREATE TABLE IF NOT EXISTS offers (
                id TEXT PRIMARY KEY,
                portal TEXT NOT NULL,
                external_id TEXT NOT NULL,
                url TEXT NOT NULL,
                title TEXT NOT NULL,
                company TEXT NOT NULL,
                location TEXT NOT NULL,
                latitude REAL,
                longitude REAL,
                work_mode TEXT NOT NULL,
                salary_min_eur INTEGER,
                salary_max_eur INTEGER,
                salary_period TEXT NOT NULL,
                required_languages_json TEXT NOT NULL,
                benefits_json TEXT NOT NULL,
                description TEXT NOT NULL,
                requirements_json TEXT NOT NULL,
                published_at REAL,
                fetched_at REAL NOT NULL,
                status TEXT NOT NULL,
                is_viewed INTEGER NOT NULL DEFAULT 0,
                is_applied INTEGER NOT NULL DEFAULT 0,
                applied_at REAL,
                rejection_reasons_json TEXT NOT NULL DEFAULT '[]',
                match_score REAL,
                viability_score REAL,
                ai_viability_summary TEXT,
                application_channel TEXT NOT NULL DEFAULT 'unknown',
                semantic_score REAL,
                UNIQUE(portal, external_id)
            );

            CREATE TABLE IF NOT EXISTS banned_companies (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL UNIQUE,
                reason TEXT,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS kv_config (
                key TEXT PRIMARY KEY,
                json_value TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS generated_materials (
                id TEXT PRIMARY KEY,
                offer_id TEXT NOT NULL UNIQUE,
                json_value TEXT NOT NULL,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS token_usage_ledger (
                id TEXT PRIMARY KEY,
                model_id TEXT NOT NULL,
                model_name TEXT NOT NULL,
                provider TEXT NOT NULL,
                task_type TEXT NOT NULL,
                input_tokens INTEGER NOT NULL,
                output_tokens INTEGER NOT NULL,
                estimated_cost_usd REAL NOT NULL,
                is_local INTEGER NOT NULL,
                timestamp REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS application_drafts (
                id TEXT PRIMARY KEY,
                offer_id TEXT NOT NULL UNIQUE,
                json_value TEXT NOT NULL,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS interview_preps (
                id TEXT PRIMARY KEY,
                offer_id TEXT NOT NULL UNIQUE,
                json_value TEXT NOT NULL,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS activity_logs (
                id TEXT PRIMARY KEY,
                timestamp REAL NOT NULL,
                level TEXT NOT NULL,
                category TEXT NOT NULL,
                action TEXT NOT NULL,
                message TEXT NOT NULL,
                source TEXT NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_activity_logs_ts ON activity_logs(timestamp DESC);
            """)

        // Idempotent column migration for existing v0.1.0/v0.2.0 SQLite databases
        try? await db.execute("ALTER TABLE offers ADD COLUMN semantic_score REAL;")
    }

    // MARK: - Offers

    public func upsertOffers(_ offers: [JobOffer]) async throws {
        for offer in offers {
            let langsJSON = try encodeJSON(offer.requiredLanguages)
            let benefitsJSON = try encodeJSON(offer.benefits)
            let reqsJSON = try encodeJSON(offer.requirements)
            let rejectionJSON = try encodeJSON(offer.rejectionReasons)

            try await db.run("""
                INSERT INTO offers (
                    id, portal, external_id, url, title, company, location,
                    latitude, longitude, work_mode, salary_min_eur, salary_max_eur,
                    salary_period, required_languages_json, benefits_json, description,
                    requirements_json, published_at, fetched_at, status, is_viewed,
                    is_applied, applied_at, rejection_reasons_json, match_score,
                    semantic_score, viability_score, ai_viability_summary, application_channel
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(portal, external_id) DO UPDATE SET
                    url = excluded.url,
                    title = excluded.title,
                    company = excluded.company,
                    location = excluded.location,
                    latitude = COALESCE(excluded.latitude, offers.latitude),
                    longitude = COALESCE(excluded.longitude, offers.longitude),
                    work_mode = excluded.work_mode,
                    salary_min_eur = COALESCE(excluded.salary_min_eur, offers.salary_min_eur),
                    salary_max_eur = COALESCE(excluded.salary_max_eur, offers.salary_max_eur),
                    salary_period = excluded.salary_period,
                    required_languages_json = excluded.required_languages_json,
                    benefits_json = excluded.benefits_json,
                    description = excluded.description,
                    requirements_json = excluded.requirements_json,
                    published_at = COALESCE(excluded.published_at, offers.published_at),
                    match_score = COALESCE(excluded.match_score, offers.match_score),
                    semantic_score = COALESCE(excluded.semantic_score, offers.semantic_score),
                    viability_score = COALESCE(excluded.viability_score, offers.viability_score),
                    ai_viability_summary = COALESCE(excluded.ai_viability_summary, offers.ai_viability_summary),
                    application_channel = excluded.application_channel,
                    status = CASE
                        WHEN offers.status = 'applied' OR offers.status = 'saved' OR offers.status = 'seen' THEN offers.status
                        ELSE excluded.status
                    END,
                    rejection_reasons_json = CASE
                        WHEN offers.status = 'applied' THEN offers.rejection_reasons_json
                        ELSE excluded.rejection_reasons_json
                    END;
                """, parameters: [
                .text(offer.id.uuidString),
                .text(offer.portal.rawValue),
                .text(offer.externalId),
                .text(offer.url.absoluteString),
                .text(offer.title),
                .text(offer.company),
                .text(offer.location),
                offer.latitude.map { .double($0) } ?? .null,
                offer.longitude.map { .double($0) } ?? .null,
                .text(offer.workMode.rawValue),
                offer.salaryMinEUR.map { .int(Int64($0)) } ?? .null,
                offer.salaryMaxEUR.map { .int(Int64($0)) } ?? .null,
                .text(offer.salaryPeriod.rawValue),
                .text(langsJSON),
                .text(benefitsJSON),
                .text(offer.description),
                .text(reqsJSON),
                offer.publishedAt.map { .double($0.timeIntervalSince1970) } ?? .null,
                .double(offer.fetchedAt.timeIntervalSince1970),
                .text(offer.status.rawValue),
                .int(offer.isViewed ? 1 : 0),
                .int(offer.isApplied ? 1 : 0),
                offer.appliedAt.map { .double($0.timeIntervalSince1970) } ?? .null,
                .text(rejectionJSON),
                offer.matchScore.map { .double($0) } ?? .null,
                offer.semanticScore.map { .double($0) } ?? .null,
                offer.viabilityScore.map { .double($0) } ?? .null,
                offer.aiViabilitySummary.map { .text($0) } ?? .null,
                .text(offer.applicationChannel.rawValue)
            ])
        }
    }

    private nonisolated static let offerColumns = """
        id, portal, external_id, url, title, company, location,
        latitude, longitude, work_mode, salary_min_eur, salary_max_eur,
        salary_period, required_languages_json, benefits_json, description,
        requirements_json, published_at, fetched_at, status, is_viewed,
        is_applied, applied_at, rejection_reasons_json, match_score,
        viability_score, ai_viability_summary, application_channel, semantic_score
        """

    public func listOffers(status: OfferStatus? = nil, includeRejected: Bool = true) async throws -> [JobOffer] {
        var sql = "SELECT \(Self.offerColumns) FROM offers"
        var params: [SQLiteValue] = []
        if let status {
            sql += " WHERE status = ?"
            params.append(.text(status.rawValue))
        } else if !includeRejected {
            sql += " WHERE status != 'rejected'"
        }
        sql += " ORDER BY fetched_at DESC;"

        return try await db.query(sql, parameters: params) { stmt in
            try Self.decodeOfferRow(stmt)
        }
    }

    public func findOffer(portal: PortalSource, externalId: String) async throws -> JobOffer? {
        let rows = try await db.query(
            "SELECT \(Self.offerColumns) FROM offers WHERE portal = ? AND external_id = ? LIMIT 1;",
            parameters: [.text(portal.rawValue), .text(externalId)]
        ) { stmt in
            try Self.decodeOfferRow(stmt)
        }
        return rows.first
    }

    public func findOffer(id: UUID) async throws -> JobOffer? {
        let rows = try await db.query(
            "SELECT \(Self.offerColumns) FROM offers WHERE id = ? LIMIT 1;",
            parameters: [.text(id.uuidString)]
        ) { stmt in
            try Self.decodeOfferRow(stmt)
        }
        return rows.first
    }

    public func markViewed(offerId: UUID, viewed: Bool) async throws {
        try await db.run("""
            UPDATE offers
            SET is_viewed = ?,
                status = CASE
                    WHEN ? = 1 AND status = 'new' THEN 'seen'
                    WHEN ? = 0 AND status = 'seen' THEN 'new'
                    ELSE status
                END
            WHERE id = ?;
            """, parameters: [
            .int(viewed ? 1 : 0),
            .int(viewed ? 1 : 0),
            .int(viewed ? 1 : 0),
            .text(offerId.uuidString)
        ])
    }

    public func markSaved(offerId: UUID, saved: Bool) async throws {
        try await db.run("""
            UPDATE offers
            SET status = CASE
                WHEN ? = 1 THEN 'saved'
                WHEN is_applied = 1 THEN 'applied'
                WHEN is_viewed = 1 THEN 'seen'
                ELSE 'new'
            END
            WHERE id = ?;
            """, parameters: [.int(saved ? 1 : 0), .text(offerId.uuidString)])
    }

    public func markApplied(offerId: UUID, applied: Bool, at date: Date = Date()) async throws {
        try await db.run("""
            UPDATE offers
            SET is_applied = ?,
                is_viewed = CASE WHEN ? = 1 THEN 1 ELSE is_viewed END,
                applied_at = ?,
                status = CASE
                    WHEN ? = 1 THEN 'applied'
                    WHEN is_viewed = 1 THEN 'seen'
                    ELSE 'new'
                END
            WHERE id = ?;
            """, parameters: [
            .int(applied ? 1 : 0),
            .int(applied ? 1 : 0),
            applied ? .double(date.timeIntervalSince1970) : .null,
            .int(applied ? 1 : 0),
            .text(offerId.uuidString)
        ])
    }

    public func markRejected(offerId: UUID, reasons: [String]) async throws {
        let json = try encodeJSON(reasons)
        try await db.run("""
            UPDATE offers
            SET status = 'rejected',
                rejection_reasons_json = ?
            WHERE id = ?;
            """, parameters: [.text(json), .text(offerId.uuidString)])
    }

    public func restoreOffer(offerId: UUID) async throws {
        try await db.run("""
            UPDATE offers
            SET status = CASE WHEN is_viewed = 1 THEN 'seen' ELSE 'new' END,
                rejection_reasons_json = '[]'
            WHERE id = ?;
            """, parameters: [.text(offerId.uuidString)])
    }

    public func updateOfferAIAnalysis(
        offerId: UUID,
        viabilityScore: Double,
        summary: String,
        matchScore: Double? = nil
    ) async throws {
        try await db.run("""
            UPDATE offers
            SET viability_score = ?,
                ai_viability_summary = ?,
                match_score = COALESCE(?, match_score)
            WHERE id = ?;
            """, parameters: [
            .double(viabilityScore),
            .text(summary),
            matchScore.map { .double($0) } ?? .null,
            .text(offerId.uuidString)
        ])
    }

    public func updateOfferSemanticScore(offerId: UUID, semanticScore: Double) async throws {
        try await db.run("""
            UPDATE offers
            SET semantic_score = ?
            WHERE id = ?;
            """, parameters: [
            .double(semanticScore),
            .text(offerId.uuidString)
        ])
    }

    // MARK: - Banned Companies

    public func addBannedCompany(_ company: BannedCompany) async throws {
        try await db.run("""
            INSERT INTO banned_companies (id, name, reason, created_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(name) DO UPDATE SET reason = excluded.reason;
            """, parameters: [
            .text(company.id.uuidString),
            .text(company.name),
            company.reason.map { .text($0) } ?? .null,
            .double(company.createdAt.timeIntervalSince1970)
        ])
    }

    public func removeBannedCompany(id: UUID) async throws {
        try await db.run("DELETE FROM banned_companies WHERE id = ?;", parameters: [.text(id.uuidString)])
    }

    public func listBannedCompanies() async throws -> [BannedCompany] {
        try await db.query("SELECT id, name, reason, created_at FROM banned_companies ORDER BY name ASC;") { stmt in
            let idStr = SQLiteColumn.text(stmt, 0) ?? UUID().uuidString
            let name = SQLiteColumn.text(stmt, 1) ?? ""
            let reason = SQLiteColumn.text(stmt, 2)
            let created = SQLiteColumn.double(stmt, 3) ?? Date().timeIntervalSince1970
            return BannedCompany(
                id: UUID(uuidString: idStr) ?? UUID(),
                name: name,
                reason: reason,
                createdAt: Date(timeIntervalSince1970: created)
            )
        }
    }

    // MARK: - Configurations (Key-Value JSON)

    public func saveCandidateProfile(_ profile: CandidateProfile) async throws {
        try await saveConfig(profile, key: "candidate_profile")
    }

    public func loadCandidateProfile() async throws -> CandidateProfile {
        try await loadConfig(key: "candidate_profile") ?? CandidateProfile()
    }

    public func saveSearchCriteria(_ criteria: SearchCriteria) async throws {
        try await saveConfig(criteria, key: "search_criteria")
    }

    public func loadSearchCriteria() async throws -> SearchCriteria {
        try await loadConfig(key: "search_criteria") ?? SearchCriteria()
    }

    public func savePortalSettings(_ settings: [PortalSettings]) async throws {
        try await saveConfig(settings, key: "portal_settings")
    }

    public func loadPortalSettings() async throws -> [PortalSettings] {
        try await loadConfig(key: "portal_settings") ?? PortalSettings.defaults
    }

    public func saveMCPPortalServers(_ servers: [MCPPortalServerConfig]) async throws {
        try await saveConfig(servers, key: "mcp_portal_servers")
    }

    public func listMCPPortalServers() async throws -> [MCPPortalServerConfig] {
        try await loadConfig(key: "mcp_portal_servers") ?? []
    }

    public func saveLLMModels(_ models: [LLMModelConfig]) async throws {
        try await saveConfig(models, key: "llm_models")
    }

    public func listLLMModels() async throws -> [LLMModelConfig] {
        try await loadConfig(key: "llm_models") ?? []
    }

    public func saveOrchestratorConfig(_ config: OrchestratorConfig) async throws {
        try await saveConfig(config, key: "orchestrator_config")
    }

    public func loadOrchestratorConfig() async throws -> OrchestratorConfig {
        try await loadConfig(key: "orchestrator_config") ?? OrchestratorConfig()
    }

    public func saveDaemonConfig(_ config: DaemonConfig) async throws {
        try await saveConfig(config, key: "daemon_config")
    }

    public func loadDaemonConfig() async throws -> DaemonConfig {
        try await loadConfig(key: "daemon_config") ?? DaemonConfig()
    }

    // MARK: - Generated Materials

    public func saveGeneratedMaterial(_ material: GeneratedApplicationMaterial) async throws {
        let json = try encodeJSON(material)
        try await db.run("""
            INSERT INTO generated_materials (id, offer_id, json_value, created_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(offer_id) DO UPDATE SET
                id = excluded.id,
                json_value = excluded.json_value,
                created_at = excluded.created_at;
            """, parameters: [
            .text(material.id.uuidString),
            .text(material.offerId.uuidString),
            .text(json),
            .double(material.createdAt.timeIntervalSince1970)
        ])
    }

    public func listGeneratedMaterials() async throws -> [GeneratedApplicationMaterial] {
        let rows = try await db.query("SELECT json_value FROM generated_materials ORDER BY created_at DESC;") { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        return try rows.compactMap { $0 }.map { try decodeJSON(GeneratedApplicationMaterial.self, from: $0) }
    }

    public func materialForOffer(offerId: UUID) async throws -> GeneratedApplicationMaterial? {
        let rows = try await db.query(
            "SELECT json_value FROM generated_materials WHERE offer_id = ? LIMIT 1;",
            parameters: [.text(offerId.uuidString)]
        ) { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        guard let json = rows.first ?? nil else { return nil }
        return try decodeJSON(GeneratedApplicationMaterial.self, from: json)
    }

    // MARK: - Application Drafts

    public func saveApplicationDraft(_ draft: ApplicationDraft) async throws {
        let json = try encodeJSON(draft)
        try await db.run("""
            INSERT INTO application_drafts (id, offer_id, json_value, created_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(offer_id) DO UPDATE SET
                id = excluded.id,
                json_value = excluded.json_value,
                created_at = excluded.created_at;
            """, parameters: [
            .text(draft.id.uuidString),
            .text(draft.offerId.uuidString),
            .text(json),
            .double(draft.createdAt.timeIntervalSince1970)
        ])
    }

    public func listApplicationDrafts() async throws -> [ApplicationDraft] {
        let rows = try await db.query("SELECT json_value FROM application_drafts ORDER BY created_at DESC;") { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        return try rows.compactMap { $0 }.map { try decodeJSON(ApplicationDraft.self, from: $0) }
    }

    public func draftForOffer(offerId: UUID) async throws -> ApplicationDraft? {
        let rows = try await db.query(
            "SELECT json_value FROM application_drafts WHERE offer_id = ? LIMIT 1;",
            parameters: [.text(offerId.uuidString)]
        ) { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        guard let json = rows.first ?? nil else { return nil }
        return try decodeJSON(ApplicationDraft.self, from: json)
    }

    // MARK: - Interview Prep Guides

    public func saveInterviewPrep(_ guide: InterviewPrepGuide) async throws {
        let json = try encodeJSON(guide)
        try await db.run("""
            INSERT INTO interview_preps (id, offer_id, json_value, created_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(offer_id) DO UPDATE SET
                id = excluded.id,
                json_value = excluded.json_value,
                created_at = excluded.created_at;
            """, parameters: [
            .text(guide.id.uuidString),
            .text(guide.offerId.uuidString),
            .text(json),
            .double(guide.createdAt.timeIntervalSince1970)
        ])
    }

    public func listInterviewPreps() async throws -> [InterviewPrepGuide] {
        let rows = try await db.query("SELECT json_value FROM interview_preps ORDER BY created_at DESC;") { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        return try rows.compactMap { $0 }.map { try decodeJSON(InterviewPrepGuide.self, from: $0) }
    }

    public func interviewPrepForOffer(offerId: UUID) async throws -> InterviewPrepGuide? {
        let rows = try await db.query(
            "SELECT json_value FROM interview_preps WHERE offer_id = ? LIMIT 1;",
            parameters: [.text(offerId.uuidString)]
        ) { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        guard let json = rows.first ?? nil else { return nil }
        return try decodeJSON(InterviewPrepGuide.self, from: json)
    }

    // MARK: - Unified Activity & Error Logs

    public func appendActivityLog(_ entry: ActivityLogEntry, maxEntries: Int = 2000) async throws {
        try await db.run("""
            INSERT INTO activity_logs (id, timestamp, level, category, action, message, source)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                timestamp = excluded.timestamp,
                level = excluded.level,
                category = excluded.category,
                action = excluded.action,
                message = excluded.message,
                source = excluded.source;
            """, parameters: [
            .text(entry.id.uuidString),
            .double(entry.timestamp.timeIntervalSince1970),
            .text(entry.level.rawValue),
            .text(entry.category.rawValue),
            .text(entry.action),
            .text(entry.message),
            .text(entry.source)
        ])

        if maxEntries > 0 {
            try await db.run("""
                DELETE FROM activity_logs
                WHERE id NOT IN (
                    SELECT id FROM activity_logs ORDER BY timestamp DESC LIMIT ?
                );
                """, parameters: [.int(Int64(maxEntries))])
        }
    }

    public func listActivityLogs(
        level: ActivityLogLevel? = nil,
        category: ActivityLogCategory? = nil,
        limit: Int = 500
    ) async throws -> [ActivityLogEntry] {
        var clauses: [String] = []
        var params: [SQLiteValue] = []

        if let level {
            clauses.append("level = ?")
            params.append(.text(level.rawValue))
        }
        if let category {
            clauses.append("category = ?")
            params.append(.text(category.rawValue))
        }

        var sql = "SELECT id, timestamp, level, category, action, message, source FROM activity_logs"
        if !clauses.isEmpty {
            sql += " WHERE " + clauses.joined(separator: " AND ")
        }
        sql += " ORDER BY timestamp DESC LIMIT ?;"
        params.append(.int(Int64(max(1, limit))))

        return try await db.query(sql, parameters: params) { stmt in
            ActivityLogEntry(
                id: UUID(uuidString: SQLiteColumn.text(stmt, 0) ?? "") ?? UUID(),
                timestamp: Date(timeIntervalSince1970: SQLiteColumn.double(stmt, 1) ?? 0),
                level: ActivityLogLevel(rawValue: SQLiteColumn.text(stmt, 2) ?? "info") ?? .info,
                category: ActivityLogCategory(rawValue: SQLiteColumn.text(stmt, 3) ?? "system") ?? .system,
                action: SQLiteColumn.text(stmt, 4) ?? "",
                message: SQLiteColumn.text(stmt, 5) ?? "",
                source: SQLiteColumn.text(stmt, 6) ?? "GUI"
            )
        }
    }

    public func clearActivityLogs() async throws {
        try await db.run("DELETE FROM activity_logs;")
    }

    // MARK: - Token Usage Ledger

    public func recordTokenUsage(_ record: TokenUsageRecord) async throws {
        try await db.run("""
            INSERT INTO token_usage_ledger (
                id, model_id, model_name, provider, task_type,
                input_tokens, output_tokens, estimated_cost_usd, is_local, timestamp
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, parameters: [
            .text(record.id.uuidString),
            .text(record.modelId.uuidString),
            .text(record.modelName),
            .text(record.provider.rawValue),
            .text(record.taskType.rawValue),
            .int(Int64(record.inputTokens)),
            .int(Int64(record.outputTokens)),
            .double(record.estimatedCostUSD),
            .int(record.isLocal ? 1 : 0),
            .double(record.timestamp.timeIntervalSince1970)
        ])
    }

    public func listTokenUsage(limit: Int = 200) async throws -> [TokenUsageRecord] {
        try await db.query(
            "SELECT id, model_id, model_name, provider, task_type, input_tokens, output_tokens, estimated_cost_usd, is_local, timestamp FROM token_usage_ledger ORDER BY timestamp DESC LIMIT ?;",
            parameters: [.int(Int64(limit))]
        ) { stmt in
            TokenUsageRecord(
                id: UUID(uuidString: SQLiteColumn.text(stmt, 0) ?? "") ?? UUID(),
                modelId: UUID(uuidString: SQLiteColumn.text(stmt, 1) ?? "") ?? UUID(),
                modelName: SQLiteColumn.text(stmt, 2) ?? "",
                provider: LLMProviderType(rawValue: SQLiteColumn.text(stmt, 3) ?? "ollama") ?? .ollama,
                taskType: AITaskType(rawValue: SQLiteColumn.text(stmt, 4) ?? "triage") ?? .triage,
                inputTokens: SQLiteColumn.int(stmt, 5) ?? 0,
                outputTokens: SQLiteColumn.int(stmt, 6) ?? 0,
                estimatedCostUSD: SQLiteColumn.double(stmt, 7) ?? 0,
                isLocal: (SQLiteColumn.int(stmt, 8) ?? 0) == 1,
                timestamp: Date(timeIntervalSince1970: SQLiteColumn.double(stmt, 9) ?? 0)
            )
        }
    }

    public func tokenUsageSummary(now: Date = Date(), calendar: Calendar = .current) async throws -> TokenUsageSummary {
        let startOfDay = calendar.startOfDay(for: now).timeIntervalSince1970
        let comps = calendar.dateComponents([.year, .month], from: now)
        let startOfMonth = (calendar.date(from: comps) ?? now).timeIntervalSince1970

        let cloudDailyRows = try await db.query(
            "SELECT COALESCE(SUM(input_tokens + output_tokens), 0), COALESCE(SUM(estimated_cost_usd), 0) FROM token_usage_ledger WHERE is_local = 0 AND timestamp >= ?;",
            parameters: [.double(startOfDay)]
        ) { stmt in
            (SQLiteColumn.int(stmt, 0) ?? 0, SQLiteColumn.double(stmt, 1) ?? 0)
        }

        let cloudMonthlyRows = try await db.query(
            "SELECT COALESCE(SUM(input_tokens + output_tokens), 0), COALESCE(SUM(estimated_cost_usd), 0) FROM token_usage_ledger WHERE is_local = 0 AND timestamp >= ?;",
            parameters: [.double(startOfMonth)]
        ) { stmt in
            (SQLiteColumn.int(stmt, 0) ?? 0, SQLiteColumn.double(stmt, 1) ?? 0)
        }

        let localRows = try await db.query(
            "SELECT COALESCE(SUM(input_tokens + output_tokens), 0) FROM token_usage_ledger WHERE is_local = 1;"
        ) { stmt in
            SQLiteColumn.int(stmt, 0) ?? 0
        }

        return TokenUsageSummary(
            dailyCloudTokens: cloudDailyRows.first?.0 ?? 0,
            monthlyCloudTokens: cloudMonthlyRows.first?.0 ?? 0,
            dailyCloudCostUSD: cloudDailyRows.first?.1 ?? 0,
            monthlyCloudCostUSD: cloudMonthlyRows.first?.1 ?? 0,
            totalLocalTokens: localRows.first ?? 0
        )
    }

    // MARK: - Helpers

    private func saveConfig<T: Encodable>(_ value: T, key: String) async throws {
        let json = try encodeJSON(value)
        try await db.run("""
            INSERT INTO kv_config (key, json_value, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET json_value = excluded.json_value, updated_at = excluded.updated_at;
            """, parameters: [.text(key), .text(json), .double(Date().timeIntervalSince1970)])
    }

    private func loadConfig<T: Decodable>(key: String) async throws -> T? {
        let rows = try await db.query("SELECT json_value FROM kv_config WHERE key = ? LIMIT 1;", parameters: [.text(key)]) { stmt in
            SQLiteColumn.text(stmt, 0)
        }
        guard let json = rows.first ?? nil else { return nil }
        return try decodeJSON(T.self, from: json)
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private nonisolated static func decodeJSON<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = Data(json.utf8)
        return try decoder.decode(type, from: data)
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try Self.decodeJSON(type, from: json)
    }

    private nonisolated static func decodeOfferRow(_ stmt: OpaquePointer) throws -> JobOffer {
        let idStr = SQLiteColumn.text(stmt, 0) ?? UUID().uuidString
        let portalStr = SQLiteColumn.text(stmt, 1) ?? PortalSource.manual.rawValue
        let externalId = SQLiteColumn.text(stmt, 2) ?? ""
        let urlStr = SQLiteColumn.text(stmt, 3) ?? "https://example.com"
        let title = SQLiteColumn.text(stmt, 4) ?? ""
        let company = SQLiteColumn.text(stmt, 5) ?? ""
        let location = SQLiteColumn.text(stmt, 6) ?? ""
        let lat = SQLiteColumn.double(stmt, 7)
        let lon = SQLiteColumn.double(stmt, 8)
        let workModeStr = SQLiteColumn.text(stmt, 9) ?? WorkMode.unknown.rawValue
        let salMin = SQLiteColumn.int(stmt, 10)
        let salMax = SQLiteColumn.int(stmt, 11)
        let salPeriodStr = SQLiteColumn.text(stmt, 12) ?? SalaryPeriod.annual.rawValue
        let langsJSON = SQLiteColumn.text(stmt, 13) ?? "[]"
        let benefitsJSON = SQLiteColumn.text(stmt, 14) ?? "[]"
        let desc = SQLiteColumn.text(stmt, 15) ?? ""
        let reqsJSON = SQLiteColumn.text(stmt, 16) ?? "[]"
        let pubTs = SQLiteColumn.double(stmt, 17)
        let fetchTs = SQLiteColumn.double(stmt, 18) ?? Date().timeIntervalSince1970
        let statusStr = SQLiteColumn.text(stmt, 19) ?? OfferStatus.new.rawValue
        let isViewed = (SQLiteColumn.int(stmt, 20) ?? 0) == 1
        let isApplied = (SQLiteColumn.int(stmt, 21) ?? 0) == 1
        let appliedTs = SQLiteColumn.double(stmt, 22)
        let rejectionJSON = SQLiteColumn.text(stmt, 23) ?? "[]"
        let matchScore = SQLiteColumn.double(stmt, 24)
        let viabilityScore = SQLiteColumn.double(stmt, 25)
        let aiSummary = SQLiteColumn.text(stmt, 26)
        let channelStr = SQLiteColumn.text(stmt, 27) ?? ApplicationChannel.unknown.rawValue
        let semanticScore = SQLiteColumn.columnCount(stmt) > 28 ? SQLiteColumn.double(stmt, 28) : nil

        return JobOffer(
            id: UUID(uuidString: idStr) ?? UUID(),
            portal: PortalSource(rawValue: portalStr) ?? .manual,
            externalId: externalId,
            url: URL(string: urlStr) ?? URL(string: "https://example.com")!,
            title: title,
            company: company,
            location: location,
            latitude: lat,
            longitude: lon,
            workMode: WorkMode(rawValue: workModeStr) ?? .unknown,
            salaryMinEUR: salMin,
            salaryMaxEUR: salMax,
            salaryPeriod: SalaryPeriod(rawValue: salPeriodStr) ?? .annual,
            requiredLanguages: (try? decodeJSON([LanguageRequirement].self, from: langsJSON)) ?? [],
            benefits: (try? decodeJSON([String].self, from: benefitsJSON)) ?? [],
            description: desc,
            requirements: (try? decodeJSON([String].self, from: reqsJSON)) ?? [],
            publishedAt: pubTs.map { Date(timeIntervalSince1970: $0) },
            fetchedAt: Date(timeIntervalSince1970: fetchTs),
            status: OfferStatus(rawValue: statusStr) ?? .new,
            isViewed: isViewed,
            isApplied: isApplied,
            appliedAt: appliedTs.map { Date(timeIntervalSince1970: $0) },
            rejectionReasons: (try? decodeJSON([String].self, from: rejectionJSON)) ?? [],
            matchScore: matchScore,
            semanticScore: semanticScore,
            viabilityScore: viabilityScore,
            aiViabilitySummary: aiSummary,
            applicationChannel: ApplicationChannel(rawValue: channelStr) ?? .unknown
        )
    }
}
