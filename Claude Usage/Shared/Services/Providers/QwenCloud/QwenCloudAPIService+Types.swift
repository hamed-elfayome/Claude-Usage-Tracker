//
//  QwenCloudAPIService+Types.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-12-07.
//
//  DTOs for the Token Plan personal API behind the CLI gateway
//  (`zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/*`). The API is private
//  and already changed once (Sept 2026: 5-hour + weekly windows → one monthly
//  window), so every field decodes on its own and usage windows are
//  discovered by key pattern, like the official CLI does
//  (`^per(\d+)(Hour|Day|Week|Month)(Percentage|ResetTime)$`).
//

import Foundation

// MARK: - Usage

/// One usage window, assembled from the `per<N><Unit><Field>` keys.
struct QwenCloudUsageWindow: Equatable {
    enum Unit: String, CaseIterable {
        case hour = "Hour", day = "Day", week = "Week", month = "Month"

        /// Nominal length, for ordering and fallbacks only.
        var nominalSeconds: TimeInterval {
            switch self {
            case .hour: return 60 * 60
            case .day: return 24 * 60 * 60
            case .week: return 7 * 24 * 60 * 60
            case .month: return 30 * 24 * 60 * 60
            }
        }
    }

    let count: Int
    let unit: Unit
    /// Used fraction of 1.0.
    var usedFraction: Double?
    var resetTime: Date?
    var usedCredits: Double?
    var totalCredits: Double?

    var nominalDuration: TimeInterval { Double(count) * unit.nominalSeconds }

    /// Key in quota-config tiers (`five_hour`, `weekly`, `monthly`), when known.
    var quotaConfigKey: String? {
        switch (count, unit) {
        case (1, .month): return "monthly"
        case (1, .week): return "weekly"
        case (5, .hour): return "five_hour"
        default: return nil
        }
    }
}

/// `/usage` payload. Windows sorted shortest first.
struct QwenCloudUsageResponse: Decodable, Equatable {
    let windows: [QwenCloudUsageWindow]
    let hasQuotaData: Bool?

    init(windows: [QwenCloudUsageWindow], hasQuotaData: Bool? = nil) {
        self.windows = windows.sorted { $0.nominalDuration < $1.nominalDuration }
        self.hasQuotaData = hasQuotaData
    }

    /// `per(N)(Unit)(Field)`. Credits fields are matched too: the live
    /// payload carries `per1MonthUsedCredits` / `per1MonthTotalCredits`.
    private static let keyPattern = try! NSRegularExpression(
        pattern: "^per(\\d+)(Hour|Day|Week|Month)(Percentage|ResetTime|UsedCredits|TotalCredits)$"
    )

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: QwenCloudAnyKey.self)
        var byWindow: [String: QwenCloudUsageWindow] = [:]
        for key in c.allKeys {
            let name = key.stringValue
            guard let match = Self.keyPattern.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
                  let countRange = Range(match.range(at: 1), in: name),
                  let unitRange = Range(match.range(at: 2), in: name),
                  let fieldRange = Range(match.range(at: 3), in: name),
                  let count = Int(name[countRange]), count > 0,
                  let unit = QwenCloudUsageWindow.Unit(rawValue: String(name[unitRange])) else { continue }

            let id = "\(count)\(unit.rawValue)"
            var window = byWindow[id] ?? QwenCloudUsageWindow(count: count, unit: unit)
            guard let number = QwenCloudDecoding.number(c, key, dto: "QwenCloudUsageResponse") else { continue }
            switch name[fieldRange] {
            case "Percentage": window.usedFraction = number
            case "ResetTime": window.resetTime = QwenCloudDecoding.epochMillisDate(number)
            case "UsedCredits": window.usedCredits = number
            case "TotalCredits": window.totalCredits = number
            default: break
            }
            byWindow[id] = window
        }
        self.init(windows: Array(byWindow.values),
                  hasQuotaData: (try? c.decodeIfPresent(Bool.self, forKey: QwenCloudAnyKey("hasQuotaData"))) ?? nil)
    }

    func window(count: Int, unit: QwenCloudUsageWindow.Unit) -> QwenCloudUsageWindow? {
        windows.first { $0.count == count && $0.unit == unit }
    }
}

// MARK: - Subscription

/// `/subscription`: `{instanceCode, specCode, remainingDays, startTime,
/// endTime, autoRenewFlag, status}`. `specCode` / `status` stay raw strings
/// so unknown tiers and states pass through.
struct QwenCloudSubscription: Decodable, Equatable {
    let specCode: String?
    let status: String?
    let remainingDays: Int?
    let startTime: Date?
    let endTime: Date?
    let autoRenew: Bool?

    init(specCode: String? = nil, status: String? = nil, remainingDays: Int? = nil,
         startTime: Date? = nil, endTime: Date? = nil, autoRenew: Bool? = nil) {
        self.specCode = specCode
        self.status = status
        self.remainingDays = remainingDays
        self.startTime = startTime
        self.endTime = endTime
        self.autoRenew = autoRenew
    }

    private enum CodingKeys: String, CodingKey {
        case specCode, status, remainingDays, startTime, endTime, autoRenewFlag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dto = "QwenCloudSubscription"
        specCode = QwenCloudDecoding.string(c, .specCode, dto: dto)
        status = QwenCloudDecoding.string(c, .status, dto: dto)
        remainingDays = QwenCloudDecoding.number(c, .remainingDays, dto: dto).flatMap { Int(exactly: $0.rounded()) }
        startTime = QwenCloudDecoding.number(c, .startTime, dto: dto).flatMap(QwenCloudDecoding.epochMillisDate)
        endTime = QwenCloudDecoding.number(c, .endTime, dto: dto).flatMap(QwenCloudDecoding.epochMillisDate)
        autoRenew = QwenCloudDecoding.bool(c, .autoRenewFlag, dto: dto)
    }
}

// MARK: - Quota config

/// `/quota-config`: credit ceilings per tier, e.g.
/// `{standard: {five_hour: 3000, monthly: 80000}, addon_quota: {…}}`.
struct QwenCloudQuotaConfig: Decodable, Equatable {
    let tiers: [String: [String: Double]]

    init(tiers: [String: [String: Double]]) {
        self.tiers = tiers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: QwenCloudAnyKey.self)
        var tiers: [String: [String: Double]] = [:]
        for key in c.allKeys {
            guard let inner = try? c.nestedContainer(keyedBy: QwenCloudAnyKey.self, forKey: key) else { continue }
            var limits: [String: Double] = [:]
            for limitKey in inner.allKeys {
                if let value = QwenCloudDecoding.number(inner, limitKey, dto: "QwenCloudQuotaConfig") {
                    limits[limitKey.stringValue] = value
                }
            }
            tiers[key.stringValue] = limits
        }
        self.tiers = tiers
    }

    /// The ceiling of `window` (`monthly`, …) for a tier, matched case-insensitively.
    func limit(specCode: String, window: String) -> Double? {
        let tier = tiers.first { $0.key.caseInsensitiveCompare(specCode) == .orderedSame }?.value
        return tier?[window]
    }
}

// MARK: - Credit packs

/// `…/addon/list`: `{total, pageSize, pageNum, items[]}`.
/// The app asks for one large page (`QwenCloudAPI.addonPageSize`);
/// `isTruncated` tells when the server still held back items.
struct QwenCloudAddonList: Decodable, Equatable {
    let items: [QwenCloudAddon]
    /// How many items the server has in all, across every page.
    let total: Int?
    let pageSize: Int?
    let pageNum: Int?

    init(items: [QwenCloudAddon], total: Int? = nil, pageSize: Int? = nil, pageNum: Int? = nil) {
        self.items = items
        self.total = total
        self.pageSize = pageSize
        self.pageNum = pageNum
    }

    /// True when `total` reports more items than this page carried (the
    /// Credit Pack balance then undercounts).
    var isTruncated: Bool {
        guard let total else { return false }
        return total > items.count
    }

    private enum CodingKeys: String, CodingKey { case items, total, pageSize, pageNum }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dto = "QwenCloudAddonList"
        total = QwenCloudDecoding.number(c, .total, dto: dto).flatMap { Int(exactly: $0.rounded()) }
        pageSize = QwenCloudDecoding.number(c, .pageSize, dto: dto).flatMap { Int(exactly: $0.rounded()) }
        pageNum = QwenCloudDecoding.number(c, .pageNum, dto: dto).flatMap { Int(exactly: $0.rounded()) }
        // Decode element by element: one bad item must not drop the rest.
        var items: [QwenCloudAddon] = []
        if var array = try? c.nestedUnkeyedContainer(forKey: .items) {
            while !array.isAtEnd {
                if let item = try? array.decode(QwenCloudAddon.self) {
                    items.append(item)
                } else {
                    _ = try? array.decode(QwenCloudSkip.self)
                    LoggingService.shared.logWarning("QwenCloudAddonList: an items[] element failed to decode")
                }
            }
        } else if c.contains(.items) {
            LoggingService.shared.logWarning("QwenCloudAddonList: 'items' present but not an array")
        }
        self.items = items
    }
}

struct QwenCloudAddon: Decodable, Equatable {
    let addonTier: String?
    let remainingCredits: Double?
    let totalCredits: Double?
    let status: String?

    init(addonTier: String? = nil, remainingCredits: Double?, totalCredits: Double? = nil, status: String? = nil) {
        self.addonTier = addonTier
        self.remainingCredits = remainingCredits
        self.totalCredits = totalCredits
        self.status = status
    }

    private enum CodingKeys: String, CodingKey { case addonTier, remainingCredits, totalCredits, status }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dto = "QwenCloudAddon"
        addonTier = QwenCloudDecoding.string(c, .addonTier, dto: dto)
        remainingCredits = QwenCloudDecoding.number(c, .remainingCredits, dto: dto)
        totalCredits = QwenCloudDecoding.number(c, .totalCredits, dto: dto)
        status = QwenCloudDecoding.string(c, .status, dto: dto)
    }
}

// MARK: - Decoding helpers

struct QwenCloudAnyKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

/// Consumes one array element of any shape.
private struct QwenCloudSkip: Decodable {}

enum QwenCloudDecoding {
    /// A number sent as a JSON number or numeric string. Present but neither
    /// → nil plus a warning (schema drift should be noticed).
    static func number<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, dto: String) -> Double? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) == false else { return nil }
        if let value = try? c.decode(Double.self, forKey: key) { return value }
        if let value = try? c.decode(String.self, forKey: key),
           let parsed = Double(value.trimmingCharacters(in: .whitespaces)) { return parsed }
        LoggingService.shared.logWarning("\(dto): field '\(key.stringValue)' present but not a number")
        return nil
    }

    static func string<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, dto: String) -> String? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) == false else { return nil }
        if let value = try? c.decode(String.self, forKey: key) { return value }
        LoggingService.shared.logWarning("\(dto): field '\(key.stringValue)' present but not a string")
        return nil
    }

    static func bool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, dto: String) -> Bool? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) == false else { return nil }
        if let value = try? c.decode(Bool.self, forKey: key) { return value }
        if let value = try? c.decode(String.self, forKey: key) {
            switch value.lowercased() {
            case "true", "1", "y", "yes": return true
            case "false", "0", "n", "no": return false
            default: break
            }
        }
        if let value = try? c.decode(Int.self, forKey: key) { return value != 0 }
        LoggingService.shared.logWarning("\(dto): field '\(key.stringValue)' present but not a bool")
        return nil
    }

    /// Epoch milliseconds → Date; 0, negative and pre-2001 values → nil
    /// (an "epoch" reset is a missing reset, not 1970).
    static func epochMillisDate(_ millis: Double) -> Date? {
        let date = Date(timeIntervalSince1970: millis / 1000)
        return date.timeIntervalSinceReferenceDate > 0 ? date : nil
    }
}
