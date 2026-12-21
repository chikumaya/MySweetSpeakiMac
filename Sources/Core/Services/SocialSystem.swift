import Foundation

/// 交流（おしゃべり、お菓子配り、なだめ等）の中央管理クラス
public final class SocialSystem {
    private unowned let world: GameWorld
    public var timeSinceLastSocialMs: Double = 2000.0

    public init(world: GameWorld) {
        self.world = world
    }

    public func update(dtMs: Double) {
        timeSinceLastSocialMs += dtMs
    }

    public func getChatGain() -> Int {
        GameConstants.sanitizeChatGain(world.chatGain)
    }

    @discardableResult
    public func setChatGain(_ value: Int) -> Int {
        let s = GameConstants.sanitizeChatGain(value)
        world.chatGain = s
        world.scheduleAutoSave()
        return s
    }

    public func getChatFrequency() -> Double {
        GameConstants.sanitizeChatFrequency(world.chatFrequency, fallback: GameConstants.chatFreqDefault)
    }

    @discardableResult
    public func setChatFrequency(_ value: Double) -> Double {
        let s = GameConstants.sanitizeChatFrequency(value, fallback: getChatFrequency())
        world.chatFrequency = s
        world.scheduleAutoSave()
        return s
    }

    public func getSocialRequestParams(baseIntervalMs: Double, baseChance: Double) -> (intervalMs: Double, chance: Double, allowAutoChat: Bool) {
        let freq = getChatFrequency()
        if freq <= 0 {
            return (baseIntervalMs, baseChance, false)
        }
        if freq <= 1.0 {
            return (baseIntervalMs, baseChance * freq, true)
        }
        let factor = sqrt(freq)
        return (
            max(1500.0, (baseIntervalMs / factor).rounded()),
            min(1.0, baseChance * factor),
            true
        )
    }

    public func isInChat(_ char: CharacterEntity) -> Bool {
        guard char.state.isSocial else { return false }
        let opts = char.socialConfig?.options ?? char.activeSocialOptions
        return opts?.id == "CHAT"
    }

    private struct SocialTemplate {
        let id: String
        let priority: Int
        let canTrigger: (CharacterEntity, CharacterEntity) -> Bool
        let execute: (CharacterEntity, CharacterEntity) -> Void
    }

    private func buildTemplates() -> [SocialTemplate] {
        [
            SocialTemplate(
                id: "CRYING",
                priority: 20,
                canTrigger: { a, b in
                    a.kind == .baby && a.stats.friendship <= -10 &&
                    (b.kind == .speaki || b.kind == .child) && b.stats.hunger > 30 && b.stats.friendship >= 0
                },
                execute: { [weak self] baby, adult in
                    self?.triggerDirectedSocial(origin: baby, target: adult, options: SocialActionOptions(
                        id: "CRYING",
                        movementType: "TARGET_TO_ORIGIN",
                        sequence: [
                            SocialSequenceStep(origin: "sad", target: "happy"),
                            SocialSequenceStep(origin: "happy", target: "happy")
                        ],
                        onComplete: { [weak self, weak baby] _ in
                            guard let self, let baby else { return }
                            baby.stats.addMoodModifier(source: "social_crying", ratePerSec: 2.5, durationSec: 4.0)
                            baby.refreshMoodNow(world: self.world)
                            baby.updateBaseEmotion()
                        }
                    ))
                }
            ),
            SocialTemplate(
                id: "PLAY_PUMPKIN",
                priority: 18,
                canTrigger: { [weak self] a, b in
                    guard let self, a.kind == .speaki, b.kind == .speaki,
                          a.stats.mood >= GameConstants.moodSadThreshold,
                          b.stats.mood >= GameConstants.moodSadThreshold else { return false }
                    let range = a.stats.itemReactionRange(baseRange: 200.0)
                    return self.world.items.placedItems.contains {
                        ($0.id == "ToyPumpkin" || $0.id == "MasterStatue") && a.pos.distance(to: $0.pos) < range
                    }
                },
                execute: { [weak self] a, b in
                    self?.startInteraction(a, b, options: SocialActionOptions(
                        id: "PLAY_PUMPKIN",
                        sequence: [
                            SocialSequenceStep(origin: "performance.action.hop", target: "performance.action.jump"),
                            SocialSequenceStep(origin: "performance.action.dance", target: "performance.action.hop")
                        ],
                        onComplete: { [weak self] char in
                            guard let self else { return }
                            char.stats.addMoodModifier(source: "social_play_pumpkin", ratePerSec: 2.5, durationSec: 2.0)
                            char.refreshMoodNow(world: self.world)
                        }
                    ))
                }
            ),
            SocialTemplate(
                id: "HAPPY_DANCE",
                priority: 15,
                canTrigger: { a, b in
                    a.kind == .speaki && b.kind == .speaki &&
                    a.stats.friendship >= 20 && b.stats.friendship >= 20 &&
                    a.stats.mood >= GameConstants.moodSadThreshold && b.stats.mood >= GameConstants.moodSadThreshold
                },
                execute: { [weak self] a, b in
                    self?.startInteraction(a, b, options: SocialActionOptions(
                        id: "HAPPY_DANCE",
                        sequence: [
                            SocialSequenceStep(origin: "performance.action.dance", target: "performance.action.hop"),
                            SocialSequenceStep(origin: "performance.action.hop", target: "performance.action.dance")
                        ],
                        onComplete: { [weak self] char in
                            guard let self else { return }
                            char.stats.addMoodModifier(source: "social_happy_dance", ratePerSec: 2.5, durationSec: 2.0)
                            char.refreshMoodNow(world: self.world)
                        }
                    ))
                }
            ),
            SocialTemplate(
                id: "SOOTHE",
                priority: 15,
                canTrigger: { a, b in
                    a.stats.mood < GameConstants.moodSadThreshold && a.kind == .child &&
                    b.kind == .speaki && b.stats.mood >= GameConstants.moodSadThreshold &&
                    b.stats.friendship >= 10 && b.stats.hunger > 0
                },
                execute: { [weak self] sadOne, helper in
                    self?.triggerDirectedSocial(origin: sadOne, target: helper, options: SocialActionOptions(
                        id: "SOOTHE",
                        movementType: "TARGET_TO_ORIGIN",
                        sequence: [
                            SocialSequenceStep(origin: "sad", target: "happy"),
                            SocialSequenceStep(origin: "sad", target: "happy"),
                            SocialSequenceStep(origin: "happy", target: "happy")
                        ],
                        onComplete: { [weak self, weak sadOne] r in
                            guard let self, r === sadOne else { return }
                            r.stats.addMoodModifier(source: "social_soothe", ratePerSec: 2.5, durationSec: 2.0)
                            r.refreshMoodNow(world: self.world)
                        }
                    ))
                }
            ),
            SocialTemplate(
                id: "BABY_CARE",
                priority: 15,
                canTrigger: { a, b in
                    a.kind == .baby && b.kind == .speaki && b.stats.hunger > 30
                },
                execute: { [weak self] baby, adult in
                    self?.triggerDirectedSocial(origin: baby, target: adult, options: SocialActionOptions(
                        id: "BABY_CARE",
                        movementType: "TARGET_TO_ORIGIN",
                        sequence: [
                            SocialSequenceStep(origin: "performance.action.eat", target: "performance.action.feed"),
                            SocialSequenceStep(origin: "performance.action.eat", target: "performance.action.feed")
                        ],
                        onComplete: { [weak self, weak baby] r in
                            guard let self, r === baby else { return }
                            r.stats.hunger = min(100.0, r.stats.hunger + 15.0)
                            r.stats.addMoodModifier(source: "social_baby_care", ratePerSec: 2.5, durationSec: 2.0)
                            r.refreshMoodNow(world: self.world)
                        }
                    ))
                }
            ),
            SocialTemplate(
                id: "GIVE_CANDY",
                priority: 10,
                canTrigger: { a, b in
                    a.kind != .baby && b.stats.hunger < 40 && a.stats.hunger > 60
                },
                execute: { [weak self] initiator, target in
                    self?.triggerDirectedSocial(origin: initiator, target: target, options: SocialActionOptions(
                        id: "GIVE_CANDY",
                        movementType: "TARGET_TO_ORIGIN",
                        footImage: "item_キャンディ.png",
                        sequence: [
                            SocialSequenceStep(origin: "performance.action.givecandy1", target: "sad"),
                            SocialSequenceStep(origin: "performance.action.givecandy1_2", target: "performance.action.givecandy2"),
                            SocialSequenceStep(origin: "happy", target: "performance.action.givecandy3"),
                            SocialSequenceStep(origin: "happy", target: "happy")
                        ],
                        onComplete: { [weak self] char in
                            guard let self else { return }
                            char.stats.hunger = min(100.0, char.stats.hunger + 15.0)
                            char.stats.addMoodModifier(source: "social_give_candy", ratePerSec: 2.5, durationSec: 2.0)
                            char.refreshMoodNow(world: self.world)
                        }
                    ))
                }
            ),
            SocialTemplate(
                id: "CHAT",
                priority: 1,
                canTrigger: { a, b in
                    a.pos.distance(to: b.pos) < 400.0 &&
                    !(a.kind == .baby && b.kind == .baby) &&
                    a.stats.hunger > 30 && b.stats.hunger > 30
                },
                execute: { [weak self] a, b in
                    guard let self else { return }
                    let durSec = GameConstants.chatMinDurationSec +
                        Double.random(in: 0...(GameConstants.chatMaxDurationSec - GameConstants.chatMinDurationSec))
                    self.startInteraction(a, b, options: SocialActionOptions(
                        id: "CHAT",
                        sequence: [
                            SocialSequenceStep(origin: "normal", target: "normal"),
                            SocialSequenceStep(origin: "normal", target: "normal"),
                            SocialSequenceStep(origin: "happy", target: "happy")
                        ],
                        durationMs: (durSec * 1000.0).rounded(),
                        moodTickIntervalMs: nil,
                        moodTickGain: nil,
                        friendshipTickGain: nil,
                        useLiveChatGain: true,
                        onComplete: nil
                    ))
                }
            )
        ]
    }

    @discardableResult
    public func requestSocialAction(initiator: CharacterEntity, target explicitTarget: CharacterEntity?, actionId: String? = nil) -> Bool {
        let target: CharacterEntity
        if let t = explicitTarget {
            target = t
        } else {
            let candidates = world.characters.filter { s in
                s !== initiator && s.canInteract && !s.state.isSocial && !s.isInteracting &&
                !s.state.isGiftEvent && s.state != .itemAction && s.state != .dying &&
                initiator.pos.distance(to: s.pos) < 800.0
            }
            guard let picked = candidates.randomElement() else { return false }
            target = picked
        }

        guard !initiator.state.isSocial, !target.state.isSocial else { return false }

        let chatFreq = getChatFrequency()
        let cooldownMs = (2000.0 / max(1.0, chatFreq)).rounded()
        if timeSinceLastSocialMs < cooldownMs { return false }

        let templates = buildTemplates()
        let selected: SocialTemplate?
        if let aid = actionId {
            selected = templates.first(where: { $0.id == aid && $0.canTrigger(initiator, target) })
        } else {
            let valid = templates.filter { t in
                if t.id == "CHAT" && chatFreq <= 0 { return false }
                return t.canTrigger(initiator, target)
            }
            selected = valid.max(by: { $0.priority < $1.priority })
        }

        guard let match = selected else { return false }
        match.execute(initiator, target)
        timeSinceLastSocialMs = 0
        return true
    }

    @discardableResult
    public func cancelSocialInteraction(_ char: CharacterEntity, skipSelfReset: Bool = false) -> Bool {
        guard char.state.isSocial || char.socialConfig != nil else { return false }
        let partner = char.socialConfig?.partner

        char.clearSocialState(world: world, resetState: !skipSelfReset, stopVoice: true)
        if let p = partner, p !== char, (p.socialConfig?.partner === char || p.state.isSocial) {
            p.clearSocialState(world: world, resetState: true, stopVoice: true)
        }
        timeSinceLastSocialMs = 0
        return true
    }

    private func pairSpacing(between a: CharacterEntity, and b: CharacterEntity, baseDistance: Double) -> Double {
        let minOverlap = world.overlapResolver.minOverlapDistance(between: a, and: b, settings: world.overlapSettings)
        let maxBound = max(baseDistance, world.roomSize.width - 120.0)
        return min(maxBound, max(baseDistance, ceil(minOverlap) + 12.0))
    }

    private func triggerDirectedSocial(origin: CharacterEntity, target: CharacterEntity, options: SocialActionOptions) {
        origin.pushStateStack(origin.state)
        target.pushStateStack(target.state)

        let targetMoves = (options.movementType == "TARGET_TO_ORIGIN")
        if targetMoves {
            target.state = .gameApproaching
            origin.state = .gameReaction
            target.socialConfig = SocialConfig(partner: origin, isInitiator: true, isOrigin: false, options: options)
            origin.socialConfig = SocialConfig(partner: target, isInitiator: false, isOrigin: true, options: options)
            target.isMySocialTurn = false
            origin.isMySocialTurn = true
        } else {
            origin.state = .gameApproaching
            target.state = .gameReaction
            origin.socialConfig = SocialConfig(partner: target, isInitiator: true, isOrigin: true, options: options)
            target.socialConfig = SocialConfig(partner: origin, isInitiator: false, isOrigin: false, options: options)
            origin.isMySocialTurn = false
            target.isMySocialTurn = true
        }

        origin.socialTurnCount = 0
        target.socialTurnCount = 0
        if let foot = options.footImage {
            origin.socialFootImage = foot
        }
        origin.showEmoji(targetMoves ? "💬" : "!")
        target.showEmoji(targetMoves ? "!" : "💬")
        origin.onStateChanged(to: origin.state, world: world)
        target.onStateChanged(to: target.state, world: world)

        world.messages.logSocialInteraction(initiator: origin, target: target, actionId: options.id)

        let maxX = max(40.0, world.roomSize.width - 40.0)
        let spacing = pairSpacing(between: origin, and: target, baseDistance: 120.0)
        if targetMoves {
            let side: Double = target.pos.x < origin.pos.x ? -spacing : spacing
            target.targetPos = LogicalPoint(x: max(40.0, min(maxX, origin.pos.x + side)), y: origin.pos.y)
            target.isDestinationSet = true
        } else {
            let side: Double = origin.pos.x < target.pos.x ? -spacing : spacing
            origin.targetPos = LogicalPoint(x: max(40.0, min(maxX, target.pos.x + side)), y: target.pos.y)
            origin.isDestinationSet = true
        }
    }

    public func startInteraction(_ a: CharacterEntity, _ b: CharacterEntity, options: SocialActionOptions) {
        let (char1, char2) = (a.pos.x <= b.pos.x) ? (a, b) : (b, a)
        let maxX = max(40.0, world.roomSize.width - 40.0)
        let spacing = pairSpacing(between: char1, and: char2, baseDistance: 160.0)
        let half = spacing / 2.0

        let t1: LogicalPoint
        let t2: LogicalPoint
        if char1.kind == .baby {
            t1 = char1.pos
            t2 = LogicalPoint(x: max(40.0, min(maxX, char1.pos.x + max(80.0, spacing))), y: char1.pos.y)
        } else if char2.kind == .baby {
            t1 = LogicalPoint(x: max(40.0, min(maxX, char2.pos.x - max(80.0, spacing))), y: char2.pos.y)
            t2 = char2.pos
        } else {
            let midX = (char1.pos.x + char2.pos.x) / 2.0
            let midY = (char1.pos.y + char2.pos.y) / 2.0
            t1 = LogicalPoint(x: max(40.0, min(maxX, midX - half)), y: midY)
            t2 = LogicalPoint(x: max(40.0, min(maxX, midX + half)), y: midY)
        }

        func configure(_ ch: CharacterEntity, dest: LogicalPoint, partner: CharacterEntity, isFirst: Bool) {
            ch.pushStateStack(ch.state)
            ch.state = .gameApproaching
            ch.isMySocialTurn = isFirst
            ch.socialTurnCount = 0
            ch.socialConfig = SocialConfig(partner: partner, isInitiator: isFirst, isOrigin: isFirst, options: options)
            if isFirst, let foot = options.footImage {
                ch.socialFootImage = foot
            }
            ch.showEmoji("💬")
            ch.onStateChanged(to: .gameApproaching, world: world)
            ch.targetPos = dest
            ch.isDestinationSet = true
        }

        configure(char1, dest: t1, partner: char2, isFirst: true)
        configure(char2, dest: t2, partner: char1, isFirst: false)
        world.messages.logSocialInteraction(initiator: char1, target: char2, actionId: options.id)
    }
}
