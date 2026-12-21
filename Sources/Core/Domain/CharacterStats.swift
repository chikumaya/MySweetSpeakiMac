import Foundation

/// 時限付きの機嫌（好感度変化率 d(friendship)/dt）修飾子
public struct MoodModifier: Equatable {
    public var source: String
    public var ratePerSec: Double
    public var remainingSec: Double
    public var minFriendship: Double

    public init(source: String, ratePerSec: Double, remainingSec: Double, minFriendship: Double = GameConstants.naturalDecayMin) {
        self.source = source
        self.ratePerSec = ratePerSec
        self.remainingSec = remainingSec
        self.minFriendship = minFriendship
    }
}

/// ステータス自然減少ポリシー（大人/子供・赤ちゃん・NPC で戦略を分離）
public protocol StatDecayPolicy: AnyObject {
    var hasHunger: Bool { get }
    var hasEmotion: Bool { get }
    var hasFriendshipDecay: Bool { get }

    func hungerDecayRatePerSecond(mood: Double, hungerDecayLv: Int) -> Double
    func baselineMoodRate(affectionDecayLv: Int, hasMasterStatue: Bool) -> Double
    func applyNaturalDecay(stats: CharacterStats, dtMs: Double, affectionDecayLv: Int, hasMasterStatue: Bool)
}

public final class AdultOrChildDecayPolicy: StatDecayPolicy {
    public let hasHunger = true
    public let hasEmotion = true
    public let hasFriendshipDecay = true

    public init() {}

    public func hungerDecayRatePerSecond(mood: Double, hungerDecayLv: Int) -> Double {
        let mitigation = 2.0 / (2.0 + Double(max(0, hungerDecayLv)))
        return GameConstants.baseHungerDecayPerSec * mitigation
    }

    public func baselineMoodRate(affectionDecayLv: Int, hasMasterStatue: Bool) -> Double {
        guard !hasMasterStatue else { return 0.0 }
        let mitigation = 2.0 / (2.0 + Double(max(0, affectionDecayLv)))
        return GameConstants.defaultBaselineMood * mitigation
    }

    public func applyNaturalDecay(stats: CharacterStats, dtMs: Double, affectionDecayLv: Int, hasMasterStatue: Bool) {
        let base = baselineMoodRate(affectionDecayLv: affectionDecayLv, hasMasterStatue: hasMasterStatue)
        stats.integrateMood(dtMs: dtMs, baselineRate: base, isHungry: false, isPetting: false, chatGainPerSec: 0.0)
    }
}

public final class BabyDecayPolicy: StatDecayPolicy {
    public let hasHunger = false
    public let hasEmotion = true
    public let hasFriendshipDecay = false // 赤ちゃんスピキは好感度が自然減少しない

    public init() {}

    public func hungerDecayRatePerSecond(mood: Double, hungerDecayLv: Int) -> Double { 0 }

    public func baselineMoodRate(affectionDecayLv: Int, hasMasterStatue: Bool) -> Double { 0.0 }

    public func applyNaturalDecay(stats: CharacterStats, dtMs: Double, affectionDecayLv: Int, hasMasterStatue: Bool) {
        stats.integrateMood(dtMs: dtMs, baselineRate: 0.0, isHungry: false, isPetting: false, chatGainPerSec: 0.0)
    }
}

public final class NPCDecayPolicy: StatDecayPolicy {
    public let hasHunger = false
    public let hasEmotion = false
    public let hasFriendshipDecay = false

    public init() {}

    public func hungerDecayRatePerSecond(mood: Double, hungerDecayLv: Int) -> Double { 0 }

    public func baselineMoodRate(affectionDecayLv: Int, hasMasterStatue: Bool) -> Double { 0.0 }

    public func applyNaturalDecay(stats: CharacterStats, dtMs: Double, affectionDecayLv: Int, hasMasterStatue: Bool) {
        // NPC は感情・空腹減衰の対象外
    }
}

/// キャラクターのステータスとスケール計算を担うモデル
public final class CharacterStats {
    public var friendship: Double
    public var hunger: Double
    public var mood: Double
    public var moodModifiers: [MoodModifier] = []
    public var baseSize: Double
    public var sizeScale: Double
    public var voicePitch: Double
    public var deathProgress: Double = 0.0

    public var scaledSize: Double {
        (baseSize * sizeScale).rounded()
    }

    public var hitRadius: Double {
        scaledSize * 0.6
    }

    public init(
        friendship: Double = 0,
        hunger: Double = 50,
        mood: Double = GameConstants.defaultBaselineMood,
        baseSize: Double = 160,
        sizeScale: Double = 1.0,
        voicePitch: Double = 1.0
    ) {
        self.friendship = min(GameConstants.friendshipMax, max(GameConstants.friendshipMin, friendship))
        self.hunger = min(100, max(0, hunger))
        self.mood = min(GameConstants.moodMax, max(GameConstants.moodMin, mood))
        self.baseSize = max(10, baseSize)
        self.sizeScale = GameConstants.clampScale(sizeScale)
        self.voicePitch = max(0.2, voicePitch)
    }

    public func changeMood(_ amount: Double) {
        mood = min(GameConstants.moodMax, max(GameConstants.moodMin, mood + amount))
    }

    public func changeFriendship(_ amount: Double) {
        friendship = min(GameConstants.friendshipMax, max(GameConstants.friendshipMin, friendship + amount))
    }

    public func addMoodModifier(
        source: String,
        ratePerSec: Double,
        durationSec: Double,
        minFriendship: Double = GameConstants.naturalDecayMin
    ) {
        guard ratePerSec.isFinite, durationSec.isFinite, durationSec > 0, ratePerSec != 0 else { return }
        moodModifiers.append(MoodModifier(
            source: source,
            ratePerSec: ratePerSec,
            remainingSec: durationSec,
            minFriendship: minFriendship
        ))
    }

    /// 現在のアクティブ修飾子と持続状態から瞬間の機嫌（d(friendship)/dt）を算出する
    public func computeCurrentMood(
        baselineRate: Double,
        isHungry: Bool,
        isPetting: Bool,
        chatGainPerSec: Double
    ) -> Double {
        var total = 0.0
        var hasActive = false

        if isHungry {
            total += GameConstants.hungryMoodRate
            hasActive = true
        }
        if isPetting {
            total += GameConstants.pettingMoodRate
            hasActive = true
        }
        if chatGainPerSec > 0 {
            total += chatGainPerSec
            hasActive = true
        }
        for mod in moodModifiers where mod.remainingSec > 1e-9 {
            total += mod.ratePerSec
            hasActive = true
        }

        let raw = hasActive ? total : baselineRate
        return min(GameConstants.moodMax, max(GameConstants.moodMin, raw))
    }

    /// 機嫌を時間積分して好感度へ反映し、残り修飾子から最新の機嫌値を更新する
    public func integrateMood(
        dtMs: Double,
        baselineRate: Double,
        isHungry: Bool,
        isPetting: Bool,
        chatGainPerSec: Double
    ) {
        let dtSec = max(0.0, dtMs / 1000.0)
        guard dtSec > 0 else {
            mood = computeCurrentMood(
                baselineRate: baselineRate,
                isHungry: isHungry,
                isPetting: isPetting,
                chatGainPerSec: chatGainPerSec
            )
            return
        }

        var posDelta = 0.0
        var negFloor40Delta = 0.0
        var negFloor50Delta = 0.0

        func accumulate(rate: Double, sec: Double, minFriendship: Double) {
            let delta = rate * sec
            if delta > 0 {
                posDelta += delta
            } else if delta < 0 {
                if minFriendship < GameConstants.naturalDecayMin - 1e-6 {
                    negFloor50Delta += delta
                } else {
                    negFloor40Delta += delta
                }
            }
        }

        var maxTimedEffSec = 0.0
        if !moodModifiers.isEmpty {
            var remaining: [MoodModifier] = []
            remaining.reserveCapacity(moodModifiers.count)
            for var mod in moodModifiers {
                if mod.remainingSec > 1e-9 {
                    let effSec = min(dtSec, mod.remainingSec)
                    if effSec > maxTimedEffSec { maxTimedEffSec = effSec }
                    accumulate(rate: mod.ratePerSec, sec: effSec, minFriendship: mod.minFriendship)
                    mod.remainingSec -= dtSec
                    if mod.remainingSec > 1e-9 {
                        remaining.append(mod)
                    }
                }
            }
            moodModifiers = remaining
        }

        var hasSustained = false
        if isHungry {
            hasSustained = true
            accumulate(rate: GameConstants.hungryMoodRate, sec: dtSec, minFriendship: GameConstants.friendshipMin)
        }
        if isPetting {
            hasSustained = true
            accumulate(rate: GameConstants.pettingMoodRate, sec: dtSec, minFriendship: GameConstants.naturalDecayMin)
        }
        if chatGainPerSec > 0 {
            hasSustained = true
            accumulate(rate: chatGainPerSec, sec: dtSec, minFriendship: GameConstants.naturalDecayMin)
        }

        let coveredSec = hasSustained ? dtSec : min(dtSec, maxTimedEffSec)
        let baselineSec = max(0.0, dtSec - coveredSec)
        if baselineSec > 1e-9 && baselineRate != 0 {
            accumulate(rate: baselineRate, sec: baselineSec, minFriendship: GameConstants.naturalDecayMin)
        }

        if posDelta > 0 {
            friendship = min(GameConstants.friendshipMax, friendship + posDelta)
        }
        if negFloor40Delta < 0 && friendship > GameConstants.naturalDecayMin {
            friendship = max(GameConstants.naturalDecayMin, friendship + negFloor40Delta)
        }
        if negFloor50Delta < 0 {
            friendship = max(GameConstants.friendshipMin, friendship + negFloor50Delta)
        }

        mood = computeCurrentMood(
            baselineRate: baselineRate,
            isHungry: isHungry,
            isPetting: isPetting,
            chatGainPerSec: chatGainPerSec
        )
    }

    public func emotionForCurrentMood() -> EmotionKind {
        if mood > GameConstants.moodHappyThreshold {
            return .happy
        } else if mood < GameConstants.moodSadThreshold {
            return .sad
        } else {
            return .normal
        }
    }

    public func setScale(_ scale: Double) -> Double {
        sizeScale = GameConstants.clampScale(scale, fallback: sizeScale)
        return sizeScale
    }

    public func itemReactionRange(baseRange: Double = 500.0) -> Double {
        baseRange * sizeScale
    }
}
