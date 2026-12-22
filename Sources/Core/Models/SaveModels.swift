import Foundation

public struct GameUnlocks: Codable, Equatable {
    public var feeder: Bool = false
    public var hungerDecayLv: Int = 0
    public var affectionDecayLv: Int = 0
    public var autoReceive: Bool = false
    public var mocaronUnlocked: Bool = false
    public var reloadReductionLv: Int = 0
    public var growthStop: Bool = false
    public var uninse: Bool = false
    public var chickenspeaki: Bool = false
    public var sheepspeaki: Bool = false
    public var poemervivi: Bool = false
    public var hobagispeaki: Bool = false
    public var itemUnlocks: [String: Bool] = [:]

    public init() {}
}

public struct GameFeatureSettings: Codable, Equatable {
    public var feederEnabled: Bool = false
    public var autoReceiveEnabled: Bool = false
    public var growthStopEnabled: Bool = false
    public var uninseEnabled: Bool = false
    public var chickenspeakiEnabled: Bool = false
    public var sheepspeakiEnabled: Bool = false
    public var poemerviviEnabled: Bool = false
    public var hobagispeakiEnabled: Bool = false

    public init() {}

    public func isNPCEnabled(_ npcKey: String) -> Bool {
        switch npcKey {
        case "uninse": return uninseEnabled
        case "chickenspeaki": return chickenspeakiEnabled
        case "sheepspeaki": return sheepspeakiEnabled
        case "poemervivi": return poemerviviEnabled
        case "hobagispeaki": return hobagispeakiEnabled
        default: return false
        }
    }

    public mutating func setNPCEnabled(_ npcKey: String, _ enabled: Bool) {
        switch npcKey {
        case "uninse": uninseEnabled = enabled
        case "chickenspeaki": chickenspeakiEnabled = enabled
        case "sheepspeaki": sheepspeakiEnabled = enabled
        case "poemervivi": poemerviviEnabled = enabled
        case "hobagispeaki": hobagispeakiEnabled = enabled
        default: break
        }
    }
}

public struct SavedSpeakiRecord: Codable, Equatable {
    public var id: Int
    public var characterType: String
    public var name: String
    public var x: Double
    public var y: Double
    public var facingLeft: Bool
    public var friendship: Double
    public var hunger: Double
    public var mood: Double
    public var baseSize: Double
    public var sizeScale: Double
    public var voicePitch: Double
    public var speed: Double
    public var idleGrowthMs: Double
    public var growthMs: Double
}

public struct SavedNPCPosition: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var sizeScale: Double
}

public struct SavedItemRecord: Codable, Equatable {
    public var id: String
    public var type: String
    public var x: Double
    public var y: Double
    public var durability: Int
    public var maxDurability: Int
    public var isInitialGift: Bool
    public var elapsedMs: Double
    public var sizeScale: Double?
}

public struct SaveSnapshot: Codable, Equatable {
    public static let currentVersion = 1

    public var version: Int = SaveSnapshot.currentVersion
    public var savedAtEpochMs: Double
    public var gameMode: GameMode
    public var plastics: Int
    public var happiness: Double
    public var maxHappiness: Double
    public var isGameCleared: Bool
    public var globalCharScale: Double
    public var globalNPCItemScale: Double? = nil
    public var overlapSettings: OverlapSettings
    public var chatGain: Int
    public var chatFrequency: Double
    public var nextCharId: Int
    public var speakiCount: Int
    public var highlightedCharId: Int?
    public var unlocks: GameUnlocks
    public var settings: GameFeatureSettings
    public var speakis: [SavedSpeakiRecord]
    public var npcPositions: [String: SavedNPCPosition]
    public var placedItems: [SavedItemRecord]
    public var playtestConfig: PlaytestConfig? = nil
    public var totalDeathCount: Int? = nil
    public var npcNeedsPlasticResummon: [String]? = nil
}

public struct SaveSummary: Equatable {
    public let modeTitle: String
    public let speakiCount: Int
    public let plastics: Int
    public let happinessPct: Int
    public let savedAt: Date
}
