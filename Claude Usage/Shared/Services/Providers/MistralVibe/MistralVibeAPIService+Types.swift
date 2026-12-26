//
//  MistralVibeAPIService+Types.swift
//  Claude Usage
//
//  Tolerant DTOs for Mistral's `/v1/billing/budget` and
//  `/v1/billing/subscription` responses. Unknown, missing, or malformed
//  fields never fail the entire response.
//

import Foundation

struct MistralVibeSubscriptionResponse: Decodable, Equatable {
    let planName: String?
    let paygEnabled: Bool?
    let vibePaygEnabled: Bool?
    let enterprise: Bool?

    private enum CodingKeys: String, CodingKey {
        case planName = "plan_name"
        case paygEnabled = "payg_enabled"
        case vibePaygEnabled = "vibe_payg_enabled"
        case enterprise
    }

    init(
        planName: String? = nil,
        paygEnabled: Bool? = nil,
        vibePaygEnabled: Bool? = nil,
        enterprise: Bool? = nil
    ) {
        self.planName = planName
        self.paygEnabled = paygEnabled
        self.vibePaygEnabled = vibePaygEnabled
        self.enterprise = enterprise
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planName = try? c.decodeIfPresent(String.self, forKey: .planName)
        paygEnabled = try? c.decodeIfPresent(Bool.self, forKey: .paygEnabled)
        vibePaygEnabled = try? c.decodeIfPresent(Bool.self, forKey: .vibePaygEnabled)
        enterprise = try? c.decodeIfPresent(Bool.self, forKey: .enterprise)
    }
}

struct MistralVibeBudgetWindow: Decodable, Equatable {
    let name: String
    let usagePercentage: Double
    let resetsAt: String?
    let amount: Double?
    let used: Double?
    let included: Bool?

    private enum CodingKeys: String, CodingKey {
        case name
        case usagePercentage = "usage_percentage"
        case resetsAt = "resets_at"
        case amount
        case used
        case included
    }

    init(
        name: String,
        usagePercentage: Double,
        resetsAt: String? = nil,
        amount: Double? = nil,
        used: Double? = nil,
        included: Bool? = nil
    ) {
        self.name = name
        self.usagePercentage = usagePercentage
        self.resetsAt = resetsAt
        self.amount = amount
        self.used = used
        self.included = included
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        usagePercentage = try c.decode(Double.self, forKey: .usagePercentage)
        resetsAt = try? c.decodeIfPresent(String.self, forKey: .resetsAt)
        amount = try? c.decodeIfPresent(Double.self, forKey: .amount)
        used = try? c.decodeIfPresent(Double.self, forKey: .used)
        included = try? c.decodeIfPresent(Bool.self, forKey: .included)
    }
}

/// Wrapper that swallows a single malformed window item so other valid windows still decode.
private struct LossyMistralVibeWindow: Decodable {
    let value: MistralVibeBudgetWindow?

    init(from decoder: Decoder) throws {
        value = try? MistralVibeBudgetWindow(from: decoder)
    }
}

struct MistralVibeBudgetDetail: Decodable, Equatable {
    let usagePercentage: Double
    let included: Bool?
    let initialBudget: Double?
    let resetAt: String?
    let paygEnabled: Bool?
    let currency: String?
    let windows: [MistralVibeBudgetWindow]

    var hasAllowance: Bool {
        if let included { return included }
        return (initialBudget ?? 0) > 0
    }

    private enum CodingKeys: String, CodingKey {
        case usagePercentage = "usage_percentage"
        case included
        case initialBudget = "initial_budget"
        case resetAt = "reset_at"
        case paygEnabled = "payg_enabled"
        case currency
        case windows
    }

    init(
        usagePercentage: Double,
        included: Bool? = nil,
        initialBudget: Double? = nil,
        resetAt: String? = nil,
        paygEnabled: Bool? = nil,
        currency: String? = nil,
        windows: [MistralVibeBudgetWindow] = []
    ) {
        self.usagePercentage = usagePercentage
        self.included = included
        self.initialBudget = initialBudget
        self.resetAt = resetAt
        self.paygEnabled = paygEnabled
        self.currency = currency
        self.windows = windows
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        usagePercentage = (try? c.decode(Double.self, forKey: .usagePercentage)) ?? 0
        included = try? c.decodeIfPresent(Bool.self, forKey: .included)
        initialBudget = try? c.decodeIfPresent(Double.self, forKey: .initialBudget)
        resetAt = try? c.decodeIfPresent(String.self, forKey: .resetAt)
        paygEnabled = try? c.decodeIfPresent(Bool.self, forKey: .paygEnabled)
        currency = try? c.decodeIfPresent(String.self, forKey: .currency)
        if let rawWindows = try? c.decodeIfPresent([LossyMistralVibeWindow].self, forKey: .windows) {
            windows = rawWindows.compactMap(\.value)
        } else {
            windows = []
        }
    }
}

struct MistralVibeBudgetResponse: Decodable, Equatable {
    let vibeBudget: MistralVibeBudgetDetail?

    private enum CodingKeys: String, CodingKey {
        case vibeBudget = "vibe_budget"
    }

    init(vibeBudget: MistralVibeBudgetDetail? = nil) {
        self.vibeBudget = vibeBudget
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vibeBudget = try? c.decodeIfPresent(MistralVibeBudgetDetail.self, forKey: .vibeBudget)
    }
}

struct MistralVibeReading: Equatable {
    let budget: MistralVibeBudgetResponse
    let subscription: MistralVibeSubscriptionResponse?
}
