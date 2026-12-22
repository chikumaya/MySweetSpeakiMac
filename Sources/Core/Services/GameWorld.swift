import Foundation

public struct ParticleEffectEvent: Identifiable {
    public let id = UUID()
    public let kind: Kind
    public let pos: LogicalPoint

    public enum Kind {
        case heart
        case hit
        case grief
    }
}

/// ゲーム全体のシミュレーション統括クラス
public final class GameWorld {
    public let catalog: GameCatalog
    public let audio: AudioPlaying
    public let overlapResolver = OverlapResolver()
    public let diagnostics: DiagnosticsLogger

    public private(set) var items: ItemSystem!
    public private(set) var social: SocialSystem!
    public private(set) var input: InputController!
    public private(set) var messages: MessageService!
    public private(set) var save: SaveService!

    public var roomSize: (width: Double, height: Double) = (GameConstants.defaultRoomWidth, GameConstants.defaultRoomHeight)
    public var characters: [CharacterEntity] = []
    public var nextCharId: Int = 0
    public var speakiCount: Int = 0
    public var highlightedCharId: Int? = nil
    public weak var interactTarget: CharacterEntity? = nil
    public weak var giftPartner: CharacterEntity? = nil
    public var timeSinceLastGiftMs: Double = 20000.0

    public var gameMode: GameMode = .relaxed
    public var plastics: Int = 0
    public var happiness: Double = 0
    public var maxHappiness: Double = 5000.0
    public var isGameCleared: Bool = false
    public var isGameStarted: Bool = false
    public var isPausedForDebug: Bool = false

    public var globalCharScale: Double = 1.0
    public var globalNPCItemScale: Double = 1.0
    public var overlapSettings: OverlapSettings = .default
    public var chatGain: Int = GameConstants.chatGainDefault
    public var chatFrequency: Double = GameConstants.chatFreqDefault

    public var unlocks = GameUnlocks()
    public var settings = GameFeatureSettings()
    public var playtestConfig: PlaytestConfig = .default
    public var totalDeathCount: Int = 0
    public var npcReturnCooldownsRemainingMs: [String: Double] = [:]
    public var npcNeedsPlasticResummon: Set<String> = []

    public var effectiveHungerDecayLv: Int {
        let maxCap = playtestConfig.allowUnrestrictedLevelTuning ? 4 : unlocks.hungerDecayLv
        let raw = playtestConfig.hungerDecayActiveLv ?? unlocks.hungerDecayLv
        return min(maxCap, max(0, raw))
    }

    public var effectiveAffectionDecayLv: Int {
        let maxCap = playtestConfig.allowUnrestrictedLevelTuning ? 4 : unlocks.affectionDecayLv
        let raw = playtestConfig.affectionDecayActiveLv ?? unlocks.affectionDecayLv
        return min(maxCap, max(0, raw))
    }

    public var effectiveReloadReductionLv: Int {
        let maxCap = playtestConfig.allowUnrestrictedLevelTuning ? 20 : unlocks.reloadReductionLv
        let raw = playtestConfig.reloadReductionActiveLv ?? unlocks.reloadReductionLv
        return min(maxCap, max(0, raw))
    }

    // UI・演出イベントフック
    public var isGiftUIVisible: Bool = false
    public var isObservationWindowOpen: Bool = false
    public var autoRotateObservationTarget: Bool = true
    public var observationRotateIntervalMs: Double = GameConstants.observationRotateIntervalSec * 1000.0
    public var observationRotateElapsedMs: Double = 0.0
    public private(set) var pushOutRemainingMs: Double = 0.0
    public var pendingParticles: [ParticleEffectEvent] = []

    public func triggerPermittedPushOut(durationMs: Double = 700.0) {
        pushOutRemainingMs = max(pushOutRemainingMs, durationMs)
    }
    private var transientRemovals: [(charId: Int, remainingMs: Double)] = []
    public var onUIInvalidate: (() -> Void)?

    public init(
        catalog: GameCatalog,
        audio: AudioPlaying,
        saveFileURL: URL? = nil,
        diagnosticsFileURL: URL? = nil,
        diagnosticsEnabled: Bool = true
    ) {
        self.catalog = catalog
        self.audio = audio
        self.diagnostics = DiagnosticsLogger(logFileURL: diagnosticsFileURL, enabled: diagnosticsEnabled)
        self.items = ItemSystem(world: self)
        self.social = SocialSystem(world: self)
        self.input = InputController(world: self)
        self.messages = MessageService(world: self)
        self.save = SaveService(world: self, fileURL: saveFileURL)
        if let av = audio as? AVAudioService {
            av.onAudioError = { [weak self] msg in
                self?.diagnostics.logAudioError(msg)
            }
        }
        self.audio.loadResources(catalog: catalog)
    }

    public func startNewGame(mode: GameMode) {
        guard !isGameStarted else { return }
        clearEntitiesForRestore()
        gameMode = mode
        plastics = 0
        happiness = 0
        isGameCleared = false
        nextCharId = 0
        speakiCount = 0
        highlightedCharId = nil
        observationRotateElapsedMs = 0.0
        globalCharScale = 1.0
        globalNPCItemScale = 1.0
        overlapSettings = .default
        chatGain = GameConstants.chatGainDefault
        chatFrequency = GameConstants.chatFreqDefault
        unlocks = GameUnlocks()
        settings = GameFeatureSettings()
        playtestConfig.hungerDecayActiveLv = nil
        playtestConfig.affectionDecayActiveLv = nil
        playtestConfig.reloadReductionActiveLv = nil
        totalDeathCount = 0
        npcReturnCooldownsRemainingMs.removeAll()
        npcNeedsPlasticResummon.removeAll()
        timeSinceLastGiftMs = 20000.0

        if mode == .relaxed {
            unlocks.hungerDecayLv = 4
            unlocks.affectionDecayLv = 4
            unlocks.reloadReductionLv = 20
        }

        isGameStarted = true
        audio.isAudioEnabled = true
        audio.startBGM()

        let cx = max(200.0, roomSize.width / 2.0)
        let cy = max(200.0, roomSize.height / 2.0)
        _ = spawnCharacter(kindRaw: "speaki", x: cx - 100.0, y: cy)
        _ = save.saveNow()
        diagnostics.logStartup(world: self)
        onUIInvalidate?()
    }

    @discardableResult
    public func resumeSavedGame() -> Bool {
        guard !isGameStarted, let snap = save.readSave() else { return false }
        isGameStarted = true
        audio.isAudioEnabled = true
        audio.startBGM()
        let ok = save.restore(from: snap)
        diagnostics.logStartup(world: self)
        onUIInvalidate?()
        return ok
    }

    public func resetSaveAndRestartToTitle() {
        isGameStarted = false
        audio.stopBGM()
        save.clearSave()
        clearEntitiesForRestore()
        gameMode = .relaxed
        plastics = 0
        happiness = 0
        isGameCleared = false
        globalCharScale = 1.0
        globalNPCItemScale = 1.0
        overlapSettings = .default
        chatGain = GameConstants.chatGainDefault
        chatFrequency = GameConstants.chatFreqDefault
        unlocks = GameUnlocks()
        settings = GameFeatureSettings()
        playtestConfig = .default
        totalDeathCount = 0
        npcReturnCooldownsRemainingMs.removeAll()
        npcNeedsPlasticResummon.removeAll()
        onUIInvalidate?()
    }

    public func clearEntitiesForRestore() {
        for c in characters { c.destroy() }
        characters.removeAll()
        items.placedItems.removeAll()
        items.itemCooldownsRemainingMs.removeAll()
        items.clearMissingSoundClaims()
        overlapResolver.resetBounceCooldowns()
        pushOutRemainingMs = 0.0
        transientRemovals.removeAll()
        pendingParticles.removeAll()
        npcReturnCooldownsRemainingMs.removeAll()
        npcNeedsPlasticResummon.removeAll()
        interactTarget = nil
        giftPartner = nil
        highlightedCharId = nil
        observationRotateElapsedMs = 0.0
        isGiftUIVisible = false
    }

    /// 1フレーム分のシミュレーション更新
    public func step(dtMs: Double) {
        let clampedDt = min(dtMs, 100.0)
        guard clampedDt > 0 else { return }

        timeSinceLastGiftMs += clampedDt
        social.update(dtMs: clampedDt)
        messages.update(dtMs: clampedDt)
        updateTransientRemovals(dtMs: clampedDt)
        updateCharacters(dtMs: clampedDt)
        updateObservationRotation(dtMs: clampedDt)
        items.update(dtMs: clampedDt)
        updateHappinessAndFeeder(dtMs: clampedDt)
        save.update(dtMs: clampedDt)
        diagnostics.update(dtMs: clampedDt, world: self)
    }

    private func updateTransientRemovals(dtMs: Double) {
        guard !transientRemovals.isEmpty else { return }
        var remaining: [(Int, Double)] = []
        for entry in transientRemovals {
            let next = entry.remainingMs - dtMs
            if next <= 0 {
                removeSpeaki(id: entry.charId)
            } else {
                remaining.append((entry.charId, next))
            }
        }
        transientRemovals = remaining
    }

    private func updateCharacters(dtMs: Double) {
        var idx = characters.count - 1
        while idx >= 0 {
            let s = characters[idx]
            s.update(dtMs: dtMs, world: self)

            if s.isPendingEvolution {
                s.isPendingEvolution = false
                if s.kind == .baby {
                    evolveBabyToChild(s)
                } else if s.kind == .child {
                    evolveChildToAdult(s)
                }
                idx = min(idx - 1, characters.count - 1)
                continue
            }

            if s.isPendingDeletion {
                let deadScale = s.stats.sizeScale
                if let wimple = items.addItem(id: "DeathWimple", type: "item", x: s.pos.x, y: s.pos.y, explicitScale: deadScale) {
                    wimple.sourceCharId = s.id
                }
                if interactTarget === s { interactTarget = nil }
                if giftPartner === s { completeGiftEvent(nil) }
                _ = social.cancelSocialInteraction(s, skipSelfReset: true)
                s.destroy()
                characters.remove(at: idx)
            }
            idx = min(idx - 1, characters.count - 1)
        }

        if pushOutRemainingMs > 0 {
            let moved = overlapResolver.resolveOverlaps(
                characters: characters,
                roomSize: roomSize,
                settings: overlapSettings,
                dtMs: dtMs
            )
            pushOutRemainingMs = max(0.0, pushOutRemainingMs - dtMs)
            if moved == 0 {
                pushOutRemainingMs = 0.0
            }
        } else {
            _ = overlapResolver.resolveCollisionsWithBounce(
                characters: characters,
                roomSize: roomSize,
                settings: overlapSettings,
                dtMs: dtMs
            )
        }
    }

    private func updateHappinessAndFeeder(dtMs: Double) {
        if !isGameCleared && gameMode != .relaxed {
            let happyCount = characters.filter {
                $0.canInteract && $0.stats.friendship >= 40.0 && $0.stats.hunger >= 80.0
            }.count
            if happyCount > 0 {
                happiness = min(maxHappiness, happiness + (dtMs / 1000.0) * Double(happyCount) * 3.0)
                if happiness >= maxHappiness {
                    isGameCleared = true
                }
            }
        }

        if !npcReturnCooldownsRemainingMs.isEmpty {
            for key in Array(npcReturnCooldownsRemainingMs.keys) {
                guard let rem = npcReturnCooldownsRemainingMs[key] else { continue }
                let next = rem - dtMs
                if next <= 0 {
                    npcReturnCooldownsRemainingMs.removeValue(forKey: key)
                    if playtestConfig.npcReturnPolicy == .autoCooldown,
                       let kind = CharacterKind(rawValue: key),
                       CharacterKind.persistentNPCs.contains(kind),
                       isNPCUnlocked(key),
                       settings.isNPCEnabled(key),
                       !characters.contains(where: { $0.characterType == key }) {
                        callNPC(kindRaw: key)
                    }
                } else {
                    npcReturnCooldownsRemainingMs[key] = next
                }
            }
        }

        if unlocks.feeder && settings.feederEnabled && (npcReturnCooldownsRemainingMs["posher"] ?? 0) <= 0 {
            let hasPosher = characters.contains { $0.kind == .posher }
            if !hasPosher {
                let threshold = playtestConfig.feederHungerThreshold
                let needsHelp = characters.contains {
                    $0.canInteract && $0.hasHunger && $0.stats.hunger <= threshold && ($0.state == .idle || $0.state == .walking)
                }
                if needsHelp {
                    callNPC(kindRaw: "posher")
                }
            }
        }
    }

    private func isNPCUnlocked(_ key: String) -> Bool {
        switch key {
        case "uninse": return unlocks.uninse
        case "chickenspeaki": return unlocks.chickenspeaki
        case "sheepspeaki": return unlocks.sheepspeaki
        case "poemervivi": return unlocks.poemervivi
        case "hobagispeaki": return unlocks.hobagispeaki
        default: return false
        }
    }

    @discardableResult
    public func spawnCharacter(
        kindRaw: String,
        x: Double? = nil,
        y: Double? = nil,
        explicitScale: Double? = nil,
        explicitName: String? = nil,
        explicitPitch: Double? = nil,
        explicitSpeed: Double? = nil,
        friendship: Double? = nil,
        hunger: Double? = nil,
        mood: Double? = nil
    ) -> CharacterEntity? {
        let kind = CharacterKind(rawValue: kindRaw) ?? .speaki
        let id = nextCharId
        nextCharId += 1

        let px = x ?? (roomSize.width * 0.4 + Double.random(in: -50...50))
        let py = y ?? (roomSize.height * 0.5 + Double.random(in: -50...50))
        let defaultScale = kind.isPlayable ? globalCharScale : globalNPCItemScale
        let scale = GameConstants.clampScale(explicitScale ?? defaultScale)

        let charName: String
        if let n = explicitName, !n.isEmpty {
            charName = n
        } else if kind.isPlayable {
            speakiCount += 1
            charName = "\(speakiCount)ﾋﾟｷめのｽﾋﾟｷ"
        } else {
            charName = kindRaw
        }

        let char: CharacterEntity
        switch kind {
        case .baby:
            let st = CharacterStats(
                friendship: friendship ?? 0,
                hunger: hunger ?? 50,
                mood: mood ?? 0.0,
                baseSize: 60,
                sizeScale: scale,
                voicePitch: explicitPitch ?? 2.0
            )
            char = BabySpeaki(id: id, name: charName, x: px, y: py, stats: st)

        case .child:
            let st = CharacterStats(
                friendship: friendship ?? 0,
                hunger: hunger ?? 50,
                mood: mood ?? GameConstants.defaultBaselineMood,
                baseSize: 80,
                sizeScale: scale,
                voicePitch: explicitPitch ?? 1.6
            )
            char = ChildSpeaki(id: id, name: charName, x: px, y: py, stats: st, speed: explicitSpeed)

        case .speaki:
            let st = CharacterStats(
                friendship: friendship ?? 0,
                hunger: hunger ?? 50,
                mood: mood ?? GameConstants.defaultBaselineMood,
                baseSize: 160,
                sizeScale: scale,
                voicePitch: explicitPitch ?? 1.0
            )
            char = AdultSpeaki(id: id, name: charName, x: px, y: py, stats: st, speed: explicitSpeed)

        case .posher:
            char = FeederNPC(id: id, kind: .posher, name: "ポーシャー", x: px, y: py, size: 300, speed: 1.5, rescueItemId: "Poteto", dashMultiplier: 3.0, sizeScale: scale)
        case .ashur:
            char = FeederNPC(id: id, kind: .ashur, name: "エシュール", x: px, y: py, size: 200, speed: 1.5, rescueItemId: "Mocaron", dashMultiplier: 2.0, sizeScale: scale)
        case .uninse:
            char = ItemDropperNPC(id: id, kind: .uninse, name: "ウニンセ", x: px, y: py, dropItemTypes: ["NPC_action_Uninse"], dropIntervalMs: 15000, sizeScale: scale)
        case .chickenspeaki:
            char = ItemDropperNPC(id: id, kind: .chickenspeaki, name: "トリスピキ", x: px, y: py, dropItemTypes: ["NPC_action_ChickenSpeaki"], dropIntervalMs: 20000, sizeScale: scale)
        case .sheepspeaki:
            char = ItemDropperNPC(id: id, kind: .sheepspeaki, name: "羊スピキ", x: px, y: py, dropItemTypes: ["NPC_action_SheepSpeaki"], dropIntervalMs: 20000, sizeScale: scale)
        case .poemervivi:
            char = ItemDropperNPC(id: id, kind: .poemervivi, name: "俳人ヴィヴィ", x: px, y: py, dropItemTypes: ["NPC_action_PoemerVivi"], dropIntervalMs: 20000, sizeScale: scale)
        case .hobagispeaki:
            char = ItemDropperNPC(id: id, kind: .hobagispeaki, name: "ホバギスピキ", x: px, y: py, dropItemTypes: ["NPC_action_HobagiSpeaki"], dropIntervalMs: 20000, sizeScale: scale)
        case .vibinggabia:
            char = ItemDropperNPC(id: id, kind: .vibinggabia, name: "ガヴィア", x: px, y: py, dropItemTypes: ["StrangeRecord1"], dropIntervalMs: 20000, sizeScale: scale)
        }

        characters.append(char)
        char.initializeAppearance(world: self)
        scheduleAutoSave()
        onUIInvalidate?()
        return char
    }

    public func restoreCharacter(_ saved: SavedSpeakiRecord) -> CharacterEntity? {
        guard let kind = CharacterKind(rawValue: saved.characterType), kind.isPlayable else { return nil }
        let defaultBase = kind == .baby ? 60.0 : (kind == .child ? 80.0 : 160.0)
        let baseSize = saved.baseSize > 0 ? saved.baseSize : defaultBase
        let scale = GameConstants.clampScale(globalCharScale)
        let stats = CharacterStats(
            friendship: saved.friendship,
            hunger: saved.hunger,
            mood: saved.mood,
            baseSize: baseSize,
            sizeScale: scale,
            voicePitch: saved.voicePitch > 0 ? saved.voicePitch : (kind == .baby ? 2.0 : (kind == .child ? 1.6 : 1.0))
        )

        let char: CharacterEntity
        switch kind {
        case .baby:
            let b = BabySpeaki(id: saved.id, name: saved.name, x: saved.x, y: saved.y, stats: stats)
            b.idleGrowthMs = saved.idleGrowthMs
            char = b
        case .child:
            let c = ChildSpeaki(id: saved.id, name: saved.name, x: saved.x, y: saved.y, stats: stats, speed: saved.speed)
            c.growthMs = saved.growthMs
            char = c
        default:
            char = AdultSpeaki(id: saved.id, name: saved.name, x: saved.x, y: saved.y, stats: stats, speed: saved.speed)
        }

        char.facingLeft = saved.facingLeft
        char.state = .idle
        char.updateBaseEmotion()
        char.onStateChanged(to: .idle, world: self)
        characters.append(char)
        return char
    }

    public func removeSpeaki(id: Int) {
        guard let idx = characters.firstIndex(where: { $0.id == id }) else { return }
        let s = characters[idx]
        if giftPartner === s { completeGiftEvent(nil) }
        _ = social.cancelSocialInteraction(s, skipSelfReset: true)
        s.destroy()
        characters.remove(at: idx)
        if highlightedCharId == id { highlightedCharId = nil }
        scheduleAutoSave()
        onUIInvalidate?()
    }

    public func renameSpeaki(id: Int, newName: String) {
        if let s = characters.first(where: { $0.id == id }) {
            s.name = newName
            scheduleAutoSave()
            onUIInvalidate?()
        }
    }

    public func toggleHighlight(id: Int) {
        if highlightedCharId == id {
            highlightedCharId = nil
        } else {
            highlightedCharId = id
            messages.clear()
        }
        observationRotateElapsedMs = 0.0
        scheduleAutoSave()
        onUIInvalidate?()
    }

    public func setObservationWindowOpen(_ open: Bool) {
        isObservationWindowOpen = open
        observationRotateElapsedMs = 0.0
        if open && autoRotateObservationTarget && highlightedCharId == nil {
            _ = rotateObservationTarget(excludeCurrent: false)
        }
        onUIInvalidate?()
    }

    public func setAutoRotateObservationTarget(_ enabled: Bool) {
        autoRotateObservationTarget = enabled
        observationRotateElapsedMs = 0.0
        if enabled && isObservationWindowOpen && highlightedCharId == nil {
            _ = rotateObservationTarget(excludeCurrent: false)
        }
        onUIInvalidate?()
    }

    @discardableResult
    public func rotateObservationTarget(excludeCurrent: Bool = true) -> CharacterEntity? {
        let candidates = characters.filter {
            $0.kind.isPlayable && $0.state != .dying && !$0.isPendingDeletion
        }
        guard !candidates.isEmpty else { return nil }
        let pool: [CharacterEntity]
        if excludeCurrent {
            let others = candidates.filter { $0.id != highlightedCharId }
            pool = others.isEmpty ? candidates : others
        } else {
            pool = candidates
        }
        guard let picked = pool.randomElement() else { return nil }
        observationRotateElapsedMs = 0.0
        if picked.id != highlightedCharId {
            highlightedCharId = picked.id
            messages.clear()
            messages.logStateChange(picked)
            scheduleAutoSave()
            onUIInvalidate?()
        }
        return picked
    }

    private func updateObservationRotation(dtMs: Double) {
        guard isObservationWindowOpen && autoRotateObservationTarget else {
            observationRotateElapsedMs = 0.0
            return
        }
        if highlightedCharId == nil {
            _ = rotateObservationTarget(excludeCurrent: false)
            return
        }
        observationRotateElapsedMs += dtMs
        if observationRotateElapsedMs >= observationRotateIntervalMs {
            _ = rotateObservationTarget(excludeCurrent: true)
        }
    }

    public func callNPC(kindRaw: String) {
        if let existing = characters.first(where: { $0.characterType == kindRaw }) {
            removeSpeaki(id: existing.id)
            return
        }
        _ = spawnCharacter(kindRaw: kindRaw, x: roomSize.width / 2.0, y: 100.0)
    }

    public func scheduleTransientRemoval(charId: Int, delayMs: Double) {
        transientRemovals.append((charId, delayMs))
    }

    private func evolveBabyToChild(_ baby: CharacterEntity) {
        baby.destroy()
        guard let idx = characters.firstIndex(where: { $0 === baby }) else { return }
        characters.remove(at: idx)

        let childStats = CharacterStats(
            friendship: baby.stats.friendship,
            hunger: baby.stats.hunger,
            mood: baby.stats.mood,
            baseSize: 80.0,
            sizeScale: baby.stats.sizeScale,
            voicePitch: 1.6
        )
        let child = ChildSpeaki(id: baby.id, name: baby.name, x: baby.pos.x, y: baby.pos.y, stats: childStats)
        transferEvolutionRuntime(from: baby, to: child)
        characters.insert(child, at: min(idx, characters.count))
        triggerPermittedPushOut()
        _ = audio.playSound(fileName: "チョワヨ.mp3", pitch: 1.2)
        scheduleAutoSave()
        onUIInvalidate?()
    }

    private func evolveChildToAdult(_ child: CharacterEntity) {
        child.destroy()
        guard let idx = characters.firstIndex(where: { $0 === child }) else { return }
        characters.remove(at: idx)

        let adultStats = CharacterStats(
            friendship: child.stats.friendship,
            hunger: child.stats.hunger,
            mood: child.stats.mood,
            baseSize: 160.0,
            sizeScale: child.stats.sizeScale,
            voicePitch: 1.0
        )
        let adult = AdultSpeaki(id: child.id, name: child.name, x: child.pos.x, y: child.pos.y, stats: adultStats)
        transferEvolutionRuntime(from: child, to: adult)
        characters.insert(adult, at: min(idx, characters.count))
        triggerPermittedPushOut()
        _ = audio.playSound(fileName: "チョワヨ.mp3", pitch: 1.0)
        scheduleAutoSave()
        onUIInvalidate?()
    }

    private func transferEvolutionRuntime(from old: CharacterEntity, to new: CharacterEntity) {
        new.state = old.state
        new.stats.moodModifiers = old.stats.moodModifiers
        for st in old.stateStack { new.pushStateStack(st) }
        new.socialTurnCount = old.socialTurnCount
        new.isMySocialTurn = old.isMySocialTurn
        new.activeSocialOptions = old.activeSocialOptions
        if let sc = old.socialConfig {
            new.socialConfig = sc
            if let partnerId = sc.partner?.id, let realPartner = characters.first(where: { $0.id == partnerId }) {
                realPartner.socialConfig?.partner = new
                new.socialConfig?.partner = realPartner
            }
        }
        if giftPartner === old { giftPartner = new }
        new.onStateChanged(to: new.state, world: self)
    }

    @discardableResult
    public func setSpeakiScale(_ scale: Double) -> Double {
        let previousScale = globalCharScale
        let clamped = GameConstants.clampScale(scale, fallback: globalCharScale)
        globalCharScale = clamped
        for c in characters where c.kind.isPlayable && !c.isPendingDeletion && c.state != .dying {
            _ = c.stats.setScale(clamped)
        }
        for item in items.placedItems where GameConstants.wimpleItemIDs.contains(item.id) {
            _ = item.setScale(clamped)
        }
        if abs(clamped - previousScale) > 0.0001 {
            triggerPermittedPushOut()
        }
        scheduleAutoSave()
        onUIInvalidate?()
        return clamped
    }

    @discardableResult
    public func setNPCAndItemScale(_ scale: Double) -> Double {
        let clamped = GameConstants.clampScale(scale, fallback: globalNPCItemScale)
        globalNPCItemScale = clamped
        for c in characters where !c.kind.isPlayable && !c.isPendingDeletion && c.state != .dying {
            _ = c.stats.setScale(clamped)
        }
        for item in items.placedItems where !GameConstants.wimpleItemIDs.contains(item.id) {
            _ = item.setScale(clamped)
        }
        scheduleAutoSave()
        onUIInvalidate?()
        return clamped
    }

    @discardableResult
    public func setAllCharactersScale(_ scale: Double) -> Double {
        setSpeakiScale(scale)
    }

    @discardableResult
    public func setOverlapSettings(_ patch: OverlapSettings) -> OverlapSettings {
        overlapSettings = patch.sanitized()
        scheduleAutoSave()
        onUIInvalidate?()
        return overlapSettings
    }

    public func startGiftReceiveEvent(speaki: CharacterEntity) {
        giftPartner = speaki
        if unlocks.autoReceive && settings.autoReceiveEnabled {
            acceptGiftReaction()
            return
        }
        speaki.transition(to: .giftWaitForUserReaction, world: self)
        isGiftUIVisible = true
        _ = audio.playSound(fileName: "チョワヨ.mp3", pitch: 1.0)
        onUIInvalidate?()
    }

    public func acceptGiftReaction() {
        isGiftUIVisible = false
        if let partner = giftPartner {
            partner.transition(to: .giftReaction, world: self)
            _ = audio.playSound(fileName: "チョワヨ.mp3", pitch: 1.0)
            var gain = 1
            if partner.stats.friendship > 50 { gain = 3 }
            if partner.stats.friendship > 80 { gain = 5 }
            plastics += gain
        }
        scheduleAutoSave()
        onUIInvalidate?()
    }

    public func hideGiftUI() {
        isGiftUIVisible = false
        onUIInvalidate?()
    }

    public func completeGiftEvent(_ char: CharacterEntity?) {
        if let c = char { resetSpeakiAppearance(c) }
        giftPartner = nil
        timeSinceLastGiftMs = 0
        isGiftUIVisible = false
        onUIInvalidate?()
    }

    public func resetSpeakiAppearance(_ speaki: CharacterEntity) {
        speaki.updateBaseEmotion()
        speaki.setExpression(action: "idle", emotion: speaki.emotion, world: self)
        speaki.stopCurrentVoice()
    }

    public func toggleFeature(_ id: String) {
        if id == "feeder" {
            let next = !settings.feederEnabled
            if next {
                if npcNeedsPlasticResummon.contains("posher") {
                    let cost = playtestConfig.npcResummonPlasticCost
                    guard plastics >= cost else {
                        _ = audio.playSound(fileName: "アーウ.mp3", pitch: 0.5)
                        return
                    }
                    plastics -= cost
                    npcNeedsPlasticResummon.remove("posher")
                }
                npcReturnCooldownsRemainingMs.removeValue(forKey: "posher")
                settings.feederEnabled = true
                if !characters.contains(where: { $0.kind == .posher }) {
                    callNPC(kindRaw: "posher")
                }
            } else {
                settings.feederEnabled = false
                npcReturnCooldownsRemainingMs.removeValue(forKey: "posher")
                if let p = characters.first(where: { $0.kind == .posher }) { removeSpeaki(id: p.id) }
            }
        } else if CharacterKind.persistentNPCs.map(\.rawValue).contains(id) {
            let next = !settings.isNPCEnabled(id)
            if next {
                if npcNeedsPlasticResummon.contains(id) {
                    let cost = playtestConfig.npcResummonPlasticCost
                    guard plastics >= cost else {
                        _ = audio.playSound(fileName: "アーウ.mp3", pitch: 0.5)
                        return
                    }
                    plastics -= cost
                    npcNeedsPlasticResummon.remove(id)
                }
                npcReturnCooldownsRemainingMs.removeValue(forKey: id)
                settings.setNPCEnabled(id, true)
                if !characters.contains(where: { $0.characterType == id }) { callNPC(kindRaw: id) }
            } else {
                settings.setNPCEnabled(id, false)
                npcReturnCooldownsRemainingMs.removeValue(forKey: id)
                if let existing = characters.first(where: { $0.characterType == id }) { removeSpeaki(id: existing.id) }
            }
        } else if id == "autoReceive" {
            settings.autoReceiveEnabled.toggle()
        } else if id == "growthStop" {
            settings.growthStopEnabled.toggle()
        }
        _ = audio.playSound(fileName: "チョワヨ.mp3", pitch: 1.1)
        scheduleAutoSave()
        onUIInvalidate?()
    }

    @discardableResult
    public func unlockFeature(_ id: String, price: Int) -> Bool {
        guard plastics >= price else { return false }
        plastics -= price

        switch id {
        case "feeder":
            unlocks.feeder = true
            settings.feederEnabled = true
            callNPC(kindRaw: "posher")
        case "uninse":
            unlocks.uninse = true
            settings.uninseEnabled = true
            callNPC(kindRaw: "uninse")
        case "chickenspeaki":
            unlocks.chickenspeaki = true
            settings.chickenspeakiEnabled = true
            callNPC(kindRaw: "chickenspeaki")
        case "sheepspeaki":
            unlocks.sheepspeaki = true
            settings.sheepspeakiEnabled = true
            callNPC(kindRaw: "sheepspeaki")
        case "poemervivi":
            unlocks.poemervivi = true
            settings.poemerviviEnabled = true
            callNPC(kindRaw: "poemervivi")
        case "hobagispeaki":
            unlocks.hobagispeaki = true
            settings.hobagispeakiEnabled = true
            callNPC(kindRaw: "hobagispeaki")
        case "hungerDecay":
            unlocks.hungerDecayLv += 1
            if playtestConfig.hungerDecayActiveLv != nil {
                playtestConfig.hungerDecayActiveLv = unlocks.hungerDecayLv
            }
        case "affectionDecay":
            unlocks.affectionDecayLv += 1
            if playtestConfig.affectionDecayActiveLv != nil {
                playtestConfig.affectionDecayActiveLv = unlocks.affectionDecayLv
            }
        case "autoReceive":
            unlocks.autoReceive = true
            settings.autoReceiveEnabled = true
        case "growthStop":
            unlocks.growthStop = true
            settings.growthStopEnabled = true
        case "cooldownReduction":
            unlocks.reloadReductionLv += 1
            if playtestConfig.reloadReductionActiveLv != nil {
                playtestConfig.reloadReductionActiveLv = unlocks.reloadReductionLv
            }
        default:
            if id.hasPrefix("item_") {
                let itemId = String(id.dropFirst(5))
                unlocks.itemUnlocks[itemId] = true
            }
        }

        _ = audio.playSound(fileName: "チョワヨ.mp3", pitch: 1.2)
        scheduleAutoSave()
        onUIInvalidate?()
        return true
    }

    @discardableResult
    public func setPlaytestConfig(_ next: PlaytestConfig) -> PlaytestConfig {
        playtestConfig = next.sanitized()
        items.syncPermanentItemsDurability(maxUses: playtestConfig.permanentItemMaxUses)
        scheduleAutoSave()
        onUIInvalidate?()
        return playtestConfig
    }

    public func setActiveMitigationLevel(id: String, level: Int) {
        let allowUnrestricted = playtestConfig.allowUnrestrictedLevelTuning
        switch id {
        case "hungerDecay":
            let maxCap = allowUnrestricted ? 4 : unlocks.hungerDecayLv
            playtestConfig.hungerDecayActiveLv = min(maxCap, max(0, level))
        case "affectionDecay":
            let maxCap = allowUnrestricted ? 4 : unlocks.affectionDecayLv
            playtestConfig.affectionDecayActiveLv = min(maxCap, max(0, level))
        case "cooldownReduction":
            let maxCap = allowUnrestricted ? 20 : unlocks.reloadReductionLv
            playtestConfig.reloadReductionActiveLv = min(maxCap, max(0, level))
        default:
            return
        }
        scheduleAutoSave()
        onUIInvalidate?()
    }

    public func handleNPCRetired(_ npc: CharacterEntity) {
        let npcType = npc.characterType
        let npcName = npc.name
        let completed = (npc as? NPCCharacter)?.completedActions ?? 0
        let isFeeder = (npc.kind == .posher)
        let isPersistent = CharacterKind.persistentNPCs.contains(npc.kind)

        removeSpeaki(id: npc.id)
        messages.logSystemEvent("\(npcName)は一仕事終えて帰宅しました")
        diagnostics.logNPCRetired(
            npcType: npcType,
            name: npcName,
            completedActions: completed,
            policy: playtestConfig.npcReturnPolicy.rawValue
        )

        if isFeeder || isPersistent {
            switch playtestConfig.npcReturnPolicy {
            case .autoCooldown:
                npcReturnCooldownsRemainingMs[npcType] = playtestConfig.npcReturnCooldownSec * 1000.0
            case .manualRecall:
                if isFeeder {
                    settings.feederEnabled = false
                } else {
                    settings.setNPCEnabled(npcType, false)
                }
            case .plasticResummon:
                if isFeeder {
                    settings.feederEnabled = false
                } else {
                    settings.setNPCEnabled(npcType, false)
                }
                npcNeedsPlasticResummon.insert(npcType)
            }
        }
        scheduleAutoSave()
        onUIInvalidate?()
    }

    public func applyGriefShock(from dyingChar: CharacterEntity) {
        totalDeathCount += 1
        guard playtestConfig.griefShockEnabled else {
            onUIInvalidate?()
            return
        }

        pendingParticles.append(ParticleEffectEvent(kind: .grief, pos: dyingChar.pos))

        let radius = playtestConfig.griefShockRadius
        let sadDurationSec = playtestConfig.griefSadDurationSec
        let sadMs = sadDurationSec * 1000.0

        for other in characters where other !== dyingChar && other.hasEmotion && other.state != .dying && !other.isPendingDeletion {
            guard other.pos.distance(to: dyingChar.pos) <= radius else { continue }
            let prevEmotion = other.emotion
            if sadDurationSec > 0 {
                other.stats.addMoodModifier(
                    source: "ally_death_\(dyingChar.id)",
                    ratePerSec: GameConstants.allyDeathMoodRate,
                    durationSec: sadDurationSec,
                    minFriendship: GameConstants.naturalDecayMin
                )
                other.refreshMoodNow(world: self)
                other.updateBaseEmotion()
                if (other.state == .idle || other.state == .walking) && other.emotion != prevEmotion {
                    other.applySelectedAsset(for: other.state, world: self)
                }
            }
            other.showEmoji("😢", durationMs: max(3000.0, min(8000.0, sadMs)))
            pendingParticles.append(ParticleEffectEvent(kind: .grief, pos: other.pos))
            messages.logGriefShock(bystander: other, deceased: dyingChar)
        }
        onUIInvalidate?()
    }

    public func clearGriefSadness(forDeceasedCharId deceasedId: Int?) {
        let hasOtherDeathWimple = items.placedItems.contains { $0.id == "DeathWimple" }
        let targetSource = deceasedId.map { "ally_death_\($0)" }
        for c in characters where c.hasEmotion && c.state != .dying && !c.isPendingDeletion {
            let beforeCount = c.stats.moodModifiers.count
            if let exact = targetSource, hasOtherDeathWimple {
                c.stats.moodModifiers.removeAll { $0.source == exact }
            } else {
                c.stats.moodModifiers.removeAll { $0.source.hasPrefix("ally_death") }
            }
            let stillGrieving = c.stats.moodModifiers.contains { $0.source.hasPrefix("ally_death") && $0.remainingSec > 1e-9 }
            if !stillGrieving && c.emojiOverlay == "😢" {
                c.emojiOverlay = nil
                c.emojiRemainingMs = nil
            }
            if c.stats.moodModifiers.count != beforeCount || !stillGrieving {
                let prevEmotion = c.emotion
                c.refreshMoodNow(world: self)
                c.updateBaseEmotion()
                if (c.state == .idle || c.state == .walking) && c.emotion != prevEmotion {
                    c.applySelectedAsset(for: c.state, world: self)
                }
            }
        }
        onUIInvalidate?()
    }

    public func exportPlaytestConfigJSON() -> String {
        struct ExportPayload: Encodable {
            let playtestConfig: PlaytestConfig
            let globalCharScale: Double
            let overlapSettings: OverlapSettings
            let chatGain: Int
            let chatFrequency: Double
            let bgmVolume: Double
            let voiceVolume: Double
        }
        let payload = ExportPayload(
            playtestConfig: playtestConfig.sanitized(),
            globalCharScale: globalCharScale,
            overlapSettings: overlapSettings.sanitized(),
            chatGain: chatGain,
            chatFrequency: chatFrequency,
            bgmVolume: audio.bgmVolume,
            voiceVolume: audio.voiceVolume
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload), let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{}"
    }

    public func emitHeartEffect(near char: CharacterEntity) {
        let scale = max(1.0, char.stats.sizeScale)
        let ox = Double.random(in: -30...30) * scale
        let oy = -char.stats.scaledSize / 2.0 + Double.random(in: -20...20)
        pendingParticles.append(ParticleEffectEvent(kind: .heart, pos: LogicalPoint(x: char.pos.x + ox, y: char.pos.y + oy)))
    }

    public func emitHitEffect(at pos: LogicalPoint) {
        pendingParticles.append(ParticleEffectEvent(kind: .hit, pos: pos))
    }

    public func scheduleAutoSave() {
        save.scheduleSave()
    }

    public func onSaveCompleted(at date: Date?) {
        onUIInvalidate?()
    }

    public func onCatalogOrPlasticsChanged() {
        onUIInvalidate?()
    }
}
