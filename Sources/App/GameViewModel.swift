import Foundation
import AppKit
import Combine
import SpeakiCore

enum SidebarTab: String, CaseIterable {
    case items = "アイテム"
    case speakis = "ｽﾋﾟｷたち"
}

enum ActiveModal: String, Identifiable {
    case unlock
    case tutorial
    case modeGuide
    case defenseInfo
    case memoCredits
    case confirmReset

    var id: String { rawValue }
}

struct SpeakiRowSnapshot: Identifiable, Equatable {
    let id: Int
    let kind: CharacterKind
    let name: String
    let stateLabel: String
    let isFearful: Bool
    let isInChat: Bool
    let isHighlighted: Bool
    let friendship: Double
    let hunger: Double
    let mood: Double
    let sizeScale: Double
}

struct NPCRowSnapshot: Identifiable, Equatable {
    let id: Int
    let characterType: String
    let name: String
    let stateLabel: String
    let sizeScale: Double
    let completedActions: Int
    let maxActions: Int
}

/// GameWorld / SpeakiRoomScene と SwiftUI を 4Hz 同期で結ぶビューモデル
/// 60fps のシミュレーション更新を毎フレーム @Published に流さないことで CPU 負荷を最小化する。
@MainActor
final class GameViewModel: ObservableObject {
    let catalog: GameCatalog
    let audio: AVAudioService
    let world: GameWorld
    let textures: AssetTextureStore
    let scene: SpeakiRoomScene

    // シミュレーションからの 4Hz 同期状態
    @Published private(set) var isGameStarted: Bool = false
    @Published private(set) var isGameCleared: Bool = false
    @Published var isGameClearOverlayDismissed: Bool = false
    @Published private(set) var gameMode: GameMode = .relaxed
    @Published private(set) var plastics: Int = 0
    @Published private(set) var happiness: Double = 0
    @Published private(set) var maxHappiness: Double = 5000.0
    @Published private(set) var isGiftUIVisible: Bool = false
    @Published private(set) var highlightedCharId: Int? = nil
    @Published private(set) var globalCharScale: Double = 1.0
    @Published private(set) var overlapSettings: OverlapSettings = .default
    @Published private(set) var chatGain: Int = GameConstants.chatGainDefault
    @Published private(set) var chatFrequency: Double = GameConstants.chatFreqDefault
    @Published private(set) var bgmVolume: Double = 0.5
    @Published private(set) var isBGMMuted: Bool = false
    @Published private(set) var voiceVolume: Double = 0.8
    @Published private(set) var isVoiceMuted: Bool = false
    @Published private(set) var saveSummary: SaveSummary? = nil
    @Published private(set) var lastSavedAt: Date? = nil
    @Published private(set) var unlocks = GameUnlocks()
    @Published private(set) var settings = GameFeatureSettings()
    @Published private(set) var playtestConfig: PlaytestConfig = .default
    @Published private(set) var effectiveHungerDecayLv: Int = 0
    @Published private(set) var effectiveAffectionDecayLv: Int = 0
    @Published private(set) var effectiveReloadReductionLv: Int = 0
    @Published private(set) var totalDeathCount: Int = 0
    @Published private(set) var npcReturnCooldownSeconds: [String: Int] = [:]
    @Published private(set) var npcNeedsPlasticResummon: Set<String> = []
    @Published private(set) var playableCharacters: [SpeakiRowSnapshot] = []
    @Published private(set) var npcCharacters: [NPCRowSnapshot] = []
    @Published private(set) var itemCooldownSeconds: [String: Int] = [:]
    @Published private(set) var recentMessages: [String] = []
    @Published private(set) var highlightedCharName: String? = nil

    // UI ナビゲーション・パネル状態
    @Published var activeSidebarTab: SidebarTab = .items
    @Published var selectedPlacementItemId: String? = nil
    @Published var selectedPlacementItemType: String = "item"
    @Published var isPlaytestPanelOpen: Bool = false
    @Published var isObservationWindowOpen: Bool = false
    @Published private(set) var autoRotateObservationTarget: Bool = true
    @Published private(set) var observationNextSwitchSec: Int = Int(GameConstants.observationRotateIntervalSec)
    @Published var activeModal: ActiveModal? = nil

    private var quitObserver: NSObjectProtocol?

    init() {
        let loadedCatalog = (try? GameCatalog.loadBundledOrWorkspace())
            ?? GameCatalog(assets: [:], items: [:], unlockData: [:], jobs: [:], brokenHobagiSounds: [], messages: [:])
        let assetsURL = AssetTextureStore.discoverAssetsRootURL()
        let audioService = AVAudioService(resourcesBaseURL: assetsURL)
        let gameWorld = GameWorld(catalog: loadedCatalog, audio: audioService)
        let texStore = AssetTextureStore(assetsRootURL: assetsURL)
        let skScene = SpeakiRoomScene(world: gameWorld, textures: texStore)

        self.catalog = loadedCatalog
        self.audio = audioService
        self.world = gameWorld
        self.textures = texStore
        self.scene = skScene

        gameWorld.onUIInvalidate = { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncSnapshotFromWorld()
            }
        }
        skScene.onPeriodicUIUpdate = { [weak self] in
            self?.syncSnapshotFromWorld()
        }
        skScene.onClickPlaceAt = { [weak self] logicalPoint in
            guard let self, let selectedId = self.selectedPlacementItemId else { return false }
            self.placeItem(id: selectedId, type: self.selectedPlacementItemType, at: logicalPoint)
            self.selectedPlacementItemId = nil
            return true
        }

        self.quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = self.world.save.saveNow()
                self.world.diagnostics.logShutdown(world: self.world)
            }
        }

        gameWorld.diagnostics.logStartup(world: gameWorld)
        syncSnapshotFromWorld()
    }

    deinit {
        if let obs = quitObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - 4Hz UI 同期（ダーティチェック付き）
    func syncSnapshotFromWorld() {
        if isGameStarted != world.isGameStarted { isGameStarted = world.isGameStarted }
        if isGameCleared != world.isGameCleared {
            isGameCleared = world.isGameCleared
            if world.isGameCleared {
                isGameClearOverlayDismissed = false
            }
        }
        if gameMode != world.gameMode { gameMode = world.gameMode }
        if plastics != world.plastics { plastics = world.plastics }
        if abs(happiness - world.happiness) > 0.05 { happiness = world.happiness }
        if abs(maxHappiness - world.maxHappiness) > 0.05 { maxHappiness = world.maxHappiness }
        if isGiftUIVisible != world.isGiftUIVisible { isGiftUIVisible = world.isGiftUIVisible }
        if highlightedCharId != world.highlightedCharId { highlightedCharId = world.highlightedCharId }
        if abs(globalCharScale - world.globalCharScale) > 0.001 { globalCharScale = world.globalCharScale }
        if overlapSettings != world.overlapSettings { overlapSettings = world.overlapSettings }
        if chatGain != world.chatGain { chatGain = world.chatGain }
        if abs(chatFrequency - world.chatFrequency) > 0.001 { chatFrequency = world.chatFrequency }
        if abs(bgmVolume - audio.bgmVolume) > 0.001 { bgmVolume = audio.bgmVolume }
        if isBGMMuted != audio.isBGMMuted { isBGMMuted = audio.isBGMMuted }
        if abs(voiceVolume - audio.voiceVolume) > 0.001 { voiceVolume = audio.voiceVolume }
        if isVoiceMuted != audio.isVoiceMuted { isVoiceMuted = audio.isVoiceMuted }
        if lastSavedAt != world.save.lastSavedAt { lastSavedAt = world.save.lastSavedAt }
        if !world.isGameStarted {
            let summary = world.save.getSaveSummary()
            if saveSummary != summary { saveSummary = summary }
        }
        if unlocks != world.unlocks { unlocks = world.unlocks }
        if settings != world.settings { settings = world.settings }
        if playtestConfig != world.playtestConfig { playtestConfig = world.playtestConfig }
        if effectiveHungerDecayLv != world.effectiveHungerDecayLv { effectiveHungerDecayLv = world.effectiveHungerDecayLv }
        if effectiveAffectionDecayLv != world.effectiveAffectionDecayLv { effectiveAffectionDecayLv = world.effectiveAffectionDecayLv }
        if effectiveReloadReductionLv != world.effectiveReloadReductionLv { effectiveReloadReductionLv = world.effectiveReloadReductionLv }
        if totalDeathCount != world.totalDeathCount { totalDeathCount = world.totalDeathCount }
        if npcNeedsPlasticResummon != world.npcNeedsPlasticResummon { npcNeedsPlasticResummon = world.npcNeedsPlasticResummon }

        var nextNpcCooldowns: [String: Int] = [:]
        for (key, ms) in world.npcReturnCooldownsRemainingMs where ms > 0 {
            nextNpcCooldowns[key] = Int(ceil(ms / 1000.0))
        }
        if npcReturnCooldownSeconds != nextNpcCooldowns {
            npcReturnCooldownSeconds = nextNpcCooldowns
        }

        let nextPlayable: [SpeakiRowSnapshot] = world.characters.compactMap { c in
            guard c.kind.isPlayable else { return nil }
            return SpeakiRowSnapshot(
                id: c.id,
                kind: c.kind,
                name: c.name,
                stateLabel: displayStateLabel(for: c),
                isFearful: c.stats.friendship <= GameConstants.fearfulThreshold,
                isInChat: world.social.isInChat(c),
                isHighlighted: world.highlightedCharId == c.id,
                friendship: c.stats.friendship,
                hunger: c.stats.hunger,
                mood: c.stats.mood,
                sizeScale: c.stats.sizeScale
            )
        }
        if playableCharacters != nextPlayable {
            playableCharacters = nextPlayable
        }

        let nextNPCs: [NPCRowSnapshot] = world.characters.compactMap { c in
            guard !c.kind.isPlayable else { return nil }
            let completed = (c as? NPCCharacter)?.completedActions ?? 0
            let maxAct: Int
            if c is FeederNPC {
                maxAct = world.playtestConfig.feederMaxActions
            } else if c is ItemDropperNPC && CharacterKind.persistentNPCs.contains(c.kind) {
                maxAct = world.playtestConfig.helperNPCMaxActions
            } else {
                maxAct = 0
            }
            return NPCRowSnapshot(
                id: c.id,
                characterType: c.characterType,
                name: c.name,
                stateLabel: displayStateLabel(for: c),
                sizeScale: c.stats.sizeScale,
                completedActions: completed,
                maxActions: maxAct
            )
        }
        if npcCharacters != nextNPCs {
            npcCharacters = nextNPCs
        }

        var nextCooldowns: [String: Int] = [:]
        for (itemId, ms) in world.items.itemCooldownsRemainingMs where ms > 0 {
            nextCooldowns[itemId] = Int(ceil(ms / 1000.0))
        }
        if itemCooldownSeconds != nextCooldowns {
            itemCooldownSeconds = nextCooldowns
        }

        if recentMessages != world.messages.recentMessages {
            recentMessages = world.messages.recentMessages
        }

        let hiName = world.highlightedCharId.flatMap { hid in
            world.characters.first(where: { $0.id == hid })?.name
        }
        if highlightedCharName != hiName {
            highlightedCharName = hiName
        }
        if isObservationWindowOpen != world.isObservationWindowOpen {
            isObservationWindowOpen = world.isObservationWindowOpen
        }
        if autoRotateObservationTarget != world.autoRotateObservationTarget {
            autoRotateObservationTarget = world.autoRotateObservationTarget
        }
        let nextSwitchSec = max(0, Int(ceil((world.observationRotateIntervalMs - world.observationRotateElapsedMs) / 1000.0)))
        if observationNextSwitchSec != nextSwitchSec {
            observationNextSwitchSec = nextSwitchSec
        }
    }

    private func displayStateLabel(for char: CharacterEntity) -> String {
        if world.social.isInChat(char) { return "おしゃべり中" }
        switch char.state {
        case .idle: return "のんびり中"
        case .walking: return "お散歩中"
        case .giftLeaving, .giftSearching, .giftReturning: return "おつかい中"
        case .giftWaitForUserReaction, .giftReaction, .giftTimeout: return "プレゼント"
        case .itemApproaching, .itemAction: return "あそび/食事中"
        case .userInteracting: return "ふれあい中"
        case .gameApproaching, .gameReaction: return "なかよし交流"
        case .abilityAction: return "お手伝い中"
        case .dying: return "……"
        }
    }

    // MARK: - ゲーム制御・UI操作
    func startNewGame(mode: GameMode) {
        isGameClearOverlayDismissed = false
        activeModal = nil
        world.startNewGame(mode: mode)
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func resumeSavedGame() {
        isGameClearOverlayDismissed = false
        activeModal = nil
        _ = world.resumeSavedGame()
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func resetSaveAndRestartToTitle() {
        activeModal = nil
        isPlaytestPanelOpen = false
        setObservationWindowOpen(false)
        selectedPlacementItemId = nil
        world.resetSaveAndRestartToTitle()
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func saveNow() {
        _ = world.save.saveNow()
        syncSnapshotFromWorld()
    }

    func toggleSelectPlacementItem(id: String, type: String = "item") {
        if type == "job" {
            selectedPlacementItemId = nil
            _ = world.items.addItem(id: id, type: "job", x: world.roomSize.width / 2.0, y: 100.0)
            syncSnapshotFromWorld()
            return
        }
        if selectedPlacementItemId == id {
            selectedPlacementItemId = nil
        } else {
            selectedPlacementItemId = id
            selectedPlacementItemType = type
        }
    }

    func placeItem(id: String, type: String = "item", at logical: LogicalPoint) {
        _ = world.items.addItem(id: id, type: type, x: logical.x, y: logical.y)
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func unlockFeature(_ id: String, price: Int) {
        _ = world.unlockFeature(id, price: price)
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func toggleFeature(_ id: String) {
        world.toggleFeature(id)
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func renameCharacter(id: Int, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        world.renameSpeaki(id: id, newName: trimmed)
        syncSnapshotFromWorld()
    }

    func toggleHighlight(id: Int) {
        world.toggleHighlight(id: id)
        if world.highlightedCharId != nil {
            setObservationWindowOpen(true)
        }
        syncSnapshotFromWorld()
    }

    func setObservationWindowOpen(_ open: Bool) {
        world.setObservationWindowOpen(open)
        syncSnapshotFromWorld()
    }

    func toggleObservationWindow() {
        setObservationWindowOpen(!world.isObservationWindowOpen)
    }

    func toggleAutoRotateObservation() {
        world.setAutoRotateObservationTarget(!world.autoRotateObservationTarget)
        syncSnapshotFromWorld()
    }

    func setCharacterScale(id: Int, scale: Double) {
        if let char = world.characters.first(where: { $0.id == id }) {
            _ = char.stats.setScale(scale)
            world.scheduleAutoSave()
            syncSnapshotFromWorld()
        }
    }

    func setAllCharactersScale(_ scale: Double) {
        _ = world.setAllCharactersScale(scale)
        syncSnapshotFromWorld()
    }

    func setOverlapSettings(_ next: OverlapSettings) {
        _ = world.setOverlapSettings(next)
        syncSnapshotFromWorld()
    }

    func applyOverlapPreset(_ preset: OverlapPreset) {
        setOverlapSettings(preset.settings)
    }

    func setChatGain(_ value: Int) {
        _ = world.social.setChatGain(value)
        syncSnapshotFromWorld()
    }

    func setChatFrequency(_ value: Double) {
        _ = world.social.setChatFrequency(value)
        syncSnapshotFromWorld()
    }

    func applyChatFreqPreset(_ preset: ChatFreqPreset) {
        setChatFrequency(preset.multiplier)
    }

    func setBGMVolume(_ value: Double) {
        _ = audio.setBGMVolume(value, persist: true)
        syncSnapshotFromWorld()
    }

    func toggleBGMMute() {
        _ = audio.toggleBGMMute()
        syncSnapshotFromWorld()
    }

    func setVoiceVolume(_ value: Double) {
        _ = audio.setVoiceVolume(value, persist: true)
        syncSnapshotFromWorld()
    }

    func toggleVoiceMute() {
        _ = audio.toggleVoiceMute()
        syncSnapshotFromWorld()
    }

    func acceptGift() {
        world.acceptGiftReaction()
        syncSnapshotFromWorld()
    }

    func togglePlaytestPanel() {
        isPlaytestPanelOpen.toggle()
    }

    func setPlaytestConfig(_ next: PlaytestConfig) {
        _ = world.setPlaytestConfig(next)
        scene.forceSyncNow()
        syncSnapshotFromWorld()
    }

    func applyPlaytestPreset(_ preset: PlaytestPreset) {
        let next = preset.applied(to: playtestConfig)
        setPlaytestConfig(next)
    }

    func setActiveMitigationLevel(id: String, level: Int) {
        world.setActiveMitigationLevel(id: id, level: level)
        syncSnapshotFromWorld()
    }

    func copyPlaytestConfigToClipboard() {
        let json = world.exportPlaytestConfigJSON()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(json, forType: .string)
    }

    func effectiveLevel(for unlockId: String) -> Int {
        switch unlockId {
        case "hungerDecay": return effectiveHungerDecayLv
        case "affectionDecay": return effectiveAffectionDecayLv
        case "cooldownReduction": return effectiveReloadReductionLv
        default: return 0
        }
    }

    func unlockedLevel(for unlockId: String) -> Int {
        switch unlockId {
        case "hungerDecay": return unlocks.hungerDecayLv
        case "affectionDecay": return unlocks.affectionDecayLv
        case "cooldownReduction": return unlocks.reloadReductionLv
        default: return 0
        }
    }

    func maxCapLevel(for unlockId: String) -> Int {
        switch unlockId {
        case "hungerDecay", "affectionDecay": return 4
        case "cooldownReduction": return 20
        default: return 0
        }
    }

    func maxTunableLevel(for unlockId: String) -> Int {
        if playtestConfig.allowUnrestrictedLevelTuning {
            return maxCapLevel(for: unlockId)
        }
        return unlockedLevel(for: unlockId)
    }

    func isLevelUnlock(_ unlockId: String) -> Bool {
        ["hungerDecay", "affectionDecay", "cooldownReduction"].contains(unlockId)
    }

    func needsPlasticResummon(for unlockId: String) -> Bool {
        let key = (unlockId == "feeder") ? "posher" : unlockId
        return npcNeedsPlasticResummon.contains(key)
    }

    var sortedMenuItems: [(id: String, def: ItemDefinition)] {
        let order: [String] = [
            "Candy", "Mocaron", "ToyPumpkin", "Wimple",
            "AnimalCan", "Shionmelone", "LeviDriver", "MasterStatue",
            "BrokenHobagi", "StrangeRecord1", "LeetsHead"
        ]
        return catalog.items
            .filter { id, def in
                if def.showInMenu == true { return true }
                if def.isLockedItem == true {
                    return unlocks.itemUnlocks[id] == true
                }
                return false
            }
            .sorted { lhs, rhs in
                let li = order.firstIndex(of: lhs.key) ?? 999
                let ri = order.firstIndex(of: rhs.key) ?? 999
                if li != ri { return li < ri }
                return lhs.key < rhs.key
            }
            .map { (id: $0.key, def: $0.value) }
    }

    func isUnlockPurchased(_ id: String) -> Bool {
        switch id {
        case "feeder": return unlocks.feeder
        case "autoReceive": return unlocks.autoReceive
        case "growthStop": return unlocks.growthStop
        case "uninse": return unlocks.uninse
        case "chickenspeaki": return unlocks.chickenspeaki
        case "sheepspeaki": return unlocks.sheepspeaki
        case "poemervivi": return unlocks.poemervivi
        case "hobagispeaki": return unlocks.hobagispeaki
        case "hungerDecay": return unlocks.hungerDecayLv >= 4
        case "affectionDecay": return unlocks.affectionDecayLv >= 4
        case "cooldownReduction": return unlocks.reloadReductionLv >= 20
        default:
            if id.hasPrefix("item_") {
                return unlocks.itemUnlocks[String(id.dropFirst(5))] == true
            }
            return false
        }
    }

    func isToggleableUnlock(_ id: String) -> Bool {
        ["feeder", "autoReceive", "growthStop", "uninse", "chickenspeaki", "sheepspeaki", "poemervivi", "hobagispeaki"].contains(id)
    }

    func isUnlockEnabled(_ id: String) -> Bool {
        switch id {
        case "feeder": return settings.feederEnabled
        case "autoReceive": return settings.autoReceiveEnabled
        case "growthStop": return settings.growthStopEnabled
        default: return settings.isNPCEnabled(id)
        }
    }

    func unlockLevelText(_ id: String) -> String? {
        switch id {
        case "hungerDecay": return "Lv.\(unlocks.hungerDecayLv) / 4"
        case "affectionDecay": return "Lv.\(unlocks.affectionDecayLv) / 4"
        case "cooldownReduction": return "Lv.\(unlocks.reloadReductionLv) / 20"
        default: return nil
        }
    }

    var sortedUnlockEntries: [(id: String, name: String, desc: String, price: Int)] {
        var entries: [(id: String, name: String, desc: String, price: Int)] = []
        let unlockOrder = [
            "feeder", "hungerDecay", "affectionDecay", "autoReceive", "cooldownReduction",
            "growthStop", "uninse", "chickenspeaki", "sheepspeaki", "poemervivi", "hobagispeaki"
        ]
        for key in unlockOrder {
            if let def = catalog.unlockData[key] {
                entries.append((id: key, name: def.name, desc: def.desc, price: def.price))
            }
        }
        for (itemId, def) in catalog.items where def.isLockedItem == true {
            entries.append((
                id: "item_\(itemId)",
                name: def.name,
                desc: def.unlockDesc ?? "ショップ/アイテム欄に追加されます。",
                price: def.unlockPrice ?? 5
            ))
        }
        return entries
    }

    var tutorialPages: [URL] {
        (1...10).compactMap { idx in
            textures.resolveURL(for: "discriptions/d\(idx).png")
        }
    }
}
