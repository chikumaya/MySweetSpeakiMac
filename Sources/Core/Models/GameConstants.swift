import Foundation

/// キャラクターの行動状態
public enum CharacterState: String, Codable, CaseIterable {
    case idle
    case walking
    case giftLeaving = "gift_leaving"
    case giftSearching = "gift_searching"
    case giftReturning = "gift_returning"
    case giftWaitForUserReaction = "gift_wait_for_user_reaction"
    case giftReaction = "gift_reaction"
    case giftTimeout = "gift_timeout"
    case itemApproaching = "item_approaching"
    case itemAction = "item_action"
    case userInteracting = "user_interacting"
    case gameApproaching = "game_approaching"
    case gameReaction = "game_reaction"
    case abilityAction = "ability_action"
    case dying

    public var isSocial: Bool {
        self == .gameApproaching || self == .gameReaction
    }

    public var isGiftEvent: Bool {
        switch self {
        case .giftLeaving, .giftSearching, .giftReturning,
             .giftWaitForUserReaction, .giftReaction, .giftTimeout:
            return true
        default:
            return false
        }
    }
}

/// キャラクターの種別
public enum CharacterKind: String, Codable, CaseIterable {
    case speaki
    case child
    case baby
    case posher
    case ashur
    case uninse
    case chickenspeaki
    case sheepspeaki
    case poemervivi
    case hobagispeaki
    case vibinggabia

    public var isPlayable: Bool {
        self == .speaki || self == .child || self == .baby
    }

    public var isOverlapTarget: Bool {
        self == .speaki || self == .child || self == .baby
    }

    public static let persistentNPCs: [CharacterKind] = [
        .uninse, .chickenspeaki, .sheepspeaki, .poemervivi, .hobagispeaki
    ]
}

public enum EmotionKind: String, Codable {
    case normal
    case happy
    case sad
}

public enum GameMode: String, Codable {
    case relaxed
    case challenge

    public var displayTitle: String {
        self == .challenge ? "チャレンジモード" : "のんびり育成モード"
    }
}

public struct OverlapSettings: Codable, Equatable {
    public var minDistanceRatio: Double
    public var pushStrength: Double
    public var verticalRatio: Double

    public static let `default` = OverlapSettings(minDistanceRatio: 0.55, pushStrength: 0.35, verticalRatio: 0.75)

    public init(minDistanceRatio: Double = 0.55, pushStrength: Double = 0.35, verticalRatio: Double = 0.75) {
        self.minDistanceRatio = minDistanceRatio
        self.pushStrength = pushStrength
        self.verticalRatio = verticalRatio
    }

    public func sanitized() -> OverlapSettings {
        func clamp(_ value: Double, min lo: Double, max hi: Double, fallback: Double) -> Double {
            let v = value.isFinite ? value : fallback
            let rounded = (v * 1000.0).rounded() / 1000.0
            return Swift.min(hi, Swift.max(lo, rounded))
        }
        return OverlapSettings(
            minDistanceRatio: clamp(minDistanceRatio, min: 0.0, max: 1.0, fallback: 0.55),
            pushStrength: clamp(pushStrength, min: 0.05, max: 1.0, fallback: 0.35),
            verticalRatio: clamp(verticalRatio, min: 0.3, max: 1.0, fallback: 0.75)
        )
    }
}

public enum OverlapPreset: String, CaseIterable {
    case off
    case soft
    case `default`
    case strict

    public var label: String {
        switch self {
        case .off: return "無制限"
        case .soft: return "ゆるめ"
        case .default: return "標準"
        case .strict: return "しっかり"
        }
    }

    public var settings: OverlapSettings {
        switch self {
        case .off: return OverlapSettings(minDistanceRatio: 0.0, pushStrength: 0.35, verticalRatio: 0.75)
        case .soft: return OverlapSettings(minDistanceRatio: 0.40, pushStrength: 0.20, verticalRatio: 0.65)
        case .default: return .default
        case .strict: return OverlapSettings(minDistanceRatio: 0.85, pushStrength: 0.70, verticalRatio: 0.90)
        }
    }
}

public enum ChatFreqPreset: String, CaseIterable {
    case off
    case low
    case `default`
    case high
    case max

    public var label: String {
        switch self {
        case .off: return "オフ"
        case .low: return "控えめ"
        case .default: return "標準"
        case .high: return "多い"
        case .max: return "超頻繁"
        }
    }

    public var multiplier: Double {
        switch self {
        case .off: return 0.0
        case .low: return 0.5
        case .default: return 1.0
        case .high: return 2.5
        case .max: return 5.0
        }
    }
}

public enum GameConstants {
    public static let charMinScale: Double = 1.0
    public static let charMaxScale: Double = 4.0
    public static let wimpleItemIDs: Set<String> = ["Wimple", "DeathWimple"]

    public static let naturalDecayMin: Double = -40.0
    public static let friendshipMin: Double = -50.0
    public static let friendshipMax: Double = 50.0
    public static let moodMin: Double = -20.0
    public static let moodMax: Double = 20.0
    public static let despairThreshold: Double = -49.5
    public static let fearfulThreshold: Double = -31.0
    public static let criticalWailHungerThreshold: Double = 2.0
    public static let criticalWailFriendshipThreshold: Double = -48.0
    public static let criticalWailHungerRearm: Double = 5.0
    public static let criticalWailFriendshipRearm: Double = -45.0

    // 機嫌（好感度の時間微分 d(friendship)/dt）関連定数
    public static let defaultBaselineMood: Double = -0.5
    public static let hungryThreshold: Double = 30.0
    public static let hungryMoodRate: Double = -1.0
    public static let slapMoodRate: Double = -2.5
    public static let slapMoodDurationSec: Double = 2.0
    public static let friendNPCMoodRate: Double = 2.5
    public static let friendNPCMoodDurationSec: Double = 2.0
    public static let pettingMoodRate: Double = 1.0
    public static let allyDeathMoodRate: Double = -2.5
    public static let itemMissingMoodRate: Double = -1.0
    public static let itemMissingMoodDurationSec: Double = 2.0
    public static let moodHappyThreshold: Double = 0.01
    public static let moodSadThreshold: Double = -0.55
    public static let baseHungerDecayPerSec: Double = 0.5

    public static let chatMinDurationSec: Double = 6.0
    public static let chatMaxDurationSec: Double = 20.0
    public static let chatTickIntervalSec: Double = 2.0
    public static let chatGainMin: Int = 1
    public static let chatGainMax: Int = 10
    public static let chatGainDefault: Int = 1

    public static let chatFreqMin: Double = 0.0
    public static let chatFreqMax: Double = 5.0
    public static let chatFreqDefault: Double = 1.0

    public static let defaultRoomWidth: Double = 1024.0
    public static let defaultRoomHeight: Double = 800.0
    public static let hideoutPosition = LogicalPoint(x: 60.0, y: 80.0)

    public static let autoSaveIntervalSec: Double = 5.0
    public static let debounceSaveDelaySec: Double = 0.4
    public static let observationRotateIntervalSec: Double = 60.0

    public static func clampScale(_ scale: Double, fallback: Double = 1.0) -> Double {
        let v = scale.isFinite ? scale : fallback
        return min(charMaxScale, max(charMinScale, v))
    }

    public static func sanitizeChatGain(_ raw: Int) -> Int {
        min(chatGainMax, max(chatGainMin, raw))
    }

    public static func sanitizeChatGain(_ raw: Double, fallback: Int = chatGainDefault) -> Int {
        guard raw.isFinite else { return min(chatGainMax, max(chatGainMin, fallback)) }
        return sanitizeChatGain(Int(raw.rounded()))
    }

    public static func sanitizeChatFrequency(_ raw: Double, fallback: Double = chatFreqDefault) -> Double {
        let fb = fallback.isFinite ? fallback : chatFreqDefault
        let v = raw.isFinite ? raw : fb
        let rounded = (v * 100.0).rounded() / 100.0
        return min(chatFreqMax, max(chatFreqMin, rounded))
    }
}

public struct LogicalPoint: Codable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double = 0, y: Double = 0) {
        self.x = x
        self.y = y
    }

    public func distance(to other: LogicalPoint) -> Double {
        hypot(other.x - x, other.y - y)
    }
}
