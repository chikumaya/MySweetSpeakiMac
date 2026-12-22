import Foundation

/// JSONファイルによるオートセーブ・手動即時セーブ・デバウンス保存・復元クラス
public final class SaveService {
    private unowned let world: GameWorld
    public let fileURL: URL

    public private(set) var isRestoring: Bool = false
    public private(set) var lastSavedAt: Date? = nil
    private var autoSaveElapsedMs: Double = 0
    private var pendingDebounceRemainingMs: Double? = nil

    public init(world: GameWorld, fileURL: URL? = nil) {
        self.world = world
        if let custom = fileURL {
            self.fileURL = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.fileURL = appSupport
                .appendingPathComponent("MySweetSpeaki", isDirectory: true)
                .appendingPathComponent("save_v1.json")
        }
    }

    public func update(dtMs: Double) {
        guard world.isGameStarted, !isRestoring, dtMs >= 0 else { return }

        if let deb = pendingDebounceRemainingMs {
            let next = deb - dtMs
            if next <= 0 {
                pendingDebounceRemainingMs = nil
                _ = saveNow()
            } else {
                pendingDebounceRemainingMs = next
            }
        }

        autoSaveElapsedMs += dtMs
        if autoSaveElapsedMs >= GameConstants.autoSaveIntervalSec * 1000.0 {
            autoSaveElapsedMs = 0
            _ = saveNow()
        }
    }

    public func scheduleSave() {
        guard world.isGameStarted, !isRestoring else { return }
        pendingDebounceRemainingMs = GameConstants.debounceSaveDelaySec * 1000.0
    }

    public func serialize() -> SaveSnapshot {
        let nowMs = Date().timeIntervalSince1970 * 1000.0
        let speakis: [SavedSpeakiRecord] = world.characters.compactMap { s in
            guard s.kind.isPlayable, !s.isPendingDeletion, s.state != .dying else { return nil }
            return SavedSpeakiRecord(
                id: s.id,
                characterType: s.characterType,
                name: s.name,
                x: s.pos.x,
                y: s.pos.y,
                facingLeft: s.facingLeft,
                friendship: s.stats.friendship,
                hunger: s.stats.hunger,
                mood: s.stats.mood,
                baseSize: s.stats.baseSize,
                sizeScale: s.stats.sizeScale,
                voicePitch: s.stats.voicePitch,
                speed: s.baseSpeed,
                idleGrowthMs: (s as? BabySpeaki)?.idleGrowthMs ?? 0,
                growthMs: (s as? ChildSpeaki)?.growthMs ?? 0
            )
        }

        var npcPositions: [String: SavedNPCPosition] = [:]
        for s in world.characters where CharacterKind.persistentNPCs.contains(s.kind) && !s.isPendingDeletion && s.state != .dying {
            npcPositions[s.characterType] = SavedNPCPosition(x: s.pos.x, y: s.pos.y, sizeScale: s.stats.sizeScale)
        }

        let placedItems: [SavedItemRecord] = world.items.placedItems.compactMap { it in
            guard !it.id.hasPrefix("NPC_action_"), world.catalog.items[it.id] != nil else { return nil }
            return SavedItemRecord(
                id: it.id,
                type: it.type,
                x: it.pos.x,
                y: it.pos.y,
                durability: it.durability,
                maxDurability: it.maxDurability,
                isInitialGift: it.isInitialGift,
                elapsedMs: it.elapsedMs,
                sizeScale: it.sizeScale
            )
        }

        return SaveSnapshot(
            savedAtEpochMs: nowMs,
            gameMode: world.gameMode,
            plastics: world.plastics,
            happiness: world.happiness,
            maxHappiness: world.maxHappiness,
            isGameCleared: world.isGameCleared,
            globalCharScale: world.globalCharScale,
            globalNPCItemScale: world.globalNPCItemScale,
            overlapSettings: world.overlapSettings.sanitized(),
            chatGain: GameConstants.sanitizeChatGain(world.chatGain),
            chatFrequency: GameConstants.sanitizeChatFrequency(world.chatFrequency),
            nextCharId: world.nextCharId,
            speakiCount: world.speakiCount,
            highlightedCharId: world.highlightedCharId,
            unlocks: world.unlocks,
            settings: world.settings,
            speakis: speakis,
            npcPositions: npcPositions,
            placedItems: placedItems,
            playtestConfig: world.playtestConfig.sanitized(),
            totalDeathCount: world.totalDeathCount,
            npcNeedsPlasticResummon: Array(world.npcNeedsPlasticResummon).sorted()
        )
    }

    @discardableResult
    public func saveNow() -> Bool {
        guard world.isGameStarted, !isRestoring else { return false }
        pendingDebounceRemainingMs = nil
        let snapshot = serialize()
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            lastSavedAt = Date(timeIntervalSince1970: snapshot.savedAtEpochMs / 1000.0)
            world.onSaveCompleted(at: lastSavedAt)
            return true
        } catch {
            world.diagnostics.logSaveError(error.localizedDescription)
            return false
        }
    }

    public func readSave() -> SaveSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            let snap = try JSONDecoder().decode(SaveSnapshot.self, from: data)
            guard snap.version == SaveSnapshot.currentVersion else { return nil }
            return snap
        } catch {
            return nil
        }
    }

    public func hasSave() -> Bool {
        readSave() != nil
    }

    public func getSaveSummary() -> SaveSummary? {
        guard let snap = readSave() else { return nil }
        let pct = min(100, max(0, Int(((snap.happiness / max(1.0, snap.maxHappiness)) * 100.0).rounded())))
        return SaveSummary(
            modeTitle: snap.gameMode.displayTitle,
            speakiCount: snap.speakis.count,
            plastics: snap.plastics,
            happinessPct: pct,
            savedAt: Date(timeIntervalSince1970: snap.savedAtEpochMs / 1000.0)
        )
    }

    public func clearSave() {
        pendingDebounceRemainingMs = nil
        autoSaveElapsedMs = 0
        lastSavedAt = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    @discardableResult
    public func restore(from snapshot: SaveSnapshot) -> Bool {
        pendingDebounceRemainingMs = nil
        autoSaveElapsedMs = 0
        isRestoring = true
        defer { isRestoring = false }

        world.clearEntitiesForRestore()
        world.gameMode = snapshot.gameMode
        world.plastics = max(0, snapshot.plastics)
        world.happiness = max(0, snapshot.happiness)
        world.maxHappiness = snapshot.maxHappiness > 0 ? snapshot.maxHappiness : 5000.0
        world.isGameCleared = snapshot.isGameCleared
        world.globalCharScale = GameConstants.clampScale(snapshot.globalCharScale)
        world.globalNPCItemScale = GameConstants.clampScale(snapshot.globalNPCItemScale ?? 1.0)
        world.overlapSettings = snapshot.overlapSettings.sanitized()
        world.chatGain = GameConstants.sanitizeChatGain(snapshot.chatGain)
        world.chatFrequency = GameConstants.sanitizeChatFrequency(snapshot.chatFrequency)
        world.unlocks = snapshot.unlocks
        world.settings = snapshot.settings
        world.playtestConfig = (snapshot.playtestConfig ?? .default).sanitized()
        world.totalDeathCount = max(0, snapshot.totalDeathCount ?? 0)
        world.npcNeedsPlasticResummon = Set(snapshot.npcNeedsPlasticResummon ?? [])

        let maxX = max(60.0, world.roomSize.width - 60.0)
        let maxY = max(80.0, world.roomSize.height - 80.0)
        func clampX(_ x: Double) -> Double { min(maxX, max(60.0, x.isFinite ? x : world.roomSize.width / 2.0)) }
        func clampY(_ y: Double) -> Double { min(maxY, max(80.0, y.isFinite ? y : world.roomSize.height / 2.0)) }

        var maxId = -1
        var restoredPlayable = 0
        for rec in snapshot.speakis {
            var adjusted = rec
            adjusted.x = clampX(rec.x)
            adjusted.y = clampY(rec.y)
            if let ch = world.restoreCharacter(adjusted) {
                if ch.id > maxId { maxId = ch.id }
                restoredPlayable += 1
            }
        }

        world.nextCharId = max(snapshot.nextCharId, maxId + 1)
        world.speakiCount = max(snapshot.speakiCount, restoredPlayable)

        for itRec in snapshot.placedItems {
            var adjusted = itRec
            adjusted.x = clampX(itRec.x)
            adjusted.y = clampY(itRec.y)
            _ = world.items.restoreItem(adjusted)
        }

        for npcKind in CharacterKind.persistentNPCs {
            let key = npcKind.rawValue
            let unlocked: Bool
            switch npcKind {
            case .uninse: unlocked = world.unlocks.uninse
            case .chickenspeaki: unlocked = world.unlocks.chickenspeaki
            case .sheepspeaki: unlocked = world.unlocks.sheepspeaki
            case .poemervivi: unlocked = world.unlocks.poemervivi
            case .hobagispeaki: unlocked = world.unlocks.hobagispeaki
            default: unlocked = false
            }
            if unlocked && world.settings.isNPCEnabled(key) {
                let pos = snapshot.npcPositions[key]
                let nx = pos.map { clampX($0.x) } ?? (world.roomSize.width / 2.0)
                let ny = pos.map { clampY($0.y) } ?? 100.0
                _ = world.spawnCharacter(kindRaw: key, x: nx, y: ny, explicitScale: world.globalNPCItemScale)
            }
        }

        let hasWimple = world.items.placedItems.contains { GameConstants.wimpleItemIDs.contains($0.id) }
        if restoredPlayable == 0 && !hasWimple {
            _ = world.spawnCharacter(kindRaw: "speaki", x: clampX(world.roomSize.width / 2.0 - 100.0), y: clampY(world.roomSize.height / 2.0))
        }

        if let hid = snapshot.highlightedCharId, world.characters.contains(where: { $0.id == hid }) {
            world.highlightedCharId = hid
        } else {
            world.highlightedCharId = nil
        }

        lastSavedAt = Date(timeIntervalSince1970: snapshot.savedAtEpochMs / 1000.0)
        return true
    }
}
