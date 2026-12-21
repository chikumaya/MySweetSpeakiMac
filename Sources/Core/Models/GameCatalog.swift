import Foundation

public struct AssetVariation: Codable, Equatable {
    public var imagefile: String?
    public var soundfile: String?
    public var soundSequence: [String]?
    public var loopSound: Bool?
    public var actionDuration: Double?
    public var text: String?
    public var movePattern: String?
    public var pitch: Double?
}

public struct SummonNPCConfig: Codable, Equatable {
    public var npcType: String
    public var duration: Double?
    public var offsetX: Double?
    public var offsetY: Double?
}

public struct ItemTransformConfig: Codable, Equatable {
    public var isAdult: String?
    public var nextId: String?
    public var duration: Double

    public init(isAdult: String? = nil, nextId: String? = nil, duration: Double) {
        self.isAdult = isAdult
        self.nextId = nextId
        self.duration = duration
    }

    private enum CodingKeys: String, CodingKey {
        case isAdult, nextId, duration
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.nextId = try container.decodeIfPresent(String.self, forKey: .nextId)
        self.duration = try container.decode(Double.self, forKey: .duration)
        if let str = try? container.decodeIfPresent(String.self, forKey: .isAdult) {
            self.isAdult = str
        } else if let boolVal = try? container.decodeIfPresent(Bool.self, forKey: .isAdult), boolVal {
            self.isAdult = "speaki"
        } else {
            self.isAdult = nil
        }
    }
}

public struct ItemDefinition: Codable, Equatable {
    public var name: String
    public var imagefile: String?
    public var soundfile: String?
    public var pitch: Double?
    public var text: String?
    public var size: Double?
    public var type: String?
    public var showInMenu: Bool?
    public var isLockedItem: Bool?
    public var isFood: Bool?
    public var ignoreReaction: Bool?
    public var nutrition: Double?
    public var durability: Int?
    public var friendshipChange: Double?
    public var moodGain: Double?
    public var moodLoss: Double?
    public var forcedEmotion: String?
    public var reloadTime: Double?
    public var lifespan: Double?
    public var transformOnDrop: String?
    public var unlockDesc: String?
    public var unlockPrice: Int?
    public var transform: ItemTransformConfig?
    public var summonNPC: SummonNPCConfig?
}

public struct UnlockDefinition: Codable, Equatable {
    public var name: String
    public var price: Int
    public var desc: String
}

public struct JobDefinition: Codable, Equatable {
    public var name: String
    public var imagefile: String
    public var size: Double
    public var showInMenu: Bool?
    public var npcType: String
}

public struct MessageBuckets: Codable, Equatable {
    public var low: [String]?
    public var high: [String]?
}

public struct MessageDefaultMoods: Codable, Equatable {
    public var sad: [String]?
    public var normal: [String]?
    public var happy: [String]?
}

public struct StateMessageCategory: Codable, Equatable {
    public var hunger: MessageBuckets?
    public var friendship: MessageBuckets?
    public var `default`: MessageDefaultMoods?
}

public struct SocialMessageTemplate: Codable, Equatable {
    public var initiator: [String]?
    public var target: [String]?

    public init(from decoder: Decoder) throws {
        if let singleArray = try? decoder.singleValueContainer().decode([String].self) {
            self.initiator = singleArray
            self.target = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.initiator = try container.decodeIfPresent([String].self, forKey: .initiator)
        self.target = try container.decodeIfPresent([String].self, forKey: .target)
    }

    private enum CodingKeys: String, CodingKey {
        case initiator, target
    }
}

public struct UserInteractionMessages: Codable, Equatable {
    public var isPetting: [String]?
    public var isHit: [String]?
}

public struct CharacterMessages: Codable, Equatable {
    public var IDLE: StateMessageCategory?
    public var WALKING: StateMessageCategory?
    public var GIFT_LEAVING: [String]?
    public var GIFT_RETURNING: [String]?
    public var USER_INTERACTING: UserInteractionMessages?
    public var ITEM_ACTION: [String: [String]]?
    public var GAME_REACTION: [String: SocialMessageTemplate]?
}

/// game_catalog.json 全体を保持するカタログ
public final class GameCatalog: Codable {
    // [charType][category(mood|performance)][emotionOrTarget][action] -> [AssetVariation]
    public let assets: [String: [String: [String: [String: [AssetVariation]]]]]
    public let items: [String: ItemDefinition]
    public let unlockData: [String: UnlockDefinition]
    public let jobs: [String: JobDefinition]
    public let brokenHobagiSounds: [String]
    public let messages: [String: CharacterMessages]

    public init(
        assets: [String: [String: [String: [String: [AssetVariation]]]]] = [:],
        items: [String: ItemDefinition] = [:],
        unlockData: [String: UnlockDefinition] = [:],
        jobs: [String: JobDefinition] = [:],
        brokenHobagiSounds: [String] = [],
        messages: [String: CharacterMessages] = [:]
    ) {
        self.assets = assets
        self.items = items
        self.unlockData = unlockData
        self.jobs = jobs
        self.brokenHobagiSounds = brokenHobagiSounds
        self.messages = messages
    }

    public static func load(from url: URL) throws -> GameCatalog {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(GameCatalog.self, from: data)
    }

    public static func loadBundledOrWorkspace() throws -> GameCatalog {
        if let bundled = Bundle.main.url(forResource: "game_catalog", withExtension: "json") {
            return try load(from: bundled)
        }
        let localURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/game_catalog.json")
        if FileManager.default.fileExists(atPath: localURL.path) {
            return try load(from: localURL)
        }
        let fallbackURL = URL(fileURLWithPath: "/Users/voodoorage/.gemini/antigravity/scratch/MySweetSpeakiMac/Resources/game_catalog.json")
        return try load(from: fallbackURL)
    }

    public func variations(charType: String, category: String, emotionOrTarget: String, action: String) -> [AssetVariation]? {
        assets[charType]?[category]?[emotionOrTarget]?[action]
    }

    /// すべての音声ファイル名一覧（事前ロード用）
    public func allSoundFiles() -> [String] {
        var set = Set<String>(["慟哭.mp3"])
        for (_, categories) in assets {
            for (_, targets) in categories {
                for (_, actions) in targets {
                    for (_, vars) in actions {
                        for v in vars {
                            if let s = v.soundfile, !s.isEmpty { set.insert(s) }
                            if let seq = v.soundSequence {
                                for s in seq where !s.isEmpty { set.insert(s) }
                            }
                        }
                    }
                }
            }
        }
        for (_, item) in items {
            if let s = item.soundfile, !s.isEmpty { set.insert(s) }
        }
        for s in brokenHobagiSounds where !s.isEmpty { set.insert(s) }
        return Array(set).sorted()
    }

    /// すべての画像ファイル名一覧
    public func allImageFiles() -> [String] {
        var set = Set<String>([
            "gift.png", "hideout.png", "icon_sun.png", "icon_heart.png",
            "icon_stomach.png", "icon_prastic.png", "icon_unlock.png", "item_pumpkin.png"
        ])
        for (_, categories) in assets {
            for (_, targets) in categories {
                for (_, actions) in targets {
                    for (_, vars) in actions {
                        for v in vars {
                            if let img = v.imagefile, !img.isEmpty { set.insert(img) }
                        }
                    }
                }
            }
        }
        for (_, item) in items {
            if let img = item.imagefile, !img.isEmpty { set.insert(img) }
        }
        for (_, job) in jobs {
            if !job.imagefile.isEmpty { set.insert(job.imagefile) }
        }
        return Array(set).sorted()
    }
}
