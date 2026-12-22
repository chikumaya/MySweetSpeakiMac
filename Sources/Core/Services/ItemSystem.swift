import Foundation

/// アイテムの配置・寿命・変形・NPC召喚・消失音（1アイテム1回）を管理するクラス
public final class ItemSystem {
    private unowned let world: GameWorld
    public var placedItems: [ItemEntity] = []
    public var itemCooldownsRemainingMs: [String: Double] = [:]
    private var missingSoundClaimedItems: Set<UUID> = []

    public init(world: GameWorld) {
        self.world = world
    }

    public func clearMissingSoundClaims() {
        missingSoundClaimedItems.removeAll()
    }

    public static func deathWimpleRingRadius(for character: CharacterEntity, item: ItemEntity) -> Double {
        let itemHalf = item.scaledSize * 0.5
        let charClearance = max(character.stats.scaledSize * 0.5, character.stats.hitRadius)
        return itemHalf + charClearance + 16.0 * character.stats.sizeScale
    }

    public static func isPermanentPlaceableItem(_ def: ItemDefinition, id: String) -> Bool {
        def.isFood != true &&
        def.durability == nil &&
        def.nutrition == nil &&
        def.lifespan == nil &&
        def.transform == nil &&
        !id.hasPrefix("NPC_action_") &&
        !GameConstants.wimpleItemIDs.contains(id)
    }

    public func syncPermanentItemsDurability(maxUses: Int) {
        for item in placedItems {
            guard let def = world.catalog.items[item.id],
                  Self.isPermanentPlaceableItem(def, id: item.id) else { continue }
            if maxUses <= 0 {
                item.maxDurability = -1
                item.durability = -1
            } else {
                item.maxDurability = maxUses
                if item.durability <= 0 || item.durability > maxUses {
                    item.durability = maxUses
                }
            }
        }
    }

    @discardableResult
    public func addItem(id rawId: String, type: String = "item", x: Double, y: Double, explicitScale: Double? = nil) -> ItemEntity? {
        var id = rawId

        if (itemCooldownsRemainingMs[id] ?? 0) > 0 {
            _ = world.audio.playSound(fileName: "アーウ.mp3", pitch: 0.5)
            return nil
        }

        if type == "job" {
            if let job = world.catalog.jobs[id] {
                world.callNPC(kindRaw: job.npcType)
            }
            return nil
        }

        var def: ItemDefinition?
        if id == "RandomGift" {
            guard world.plastics > 0 else {
                _ = world.audio.playSound(fileName: "アーウ.mp3", pitch: 0.5)
                return nil
            }
            let lockedPool = world.catalog.items.filter { $0.value.isLockedItem == true }
            guard let picked = lockedPool.randomElement() else { return nil }
            id = picked.key
            def = picked.value
            world.plastics -= 1
            world.onCatalogOrPlasticsChanged()
        } else {
            def = world.catalog.items[id]
        }

        guard let itemDef = def else { return nil }

        // 教主像はフィールドに1つのみ
        if id == "MasterStatue" {
            if let existing = placedItems.first(where: { $0.id == "MasterStatue" }) {
                _ = removeItem(existing)
            }
        }

        let isWimple = GameConstants.wimpleItemIDs.contains(id)
        let defaultScale = isWimple ? world.globalCharScale : world.globalNPCItemScale
        let itemScale = GameConstants.clampScale(explicitScale ?? defaultScale)
        let item = ItemEntity(id: id, definition: itemDef, x: x, y: y, type: itemDef.type ?? type, sizeScale: itemScale, isInitialGift: true)
        if Self.isPermanentPlaceableItem(itemDef, id: id) && world.playtestConfig.permanentItemMaxUses > 0 {
            item.maxDurability = world.playtestConfig.permanentItemMaxUses
            item.durability = item.maxDurability
        }

        if let reload = itemDef.reloadTime, reload > 0 {
            let reduction = Double(world.effectiveReloadReductionLv) * 1000.0
            itemCooldownsRemainingMs[id] = max(500.0, reload - reduction)
        }

        placedItems.append(item)
        world.scheduleAutoSave()

        if let summon = itemDef.summonNPC {
            handleNPCSummon(x: x, y: y, config: summon)
        }

        if let snd = itemDef.soundfile, !snd.isEmpty {
            _ = world.audio.playSound(fileName: snd, pitch: itemDef.pitch ?? 1.0)
        }

        if itemDef.ignoreReaction == true {
            return item
        }

        let isFood = itemDef.isFood == true
        var eligible: [CharacterEntity] = []
        for speaki in world.characters where speaki.hasEmotion {
            let dist = hypot(speaki.pos.x - x, speaki.pos.y - y)
            var baseRange = 500.0
            var chance = 1.0
            if id == "MasterStatue" {
                if speaki.stats.friendship <= 0 { continue }
                baseRange = 500.0 + speaki.stats.friendship * 30.0
                chance = speaki.stats.friendship / 50.0
            }

            let range: Double
            if isFood {
                range = world.playtestConfig.foodReactionRadius
            } else if id == "DeathWimple" {
                range = max(
                    speaki.stats.itemReactionRange(baseRange: baseRange) * world.playtestConfig.itemReactionRangeScale,
                    world.playtestConfig.griefShockRadius
                )
            } else {
                range = speaki.stats.itemReactionRange(baseRange: baseRange) * world.playtestConfig.itemReactionRangeScale
            }
            guard dist <= range, Double.random(in: 0..<1) <= chance else { continue }

            if speaki.stats.friendship <= GameConstants.fearfulThreshold && !isFood { continue }
            if speaki.stats.hunger <= 0 && !isFood { continue }
            if speaki.stats.hunger >= 90 && isFood { continue }
            if speaki.kind == .baby { continue }

            let nonInterruptible: Set<CharacterState> = [
                .giftSearching, .giftLeaving, .giftReturning,
                .giftWaitForUserReaction, .giftReaction, .giftTimeout,
                .userInteracting, .itemAction, .dying
            ]
            if nonInterruptible.contains(speaki.state) { continue }

            // おしゃべり(CHAT)中は通常アイテム配置では中断しない（「叩く」・仲間の死/DeathWimple で中止）
            if id != "DeathWimple" && world.social.isInChat(speaki) { continue }

            eligible.append(speaki)
        }

        if id == "DeathWimple" {
            eligible.sort {
                atan2($0.pos.y - y, $0.pos.x - x) < atan2($1.pos.y - y, $1.pos.x - x)
            }
            let count = eligible.count
            let baseAngle: Double = {
                guard let first = eligible.first else { return 0.0 }
                let dx = first.pos.x - x
                let dy = first.pos.y - y
                return hypot(dx, dy) > 0.001 ? atan2(dy, dx) : 0.0
            }()
            for (idx, speaki) in eligible.enumerated() {
                if speaki.state.isGiftEvent || speaki.state == .itemApproaching || speaki.state == .itemAction {
                    speaki.pushStateStack(speaki.state)
                }
                if speaki.state.isSocial {
                    _ = world.social.cancelSocialInteraction(speaki, skipSelfReset: true)
                }
                let slotAngle = baseAngle + (2.0 * .pi / Double(max(1, count))) * Double(idx)
                let ringRadius = Self.deathWimpleRingRadius(for: speaki, item: item)
                speaki.approachItem(
                    item,
                    offset: ringRadius / max(0.1, speaki.stats.sizeScale),
                    preferredAngle: slotAngle,
                    forceOutsideRadius: true,
                    world: world
                )
            }
        } else {
            for speaki in eligible {
                if speaki.state.isGiftEvent || speaki.state == .itemApproaching || speaki.state == .itemAction {
                    speaki.pushStateStack(speaki.state)
                }
                if speaki.state.isSocial {
                    _ = world.social.cancelSocialInteraction(speaki, skipSelfReset: true)
                }

                speaki.approachItem(item, offset: 50.0, world: world)
            }
        }

        return item
    }

    private func handleNPCSummon(x: Double, y: Double, config: SummonNPCConfig) {
        let dur = config.duration ?? 5000.0
        let offX = config.offsetX ?? 0.0
        let offY = config.offsetY ?? 0.0
        if let npc = world.spawnCharacter(kindRaw: config.npcType, x: x + offX, y: y + offY) {
            world.scheduleTransientRemoval(charId: npc.id, delayMs: dur)
        }
    }

    public func update(dtMs: Double) {
        for (id, rem) in itemCooldownsRemainingMs {
            let next = rem - dtMs
            if next <= 0 {
                itemCooldownsRemainingMs.removeValue(forKey: id)
            } else {
                itemCooldownsRemainingMs[id] = next
            }
        }

        var nextItems: [ItemEntity] = []
        for item in placedItems {
            let def = world.catalog.items[item.id]
            let transformOverrideMs: Double? = (item.id == "DeathWimple") ? (world.playtestConfig.griefSadDurationSec * 1000.0) : nil
            let res = item.update(dtMs: dtMs, definition: def, transformDurationOverrideMs: transformOverrideMs)
            switch res {
            case .delete:
                continue
            case .transform(let tr):
                if let spawnType = tr.isAdult {
                    let scale: Double? = GameConstants.wimpleItemIDs.contains(item.id) ? item.sizeScale : nil
                    _ = world.spawnCharacter(kindRaw: spawnType, x: item.pos.x, y: item.pos.y, explicitScale: scale)
                    world.scheduleAutoSave()
                    continue
                } else if let nextId = tr.nextId {
                    transformItem(item, to: nextId)
                    world.scheduleAutoSave()
                }
            case .none:
                break
            }

            if let carrier = item.carriedBy {
                item.pos = LogicalPoint(x: carrier.pos.x, y: carrier.pos.y - carrier.stats.scaledSize * 0.4)
            }
            nextItems.append(item)
        }
        placedItems = nextItems
    }

    private func transformItem(_ item: ItemEntity, to nextId: String) {
        guard let nextDef = world.catalog.items[nextId] else { return }
        item.id = nextId
        item.baseSize = nextDef.size ?? item.baseSize
        item.elapsedMs = 0
        if let snd = nextDef.soundfile, !snd.isEmpty {
            _ = world.audio.playSound(fileName: snd, pitch: nextDef.pitch ?? 1.0)
        }
        if let txt = nextDef.text, !txt.isEmpty {
            item.displayText = txt
            item.textDisplayRemainingMs = 15000
        }
        if let summon = nextDef.summonNPC {
            handleNPCSummon(x: item.pos.x, y: item.pos.y, config: summon)
        }
    }

    public func hasItemOnField(_ id: String) -> Bool {
        placedItems.contains { $0.id == id }
    }

    @discardableResult
    public func removeDeathWimpleAt(x: Double, y: Double) -> Bool {
        for idx in stride(from: placedItems.count - 1, through: 0, by: -1) {
            let candidate = placedItems[idx]
            if candidate.id == "DeathWimple" && candidate.isHit(x: x, y: y) {
                let removed = placedItems.remove(at: idx)
                world.clearGriefSadness(forDeceasedCharId: removed.sourceCharId)
                world.scheduleAutoSave()
                return true
            }
        }
        return false
    }

    @discardableResult
    public func removeItemAt(x: Double, y: Double) -> Bool {
        for idx in stride(from: placedItems.count - 1, through: 0, by: -1) {
            if placedItems[idx].isHit(x: x, y: y) {
                let removed = placedItems.remove(at: idx)
                if removed.id == "DeathWimple" {
                    world.clearGriefSadness(forDeceasedCharId: removed.sourceCharId)
                }
                world.scheduleAutoSave()
                return true
            }
        }
        return false
    }

    @discardableResult
    public func removeItem(_ item: ItemEntity) -> Bool {
        if let idx = placedItems.firstIndex(where: { $0 === item }) {
            placedItems.remove(at: idx)
            world.scheduleAutoSave()
            return true
        }
        return false
    }

    public func restoreItem(_ saved: SavedItemRecord) -> ItemEntity? {
        guard let def = world.catalog.items[saved.id], !saved.id.hasPrefix("NPC_action_") else { return nil }
        let isWimple = GameConstants.wimpleItemIDs.contains(saved.id)
        let scale = GameConstants.clampScale(isWimple ? world.globalCharScale : world.globalNPCItemScale)
        let item = ItemEntity(
            id: saved.id,
            definition: def,
            x: saved.x,
            y: saved.y,
            type: saved.type,
            sizeScale: scale,
            isInitialGift: saved.isInitialGift
        )
        item.maxDurability = saved.maxDurability
        item.durability = saved.durability
        item.elapsedMs = max(0, saved.elapsedMs)
        item.textDisplayRemainingMs = 0
        placedItems.append(item)
        return item
    }

    /// キャラクターのアイテム使用リクエスト処理
    @discardableResult
    public func requestItemUsage(character: CharacterEntity, item: ItemEntity) -> Bool {
        guard placedItems.contains(where: { $0 === item }) else {
            // アイテム消失（他キャラに食べられた / 削除された）：機嫌 -1/秒 × 2秒、最初の1匹のみ音声再生
            character.stats.addMoodModifier(
                source: "item_missing",
                ratePerSec: GameConstants.itemMissingMoodRate,
                durationSec: GameConstants.itemMissingMoodDurationSec,
                minFriendship: GameConstants.naturalDecayMin
            )
            character.refreshMoodNow(world: world)
            character.emotion = .normal
            character.currentAction = "idle"
            character.actionDurationMs = 3000.0
            let firstClaim = missingSoundClaimedItems.insert(item.uuid).inserted
            character.suppressMissingItemSound = !firstClaim
            return false
        }

        character.suppressMissingItemSound = false
        character.currentAction = item.id

        let def = world.catalog.items[item.id]
        if item.id.hasPrefix("NPC_action_") {
            character.stats.addMoodModifier(
                source: "friend_npc",
                ratePerSec: GameConstants.friendNPCMoodRate,
                durationSec: GameConstants.friendNPCMoodDurationSec,
                minFriendship: GameConstants.naturalDecayMin
            )
            item.isInitialGift = false
        } else if item.isInitialGift, let fc = def?.friendshipChange, fc != 0 {
            character.stats.addMoodModifier(
                source: "item_\(item.id)",
                ratePerSec: fc / 2.0,
                durationSec: 2.0,
                minFriendship: GameConstants.naturalDecayMin
            )
            item.isInitialGift = false
        } else {
            let totalMood = (def?.moodGain ?? 0) + (def?.moodLoss ?? 0)
            if totalMood != 0 {
                let rate = max(-2.5, min(2.5, totalMood / 10.0))
                character.stats.addMoodModifier(
                    source: "item_\(item.id)",
                    ratePerSec: rate,
                    durationSec: 2.0,
                    minFriendship: GameConstants.naturalDecayMin
                )
            }
        }

        if def?.isFood == true {
            if let nutrition = def?.nutrition {
                character.stats.hunger = min(100.0, character.stats.hunger + nutrition)
            }
            if item.consume() {
                if let idx = placedItems.firstIndex(where: { $0 === item }) {
                    placedItems.remove(at: idx)
                }
            }
            world.scheduleAutoSave()
        } else {
            let boredomMs = world.playtestConfig.itemBoredomCooldownSec * 1000.0
            if boredomMs > 0 && item.id != "DeathWimple" {
                character.itemBoredomRemainingMs[item.uuid] = boredomMs
            }
            if item.maxDurability > 0 {
                if item.consume() {
                    if let idx = placedItems.firstIndex(where: { $0 === item }) {
                        placedItems.remove(at: idx)
                    }
                    if let name = def?.name.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                        world.messages.logSystemEvent("\(name)は使い切られました")
                    }
                }
                world.scheduleAutoSave()
            }
        }

        character.refreshMoodNow(world: world)
        character.updateBaseEmotion()

        character.actionDurationMs = 3000.0
        return true
    }
}
