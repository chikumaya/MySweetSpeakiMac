import Foundation

/// NPC が回数上限などで帰宅した後の再登場ルール
public enum NPCReturnPolicy: String, Codable, CaseIterable {
    case autoCooldown
    case manualRecall
    case plasticResummon

    public var label: String {
        switch self {
        case .autoCooldown: return "自動復帰"
        case .manualRecall: return "手動再呼出"
        case .plasticResummon: return "プラ消費"
        }
    }
}

/// アルファ・ベータテスト用のライブ調整パラメータ一式
public struct PlaytestConfig: Codable, Equatable {
    // 1. 育成・給餌・減衰
    public var feederHungerThreshold: Double = 30.0
    public var hungerDecayActiveLv: Int? = nil
    public var affectionDecayActiveLv: Int? = nil
    public var reloadReductionActiveLv: Int? = nil
    public var allowUnrestrictedLevelTuning: Bool = true

    // 2. 永続アイテム・NPC消費
    public var permanentItemMaxUses: Int = 0
    public var feederMaxActions: Int = 0
    public var helperNPCMaxActions: Int = 0
    public var npcReturnPolicy: NPCReturnPolicy = .autoCooldown
    public var npcReturnCooldownSec: Double = 30.0
    public var npcResummonPlasticCost: Int = 1

    // 3. 反復抑制・非単調化・自律ゆらぎ
    public var antiRepeatMemory: Int = 2
    public var itemBoredomCooldownSec: Double = 20.0
    public var itemBoredomPenalty: Double = 0.75
    public var wanderingItemInterestChance: Double = 0.20
    public var itemReactionRangeScale: Double = 1.0
    public var foodReactionRadius: Double = 500.0
    public var idleWaitMinSec: Double = 1.0
    public var idleWaitMaxSec: Double = 5.0

    // 4. 死の重み（周囲への悲嘆ショック）
    public var griefShockEnabled: Bool = true
    public var griefShockRadius: Double = 450.0
    public var griefMoodLoss: Double = 18.0
    public var griefFriendshipLoss: Double = 8.0
    public var griefSadDurationSec: Double = 15.0

    public static let `default` = PlaytestConfig()

    public init(
        feederHungerThreshold: Double = 30.0,
        hungerDecayActiveLv: Int? = nil,
        affectionDecayActiveLv: Int? = nil,
        reloadReductionActiveLv: Int? = nil,
        allowUnrestrictedLevelTuning: Bool = true,
        permanentItemMaxUses: Int = 0,
        feederMaxActions: Int = 0,
        helperNPCMaxActions: Int = 0,
        npcReturnPolicy: NPCReturnPolicy = .autoCooldown,
        npcReturnCooldownSec: Double = 30.0,
        npcResummonPlasticCost: Int = 1,
        antiRepeatMemory: Int = 2,
        itemBoredomCooldownSec: Double = 20.0,
        itemBoredomPenalty: Double = 0.75,
        wanderingItemInterestChance: Double = 0.20,
        itemReactionRangeScale: Double = 1.0,
        foodReactionRadius: Double = 500.0,
        idleWaitMinSec: Double = 1.0,
        idleWaitMaxSec: Double = 5.0,
        griefShockEnabled: Bool = true,
        griefShockRadius: Double = 450.0,
        griefMoodLoss: Double = 18.0,
        griefFriendshipLoss: Double = 8.0,
        griefSadDurationSec: Double = 15.0
    ) {
        self.feederHungerThreshold = feederHungerThreshold
        self.hungerDecayActiveLv = hungerDecayActiveLv
        self.affectionDecayActiveLv = affectionDecayActiveLv
        self.reloadReductionActiveLv = reloadReductionActiveLv
        self.allowUnrestrictedLevelTuning = allowUnrestrictedLevelTuning
        self.permanentItemMaxUses = permanentItemMaxUses
        self.feederMaxActions = feederMaxActions
        self.helperNPCMaxActions = helperNPCMaxActions
        self.npcReturnPolicy = npcReturnPolicy
        self.npcReturnCooldownSec = npcReturnCooldownSec
        self.npcResummonPlasticCost = npcResummonPlasticCost
        self.antiRepeatMemory = antiRepeatMemory
        self.itemBoredomCooldownSec = itemBoredomCooldownSec
        self.itemBoredomPenalty = itemBoredomPenalty
        self.wanderingItemInterestChance = wanderingItemInterestChance
        self.itemReactionRangeScale = itemReactionRangeScale
        self.foodReactionRadius = foodReactionRadius
        self.idleWaitMinSec = idleWaitMinSec
        self.idleWaitMaxSec = idleWaitMaxSec
        self.griefShockEnabled = griefShockEnabled
        self.griefShockRadius = griefShockRadius
        self.griefMoodLoss = griefMoodLoss
        self.griefFriendshipLoss = griefFriendshipLoss
        self.griefSadDurationSec = griefSadDurationSec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PlaytestConfig.default
        self.feederHungerThreshold = try c.decodeIfPresent(Double.self, forKey: .feederHungerThreshold) ?? d.feederHungerThreshold
        self.hungerDecayActiveLv = try c.decodeIfPresent(Int.self, forKey: .hungerDecayActiveLv)
        self.affectionDecayActiveLv = try c.decodeIfPresent(Int.self, forKey: .affectionDecayActiveLv)
        self.reloadReductionActiveLv = try c.decodeIfPresent(Int.self, forKey: .reloadReductionActiveLv)
        self.allowUnrestrictedLevelTuning = try c.decodeIfPresent(Bool.self, forKey: .allowUnrestrictedLevelTuning) ?? d.allowUnrestrictedLevelTuning
        self.permanentItemMaxUses = try c.decodeIfPresent(Int.self, forKey: .permanentItemMaxUses) ?? d.permanentItemMaxUses
        self.feederMaxActions = try c.decodeIfPresent(Int.self, forKey: .feederMaxActions) ?? d.feederMaxActions
        self.helperNPCMaxActions = try c.decodeIfPresent(Int.self, forKey: .helperNPCMaxActions) ?? d.helperNPCMaxActions
        self.npcReturnPolicy = try c.decodeIfPresent(NPCReturnPolicy.self, forKey: .npcReturnPolicy) ?? d.npcReturnPolicy
        self.npcReturnCooldownSec = try c.decodeIfPresent(Double.self, forKey: .npcReturnCooldownSec) ?? d.npcReturnCooldownSec
        self.npcResummonPlasticCost = try c.decodeIfPresent(Int.self, forKey: .npcResummonPlasticCost) ?? d.npcResummonPlasticCost
        self.antiRepeatMemory = try c.decodeIfPresent(Int.self, forKey: .antiRepeatMemory) ?? d.antiRepeatMemory
        self.itemBoredomCooldownSec = try c.decodeIfPresent(Double.self, forKey: .itemBoredomCooldownSec) ?? d.itemBoredomCooldownSec
        self.itemBoredomPenalty = try c.decodeIfPresent(Double.self, forKey: .itemBoredomPenalty) ?? d.itemBoredomPenalty
        self.wanderingItemInterestChance = try c.decodeIfPresent(Double.self, forKey: .wanderingItemInterestChance) ?? d.wanderingItemInterestChance
        self.itemReactionRangeScale = try c.decodeIfPresent(Double.self, forKey: .itemReactionRangeScale) ?? d.itemReactionRangeScale
        self.foodReactionRadius = try c.decodeIfPresent(Double.self, forKey: .foodReactionRadius) ?? d.foodReactionRadius
        self.idleWaitMinSec = try c.decodeIfPresent(Double.self, forKey: .idleWaitMinSec) ?? d.idleWaitMinSec
        self.idleWaitMaxSec = try c.decodeIfPresent(Double.self, forKey: .idleWaitMaxSec) ?? d.idleWaitMaxSec
        self.griefShockEnabled = try c.decodeIfPresent(Bool.self, forKey: .griefShockEnabled) ?? d.griefShockEnabled
        self.griefShockRadius = try c.decodeIfPresent(Double.self, forKey: .griefShockRadius) ?? d.griefShockRadius
        self.griefMoodLoss = try c.decodeIfPresent(Double.self, forKey: .griefMoodLoss) ?? d.griefMoodLoss
        self.griefFriendshipLoss = try c.decodeIfPresent(Double.self, forKey: .griefFriendshipLoss) ?? d.griefFriendshipLoss
        self.griefSadDurationSec = try c.decodeIfPresent(Double.self, forKey: .griefSadDurationSec) ?? d.griefSadDurationSec
    }

    public func sanitized() -> PlaytestConfig {
        func clampD(_ v: Double, _ lo: Double, _ hi: Double, fallback: Double) -> Double {
            let safe = v.isFinite ? v : fallback
            return min(hi, max(lo, safe))
        }
        func clampI(_ v: Int, _ lo: Int, _ hi: Int) -> Int {
            min(hi, max(lo, v))
        }

        var next = self
        next.feederHungerThreshold = clampD(feederHungerThreshold, 5.0, 80.0, fallback: 30.0)
        next.hungerDecayActiveLv = hungerDecayActiveLv.map { clampI($0, 0, 4) }
        next.affectionDecayActiveLv = affectionDecayActiveLv.map { clampI($0, 0, 4) }
        next.reloadReductionActiveLv = reloadReductionActiveLv.map { clampI($0, 0, 20) }

        next.permanentItemMaxUses = clampI(permanentItemMaxUses, 0, 30)
        next.feederMaxActions = clampI(feederMaxActions, 0, 20)
        next.helperNPCMaxActions = clampI(helperNPCMaxActions, 0, 20)
        next.npcReturnCooldownSec = clampD(npcReturnCooldownSec, 5.0, 180.0, fallback: 30.0)
        next.npcResummonPlasticCost = clampI(npcResummonPlasticCost, 1, 5)

        next.antiRepeatMemory = clampI(antiRepeatMemory, 0, 5)
        next.itemBoredomCooldownSec = clampD(itemBoredomCooldownSec, 0.0, 120.0, fallback: 20.0)
        next.itemBoredomPenalty = clampD(itemBoredomPenalty, 0.0, 1.0, fallback: 0.75)
        next.wanderingItemInterestChance = clampD(wanderingItemInterestChance, 0.0, 0.80, fallback: 0.20)
        next.itemReactionRangeScale = clampD(itemReactionRangeScale, 0.4, 2.0, fallback: 1.0)
        next.foodReactionRadius = clampD(foodReactionRadius, 100.0, 2000.0, fallback: 500.0)

        let minWait = clampD(idleWaitMinSec, 0.5, 8.0, fallback: 1.0)
        let maxFloor = max(minWait, 1.0)
        let maxWait = clampD(idleWaitMaxSec, maxFloor, 15.0, fallback: 5.0)
        next.idleWaitMinSec = minWait
        next.idleWaitMaxSec = maxWait

        next.griefShockRadius = clampD(griefShockRadius, 100.0, 2000.0, fallback: 450.0)
        next.griefMoodLoss = clampD(griefMoodLoss, 0.0, 50.0, fallback: 18.0)
        next.griefFriendshipLoss = clampD(griefFriendshipLoss, 0.0, 30.0, fallback: 8.0)
        next.griefSadDurationSec = clampD(griefSadDurationSec, 0.0, 60.0, fallback: 15.0)
        return next
    }
}

/// プレイテスト用の代表バランスプリセット
public enum PlaytestPreset: String, CaseIterable {
    case vanilla
    case aquarium
    case strict

    public var label: String {
        switch self {
        case .vanilla: return "標準"
        case .aquarium: return "観賞魚"
        case .strict: return "シビア"
        }
    }

    public func applied(to current: PlaytestConfig) -> PlaytestConfig {
        switch self {
        case .vanilla:
            return PlaytestConfig(
                feederHungerThreshold: 30.0,
                hungerDecayActiveLv: nil,
                affectionDecayActiveLv: nil,
                reloadReductionActiveLv: nil,
                allowUnrestrictedLevelTuning: current.allowUnrestrictedLevelTuning,
                permanentItemMaxUses: 0,
                feederMaxActions: 0,
                helperNPCMaxActions: 0,
                npcReturnPolicy: .autoCooldown,
                npcReturnCooldownSec: 30.0,
                npcResummonPlasticCost: 1,
                antiRepeatMemory: 2,
                itemBoredomCooldownSec: 0.0,
                itemBoredomPenalty: 0.75,
                wanderingItemInterestChance: 0.20,
                itemReactionRangeScale: 1.0,
                foodReactionRadius: 500.0,
                idleWaitMinSec: 1.0,
                idleWaitMaxSec: 5.0,
                griefShockEnabled: false,
                griefShockRadius: 450.0,
                griefMoodLoss: 18.0,
                griefFriendshipLoss: 8.0,
                griefSadDurationSec: 15.0
            ).sanitized()

        case .aquarium:
            return PlaytestConfig(
                feederHungerThreshold: 35.0,
                hungerDecayActiveLv: current.hungerDecayActiveLv,
                affectionDecayActiveLv: current.affectionDecayActiveLv,
                reloadReductionActiveLv: current.reloadReductionActiveLv,
                allowUnrestrictedLevelTuning: current.allowUnrestrictedLevelTuning,
                permanentItemMaxUses: 8,
                feederMaxActions: 4,
                helperNPCMaxActions: 5,
                npcReturnPolicy: .autoCooldown,
                npcReturnCooldownSec: 35.0,
                npcResummonPlasticCost: 1,
                antiRepeatMemory: 3,
                itemBoredomCooldownSec: 25.0,
                itemBoredomPenalty: 0.80,
                wanderingItemInterestChance: 0.25,
                itemReactionRangeScale: 1.0,
                foodReactionRadius: 500.0,
                idleWaitMinSec: 1.5,
                idleWaitMaxSec: 6.5,
                griefShockEnabled: true,
                griefShockRadius: 500.0,
                griefMoodLoss: 18.0,
                griefFriendshipLoss: 8.0,
                griefSadDurationSec: 15.0
            ).sanitized()

        case .strict:
            return PlaytestConfig(
                feederHungerThreshold: 20.0,
                hungerDecayActiveLv: current.hungerDecayActiveLv,
                affectionDecayActiveLv: current.affectionDecayActiveLv,
                reloadReductionActiveLv: current.reloadReductionActiveLv,
                allowUnrestrictedLevelTuning: current.allowUnrestrictedLevelTuning,
                permanentItemMaxUses: 5,
                feederMaxActions: 3,
                helperNPCMaxActions: 3,
                npcReturnPolicy: .plasticResummon,
                npcReturnCooldownSec: 45.0,
                npcResummonPlasticCost: 1,
                antiRepeatMemory: 3,
                itemBoredomCooldownSec: 35.0,
                itemBoredomPenalty: 0.90,
                wanderingItemInterestChance: 0.22,
                itemReactionRangeScale: 1.0,
                foodReactionRadius: 500.0,
                idleWaitMinSec: 1.0,
                idleWaitMaxSec: 5.0,
                griefShockEnabled: true,
                griefShockRadius: 900.0,
                griefMoodLoss: 28.0,
                griefFriendshipLoss: 14.0,
                griefSadDurationSec: 25.0
            ).sanitized()
        }
    }
}
