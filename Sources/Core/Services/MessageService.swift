import Foundation

/// 観察ウィンドウ向けのキャラクターメッセージ生成・3件保持を担当するクラス
public final class MessageService {
    private unowned let world: GameWorld
    private var stateThrottleRemainingMs: Double = 0
    private var interactionThrottleRemainingMs: Double = 0
    private var delayedTargetLogs: [(remainingMs: Double, target: CharacterEntity, text: String)] = []

    public private(set) var recentMessages: [String] = []

    public init(world: GameWorld) {
        self.world = world
    }

    public func update(dtMs: Double) {
        if stateThrottleRemainingMs > 0 { stateThrottleRemainingMs = max(0, stateThrottleRemainingMs - dtMs) }
        if interactionThrottleRemainingMs > 0 { interactionThrottleRemainingMs = max(0, interactionThrottleRemainingMs - dtMs) }

        if !delayedTargetLogs.isEmpty {
            var nextList: [(Double, CharacterEntity, String)] = []
            for entry in delayedTargetLogs {
                let rem = entry.remainingMs - dtMs
                if rem <= 0 {
                    appendMessage(entry.text)
                } else {
                    nextList.append((rem, entry.target, entry.text))
                }
            }
            delayedTargetLogs = nextList
        }
    }

    public func clear() {
        recentMessages.removeAll()
        delayedTargetLogs.removeAll()
        stateThrottleRemainingMs = 0
        interactionThrottleRemainingMs = 0
    }

    public func logStateChange(_ char: CharacterEntity) {
        guard isHighlighted(char), stateThrottleRemainingMs <= 0 else { return }
        let typeKey = char.kind == .baby ? "baby" : "speaki"
        guard let msgs = world.catalog.messages[typeKey] else { return }
        let category: StateMessageCategory? = (char.state == .idle) ? msgs.IDLE : (char.state == .walking ? msgs.WALKING : nil)

        var pool: [String] = []
        if let cat = category {
            if char.stats.hunger <= 30, let low = cat.hunger?.low {
                pool = low
            } else if char.stats.friendship <= -20, let low = cat.friendship?.low {
                pool = low
            } else {
                switch char.emotion {
                case .sad: pool = cat.default?.sad ?? []
                case .normal: pool = cat.default?.normal ?? []
                case .happy:
                    pool = cat.default?.happy ?? []
                    if char.stats.friendship >= 20, let h = cat.friendship?.high { pool += h }
                    if char.stats.hunger >= 70, let h = cat.hunger?.high { pool += h }
                }
            }
        } else if char.state == .giftLeaving {
            pool = msgs.GIFT_LEAVING ?? []
        } else if char.state == .giftReturning {
            pool = msgs.GIFT_RETURNING ?? []
        }

        if let picked = pool.randomElement() {
            appendMessage(picked)
            stateThrottleRemainingMs = 5000.0
        }
    }

    public func logUserInteraction(_ char: CharacterEntity, isHit: Bool) {
        guard isHighlighted(char), interactionThrottleRemainingMs <= 0 else { return }
        let typeKey = char.kind == .baby ? "baby" : "speaki"
        let pool = isHit
            ? world.catalog.messages[typeKey]?.USER_INTERACTING?.isHit
            : world.catalog.messages[typeKey]?.USER_INTERACTING?.isPetting
        if let picked = pool?.randomElement() {
            appendMessage(picked)
            interactionThrottleRemainingMs = 5000.0
        }
    }

    public func logItemReaction(_ char: CharacterEntity, item: ItemEntity) {
        guard isHighlighted(char) else { return }
        let typeKey = char.kind == .baby ? "baby" : "speaki"
        if let pool = world.catalog.messages[typeKey]?.ITEM_ACTION?[item.id], let picked = pool.randomElement() {
            appendMessage(picked)
        }
    }

    public func logSocialInteraction(initiator: CharacterEntity, target: CharacterEntity, actionId: String) {
        let initHi = isHighlighted(initiator)
        let targetHi = isHighlighted(target)
        guard initHi || targetHi else { return }

        let initKey = initiator.kind == .baby ? "baby" : "speaki"
        if initHi, let pool = world.catalog.messages[initKey]?.GAME_REACTION?[actionId]?.initiator,
           let picked = pool.randomElement() {
            let formatted = picked
                .replacingOccurrences(of: "{name}", with: initiator.name)
                .replacingOccurrences(of: "{targetName}", with: target.name)
            appendMessage(formatted)
        }

        let targetKey = target.kind == .baby ? "baby" : "speaki"
        if targetHi, let pool = world.catalog.messages[targetKey]?.GAME_REACTION?[actionId]?.target,
           let picked = pool.randomElement() {
            let formatted = picked
                .replacingOccurrences(of: "{name}", with: target.name)
                .replacingOccurrences(of: "{targetName}", with: initiator.name)
            delayedTargetLogs.append((1000.0, target, formatted))
        }
    }

    public func logDeath(_ char: CharacterEntity) {
        guard isHighlighted(char) else { return }
        appendMessage("その子はいなくなってしまった")
    }

    public func logGriefShock(bystander: CharacterEntity, deceased: CharacterEntity) {
        guard isHighlighted(bystander) else { return }
        appendMessage("\(deceased.name)との別れにショックを受けている…")
    }

    public func logSystemEvent(_ text: String) {
        appendMessage(text)
    }

    private func isHighlighted(_ char: CharacterEntity) -> Bool {
        world.highlightedCharId == char.id
    }

    private func appendMessage(_ text: String) {
        recentMessages.append(text)
        if recentMessages.count > 3 {
            recentMessages.removeFirst(recentMessages.count - 3)
        }
    }
}
