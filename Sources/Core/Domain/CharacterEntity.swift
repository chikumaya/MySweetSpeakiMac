import Foundation

/// 交流設定のランタイム状態
public final class SocialSequenceStep {
    public let origin: String
    public let target: String

    public init(origin: String, target: String) {
        self.origin = origin
        self.target = target
    }
}

public final class SocialActionOptions {
    public let id: String
    public let movementType: String
    public let footImage: String?
    public let sequence: [SocialSequenceStep]
    public var durationMs: Double?
    public var moodTickIntervalMs: Double?
    public var moodTickGain: Double?
    public var friendshipTickGain: Double?
    public var useLiveChatGain: Bool
    public var elapsedMs: Double = 0
    public var moodTickElapsedMs: Double = 0
    public var onComplete: ((CharacterEntity) -> Void)?

    public init(
        id: String,
        movementType: String = "BOTH",
        footImage: String? = nil,
        sequence: [SocialSequenceStep] = [],
        durationMs: Double? = nil,
        moodTickIntervalMs: Double? = nil,
        moodTickGain: Double? = nil,
        friendshipTickGain: Double? = nil,
        useLiveChatGain: Bool = false,
        onComplete: ((CharacterEntity) -> Void)? = nil
    ) {
        self.id = id
        self.movementType = movementType
        self.footImage = footImage
        self.sequence = sequence
        self.durationMs = durationMs
        self.moodTickIntervalMs = moodTickIntervalMs
        self.moodTickGain = moodTickGain
        self.friendshipTickGain = friendshipTickGain
        self.useLiveChatGain = useLiveChatGain
        self.onComplete = onComplete
    }
}

public final class SocialConfig {
    public weak var partner: CharacterEntity?
    public var isInitiator: Bool
    public var isOrigin: Bool
    public var options: SocialActionOptions?

    public init(partner: CharacterEntity?, isInitiator: Bool, isOrigin: Bool, options: SocialActionOptions?) {
        self.partner = partner
        self.isInitiator = isInitiator
        self.isOrigin = isOrigin
        self.options = options
    }
}

/// すべての動くキャラクターの基底クラス
public class CharacterEntity: Identifiable {
    public let id: Int
    public let kind: CharacterKind
    public var characterType: String { kind.rawValue }
    public var name: String

    // ポリシー注入による職責分離
    public let decayPolicy: StatDecayPolicy
    public let canInteract: Bool
    public var hasHunger: Bool { decayPolicy.hasHunger }
    public var hasEmotion: Bool { decayPolicy.hasEmotion }
    public var hasFriendshipDecay: Bool { decayPolicy.hasFriendshipDecay }

    public let stats: CharacterStats
    public let animator = MotionAnimator()

    // 座標・移動
    public var pos: LogicalPoint
    public var targetPos: LogicalPoint
    public var moveAngle: Double = 0
    public var baseSpeed: Double
    public var socialSpeed: Double? = nil
    public var facingLeft: Bool = true
    public var isDestinationSet: Bool = false
    public var bounceVx: Double = 0
    public var bounceVy: Double = 0
    public var collisionSlowdownRemainingMs: Double = 0.0
    public static let collisionSlowdownDurationMs: Double = 900.0

    // 状態機械（State パターン）
    public var state: CharacterState = .idle
    public private(set) var stateStack: [CharacterState] = []
    public var emotion: EmotionKind = .happy
    public var forcedEmotion: EmotionKind? = nil
    public var forcedEmotionRemainingMs: Double = 0
    public var currentAction: String = "idle"
    public var socialTurnCount: Int = 0
    public var isMySocialTurn: Bool = false
    public var isPendingDeletion: Bool = false
    public var isPendingEvolution: Bool = false
    public var isHappyGlowing: Bool = false
    public var criticalWailVoice: VoicePlaybackHandle? = nil
    public var isCriticalWailing: Bool {
        guard let voice = criticalWailVoice else { return false }
        return !voice.isEnded
    }

    // タイマー（dtMs 累積ベースでテスト決定性を確保）
    public var stateElapsedMs: Double = 0
    public var actionElapsedMs: Double = 0
    public var actionDurationMs: Double = 0
    public var waitDurationMs: Double = Double.random(in: 1000...5000)
    public var socialRequestElapsedMs: Double = -Double.random(in: 0...5000)
    public var stuckMoveElapsedMs: Double = 0
    public var lastStuckCheckPos: LogicalPoint
    public var heartSpawnElapsedMs: Double = 0
    public var pettingHeartElapsedMs: Double = 300
    public var dyingHighlightClearRemainingMs: Double? = nil
    public var postInteractionResetRemainingMs: Double? = nil

    // 見た目・音声状態
    public var currentAsset: AssetVariation?
    public var currentAssetKey: String = ""
    public var currentVoice: VoicePlaybackHandle?
    public var isPreparingVoice: Bool = false
    public var emojiOverlay: String? = nil
    public var emojiRemainingMs: Double? = nil
    public var socialFootImage: String? = nil
    private var recentAssetIndices: [String: [Int]] = [:]
    public var itemBoredomRemainingMs: [UUID: Double] = [:]

    // ユーザー操作・アイテム・交流状態
    public var isInteracting: Bool = false
    public var isPetting: Bool = false
    public var pettingActiveRemainingMs: Double = 0
    public var isActuallyDragging: Bool = false
    public var isMovingByDrag: Bool = false
    public var isDraggingMode: Bool = false
    public var startedWhileFearful: Bool = false
    public var isUpperHalfStart: Bool = false
    public var dragStartPos = LogicalPoint()
    public var lastMousePos = LogicalPoint()
    private var friendNPCTouchCooldowns: [Int: Double] = [:]

    public var targetItem: ItemEntity?
    public var activeItem: ItemEntity?
    public var carryingItem: ItemEntity?
    public var itemApproachOffset: Double = 50.0
    public var suppressMissingItemSound: Bool = false
    public var socialConfig: SocialConfig?
    public var activeSocialOptions: SocialActionOptions?

    public var isVoicePlaying: Bool {
        guard let v = currentVoice else { return false }
        return !v.isEnded
    }

    public var distanceToTarget: Double {
        pos.distance(to: targetPos)
    }

    private let stateBehaviors: [CharacterState: CharacterStateBehavior] = [
        .idle: IdleStateBehavior(),
        .walking: WalkingStateBehavior(),
        .itemApproaching: ItemApproachingStateBehavior(),
        .itemAction: ItemActionStateBehavior(),
        .userInteracting: UserInteractingStateBehavior(),
        .gameApproaching: SocialStateBehavior(stateKind: .gameApproaching),
        .gameReaction: SocialStateBehavior(stateKind: .gameReaction),
        .abilityAction: AbilityActionStateBehavior(),
        .giftLeaving: GiftLeavingStateBehavior(),
        .giftSearching: GiftSearchingStateBehavior(),
        .giftReturning: GiftReturningStateBehavior(),
        .giftWaitForUserReaction: GiftWaitingStateBehavior(),
        .giftReaction: GiftFinishStateBehavior(stateKind: .giftReaction),
        .giftTimeout: GiftFinishStateBehavior(stateKind: .giftTimeout),
        .dying: DyingStateBehavior()
    ]

    public init(
        id: Int,
        kind: CharacterKind,
        name: String,
        x: Double,
        y: Double,
        decayPolicy: StatDecayPolicy,
        canInteract: Bool = true,
        speed: Double? = nil,
        stats: CharacterStats
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.decayPolicy = decayPolicy
        self.canInteract = canInteract
        self.pos = LogicalPoint(x: x, y: y)
        self.targetPos = LogicalPoint(x: x, y: y)
        self.lastStuckCheckPos = LogicalPoint(x: x, y: y)
        self.baseSpeed = speed ?? Double.random(in: 1.5...4.0)
        self.stats = stats
    }

    public func initializeAppearance(world: GameWorld) {
        refreshMoodNow(world: world)
        onStateChanged(to: state, world: world)
    }

    public func refreshMoodNow(world: GameWorld) {
        guard hasEmotion else {
            stats.mood = 0.0
            return
        }
        let hasStatue = world.items.hasItemOnField("MasterStatue")
        let baseline = decayPolicy.baselineMoodRate(
            affectionDecayLv: world.effectiveAffectionDecayLv,
            hasMasterStatue: hasStatue
        )
        let isHungry = hasHunger && stats.hunger < GameConstants.hungryThreshold
        let activePetting = isInteracting && isPetting && pettingActiveRemainingMs > 0
        let isActivelyChatting = world.social.isInChat(self) &&
            state == .gameReaction &&
            (socialConfig?.partner?.state == .gameReaction)
        let chatRate = isActivelyChatting ? Double(world.social.getChatGain()) : 0.0
        stats.mood = stats.computeCurrentMood(
            baselineRate: baseline,
            isHungry: isHungry,
            isPetting: activePetting,
            chatGainPerSec: chatRate
        )
    }

    private func checkFriendNPCTouch(world: GameWorld) {
        guard hasEmotion, state != .dying, !isInteracting else { return }
        for npc in world.characters where npc is NPCCharacter && npc.state != .dying && !npc.isPendingDeletion {
            if (friendNPCTouchCooldowns[npc.id] ?? 0) > 0 { continue }
            let touchDist = (stats.scaledSize + npc.stats.scaledSize) * 0.35
            if pos.distance(to: npc.pos) <= touchDist {
                friendNPCTouchCooldowns[npc.id] = 6000.0
                stats.addMoodModifier(
                    source: "friend_npc",
                    ratePerSec: GameConstants.friendNPCMoodRate,
                    durationSec: GameConstants.friendNPCMoodDurationSec,
                    minFriendship: GameConstants.naturalDecayMin
                )
                refreshMoodNow(world: world)
            }
        }
    }

    private func checkCriticalWail(world: GameWorld) {
        guard state != .dying, !isPendingDeletion, (hasHunger || hasEmotion) else {
            stopCriticalWail()
            return
        }
        let isCritical =
            (hasHunger && stats.hunger < GameConstants.criticalWailHungerThreshold) ||
            (hasEmotion && stats.friendship < GameConstants.criticalWailFriendshipThreshold)
        if isCritical {
            if !isCriticalWailing {
                stopCurrentVoice()
                criticalWailVoice = world.audio.playSequence(["慟哭.mp3"], pitch: stats.voicePitch, loop: true)
            }
        } else if criticalWailVoice != nil {
            stopCriticalWail()
        }
    }

    public func pushStateStack(_ st: CharacterState) {
        stateStack.append(st)
    }

    public func popStateStack() -> CharacterState? {
        stateStack.popLast()
    }

    public func removeSocialStatesFromStack() {
        stateStack.removeAll { $0 == .gameApproaching || $0 == .gameReaction }
    }

    public func transition(to newState: CharacterState, world: GameWorld) {
        state = newState
        onStateChanged(to: newState, world: world)
    }

    /// 毎フレーム更新
    public func update(dtMs: Double, world: GameWorld) {
        // 仮想タイマー更新
        stateElapsedMs += dtMs
        actionElapsedMs += dtMs
        if forcedEmotionRemainingMs > 0 {
            forcedEmotionRemainingMs = max(0, forcedEmotionRemainingMs - dtMs)
            if forcedEmotionRemainingMs == 0 {
                forcedEmotion = nil
            }
        }
        if let rem = emojiRemainingMs {
            if rem - dtMs <= 0 {
                emojiRemainingMs = nil
                emojiOverlay = nil
            } else {
                emojiRemainingMs = rem - dtMs
            }
        }
        if let hRem = dyingHighlightClearRemainingMs {
            if hRem - dtMs <= 0 {
                dyingHighlightClearRemainingMs = nil
                if world.highlightedCharId == id {
                    world.highlightedCharId = nil
                }
            } else {
                dyingHighlightClearRemainingMs = hRem - dtMs
            }
        }

        if !itemBoredomRemainingMs.isEmpty {
            for uuid in Array(itemBoredomRemainingMs.keys) {
                if let rem = itemBoredomRemainingMs[uuid] {
                    let next = rem - dtMs
                    if next <= 0 {
                        itemBoredomRemainingMs.removeValue(forKey: uuid)
                    } else {
                        itemBoredomRemainingMs[uuid] = next
                    }
                }
            }
        }

        if pettingActiveRemainingMs > 0 {
            pettingActiveRemainingMs = max(0, pettingActiveRemainingMs - dtMs)
        }
        if collisionSlowdownRemainingMs > 0 {
            collisionSlowdownRemainingMs = max(0.0, collisionSlowdownRemainingMs - dtMs)
        }
        if !friendNPCTouchCooldowns.isEmpty {
            for npcId in Array(friendNPCTouchCooldowns.keys) {
                if let rem = friendNPCTouchCooldowns[npcId] {
                    let next = rem - dtMs
                    if next <= 0 {
                        friendNPCTouchCooldowns.removeValue(forKey: npcId)
                    } else {
                        friendNPCTouchCooldowns[npcId] = next
                    }
                }
            }
        }

        animator.update(
            dtMs: dtMs,
            state: state,
            isPetting: isPetting,
            isFrozenSocialTurn: state == .gameReaction && !isMySocialTurn,
            scaledSize: stats.scaledSize,
            facingLeft: facingLeft
        )

        // 機嫌（好感度の時間微分）→ 好感度への時間積分（撫で継続中も含む）
        if hasEmotion && state != .dying {
            let hasStatue = world.items.hasItemOnField("MasterStatue")
            let baseline = decayPolicy.baselineMoodRate(
                affectionDecayLv: world.effectiveAffectionDecayLv,
                hasMasterStatue: hasStatue
            )
            let isHungry = hasHunger && stats.hunger < GameConstants.hungryThreshold
            let activePetting = isInteracting && isPetting && pettingActiveRemainingMs > 0
            let isActivelyChatting = world.social.isInChat(self) &&
                state == .gameReaction &&
                (socialConfig?.partner?.state == .gameReaction)
            let chatRate = isActivelyChatting ? Double(world.social.getChatGain()) : 0.0
            stats.integrateMood(
                dtMs: dtMs,
                baselineRate: baseline,
                isHungry: isHungry,
                isPetting: activePetting,
                chatGainPerSec: chatRate
            )
        }

        checkCriticalWail(world: world)
        if isInteracting {
            bounceVx = 0
            bounceVy = 0
            return
        }

        if state != .dying {
            checkGiftEventInterruption(world: world)
            if state != .dying {
                stateBehaviors[state]?.update(character: self, dtMs: dtMs, world: world)
            }
        } else {
            stateBehaviors[.dying]?.update(character: self, dtMs: dtMs, world: world)
        }

        executeMovement(dtMs: dtMs)

        // 衝突による跳ね返り速度の減衰積分（ドラッグ中・操作中・死亡時は無効）
        if !isMovingByDrag && !isInteracting && state != .dying && !isPendingDeletion &&
            (abs(bounceVx) > 0.5 || abs(bounceVy) > 0.5) {
            let dtSec = dtMs / 1000.0
            let maxX = max(40.0, world.roomSize.width - 40.0)
            let maxY = max(40.0, world.roomSize.height - 40.0)
            let nextX = pos.x + bounceVx * dtSec
            let nextY = pos.y + bounceVy * dtSec
            if nextX < 40.0 {
                pos.x = 40.0
                bounceVx = abs(bounceVx) * 0.5
            } else if nextX > maxX {
                pos.x = maxX
                bounceVx = -abs(bounceVx) * 0.5
            } else {
                pos.x = nextX
            }
            if nextY < 40.0 {
                pos.y = 40.0
                bounceVy = abs(bounceVy) * 0.5
            } else if nextY > maxY {
                pos.y = maxY
                bounceVy = -abs(bounceVy) * 0.5
            } else {
                pos.y = nextY
            }
            let decay = exp(-dtSec * 6.5)
            bounceVx *= decay
            bounceVy *= decay
            if hypot(bounceVx, bounceVy) < 4.0 {
                bounceVx = 0
                bounceVy = 0
            }
        }

        // 空腹度進行（機嫌非依存・緩和レベルのみ連動）
        if hasHunger {
            let ratePerSec = decayPolicy.hungerDecayRatePerSecond(
                mood: stats.mood,
                hungerDecayLv: world.effectiveHungerDecayLv
            )
            if ratePerSec > 0 {
                stats.hunger = max(0, stats.hunger - (dtMs / 1000.0) * ratePerSec)
            }
        }

        checkCriticalWail(world: world)

        // 友達NPC接触チェック（機嫌 +2.5/秒 × 2秒）
        if state != .dying {
            checkFriendNPCTouch(world: world)
        }

        // 死亡判定 (IDLE または WALKING 時のみ死亡プロセスへ移行)
        if state != .dying {
            let isStarving = hasHunger && stats.hunger <= 0
            let isDespaired = hasEmotion && stats.friendship <= GameConstants.despairThreshold
            if (isStarving || isDespaired) && (state == .idle || state == .walking) {
                startDying(world: world)
            }
        }

        updateAppearanceByStatus(world: world)
        isHappyGlowing = (world.gameMode != .relaxed && canInteract && stats.friendship >= 40.0 && stats.hunger >= 80.0)

        updateSocialRequest(dtMs: dtMs, world: world)

        if !world.isPausedForDebug {
            checkStuck(dtMs: dtMs, world: world)
        }
    }

    private func startDying(world: GameWorld) {
        state = .dying
        stats.deathProgress = 0
        stateElapsedMs = 0
        stopCurrentVoice()
        stopCriticalWail()
        targetItem = nil
        activeItem = nil
        bounceVx = 0
        bounceVy = 0
        collisionSlowdownRemainingMs = 0
        world.messages.logDeath(self)
        if world.highlightedCharId == id {
            dyingHighlightClearRemainingMs = 3000.0
        }
        world.applyGriefShock(from: self)
        let cause = (hasHunger && stats.hunger <= 0) ? "starvation" : "despair"
        world.diagnostics.logDeath(character: self, cause: cause, totalDeathCount: world.totalDeathCount)
    }

    public func getMoveSpeed() -> Double {
        var speedBase = (stats.friendship <= GameConstants.fearfulThreshold) ? 5.0 : baseSpeed
        if state == .gameApproaching {
            speedBase = socialSpeed ?? min(5.5, baseSpeed * 1.35)
        }
        if collisionSlowdownRemainingMs > 0 && state != .giftLeaving && state != .giftReturning {
            let dur = max(1.0, CharacterEntity.collisionSlowdownDurationMs)
            let progress = min(1.0, max(0.0, 1.0 - (collisionSlowdownRemainingMs / dur)))
            let slowFactor = 0.20 + 0.80 * (progress * progress)
            speedBase *= slowFactor
        }
        return speedBase * stats.sizeScale
    }

    public func triggerCollisionSlowdown(durationMs: Double = CharacterEntity.collisionSlowdownDurationMs) {
        collisionSlowdownRemainingMs = max(collisionSlowdownRemainingMs, durationMs)
    }

    private func executeMovement(dtMs: Double) {
        let shouldMove: Bool
        switch state {
        case .walking, .itemApproaching, .gameApproaching, .giftLeaving, .giftReturning:
            shouldMove = isDestinationSet && !isMovingByDrag
        default:
            shouldMove = false
        }
        guard shouldMove else { return }

        let dx = targetPos.x - pos.x
        let dy = targetPos.y - pos.y
        let dist = hypot(dx, dy)
        if dist <= 5.0 { return }

        // Web版は ~60fps (16.67ms) 当たり moveSpeed px を移動するため、実 dtMs に正規化してフレームレート独立にする
        let step = getMoveSpeed() * (dtMs / 16.6667)
        guard step > 0 else { return }

        moveAngle = atan2(dy, dx)
        if step >= dist {
            pos.x = targetPos.x
            pos.y = targetPos.y
        } else {
            pos.x += cos(moveAngle) * step
            pos.y += sin(moveAngle) * step
        }

        if abs(dx) > 1.0 {
            facingLeft = dx < 0
        }
    }

    public func applyBounceImpulse(vx: Double, vy: Double) {
        guard vx.isFinite, vy.isFinite else { return }
        var nx = bounceVx + vx
        var ny = bounceVy + vy
        let maxSpeed = 420.0 * max(0.5, stats.sizeScale)
        let mag = hypot(nx, ny)
        if mag > maxSpeed && mag > 0 {
            let ratio = maxSpeed / mag
            nx *= ratio
            ny *= ratio
        }
        bounceVx = nx
        bounceVy = ny
    }

    public func redirectWalkAfterBounce(normalX: Double, normalY: Double, roomSize: (width: Double, height: Double)) {
        guard state == .walking, !isInteracting, !isMovingByDrag else { return }
        let baseAngle = atan2(normalY, normalX)
        let angle = baseAngle + Double.random(in: -0.42...0.42)
        let dist = Double.random(in: 140.0...260.0) * stats.sizeScale
        let minX = 50.0
        let maxX = max(60.0, roomSize.width - 50.0)
        let minY = 50.0
        let maxY = max(60.0, roomSize.height - 50.0)
        targetPos = LogicalPoint(
            x: min(maxX, max(minX, pos.x + cos(angle) * dist)),
            y: min(maxY, max(minY, pos.y + sin(angle) * dist))
        )
        isDestinationSet = true
        if abs(targetPos.x - pos.x) > 1.0 {
            facingLeft = targetPos.x < pos.x
        }
    }

    public func onStateChanged(to newState: CharacterState, world: GameWorld) {
        world.messages.logStateChange(self)

        if newState != .itemAction {
            activeItem = nil
        }
        if newState != .itemApproaching && !stateStack.contains(.itemApproaching) {
            targetItem = nil
        }
        if newState == .giftLeaving || newState == .giftSearching || newState == .giftReturning {
            bounceVx = 0
            bounceVy = 0
            collisionSlowdownRemainingMs = 0
        }

        stateElapsedMs = 0
        actionElapsedMs = 0
        isDestinationSet = false
        applyStateAppearance(newState)
        animator.resetTimer()

        if newState == .idle || newState == .walking {
            emojiOverlay = nil
            emojiRemainingMs = nil
        }

        if newState == .idle {
            let minWait = world.playtestConfig.idleWaitMinSec * 1000.0
            let maxWait = max(minWait, world.playtestConfig.idleWaitMaxSec * 1000.0)
            waitDurationMs = Double.random(in: minWait...maxWait)
        }

        if newState == .walking || newState == .giftLeaving || newState == .giftReturning {
            decideNextDestination(world: world)
        }

        if newState == .gameReaction {
            socialTurnCount = 0
            let opts = socialConfig?.options ?? activeSocialOptions
            if let turn = opts?.sequence.first {
                let actionKey = (socialConfig?.isOrigin == true) ? turn.origin : turn.target
                if actionKey == "random" {
                    emotion = [.happy, .sad, .normal].randomElement() ?? .normal
                    currentAction = "idle"
                } else if let e = EmotionKind(rawValue: actionKey) {
                    emotion = e
                    currentAction = "idle"
                } else {
                    currentAction = actionKey
                }
            }
            if isMySocialTurn {
                applySelectedAsset(for: newState, world: world)
            } else {
                currentAction = "idle"
                applySelectedAsset(for: newState, world: world)
                stopCurrentVoice()
            }
        } else {
            applySelectedAsset(for: newState, world: world)
        }

        if newState.isSocial, let partner = socialConfig?.partner {
            facingLeft = pos.x > partner.pos.x
        }
    }

    public func applyStateAppearance(_ st: CharacterState) {
        let isSpecial = (st == .itemAction || st == .gameReaction)
        if !isSpecial {
            updateBaseEmotion()
        }
        switch st {
        case .idle: currentAction = "idle"
        case .walking, .itemApproaching: currentAction = "walking"
        case .userInteracting:
            if currentAction == "walking" { currentAction = "idle" }
        case .gameApproaching:
            currentAction = "walking"
            emotion = .happy
        case .gameReaction:
            currentAction = "idle"
            let r = Double.random(in: 0..<1)
            emotion = r < 0.2 ? .sad : (r < 0.8 ? .happy : .normal)
        case .giftLeaving, .giftReturning:
            emotion = .happy
            currentAction = "walking"
        case .giftWaitForUserReaction:
            emotion = .happy
            currentAction = "giftwait"
        case .giftReaction:
            emotion = .happy
            currentAction = "giftreaction"
        case .giftTimeout:
            emotion = .sad
            currentAction = "gifttimeout"
        default: break
        }
    }

    public func updateBaseEmotion() {
        guard hasEmotion else {
            emotion = .normal
            return
        }
        emotion = stats.emotionForCurrentMood()
    }

    private func updateAppearanceByStatus(world: GameWorld) {
        guard hasEmotion, state != .dying else { return }
        if state == .idle || state == .walking || state == .itemApproaching {
            let desired = stats.emotionForCurrentMood()
            if desired != emotion {
                emotion = desired
                applySelectedAsset(for: state, world: world)
            }
        }
    }

    public func applySelectedAsset(for st: CharacterState, world: GameWorld) {
        stopCurrentVoice()

        let isPerf = [
            .itemAction, .userInteracting, .gameReaction,
            .giftReaction, .giftTimeout, .abilityAction
        ].contains(st)
        var type = isPerf ? "performance" : "mood"
        var emo = emotion.rawValue
        var act = currentAction

        let isMissing = (st == .itemAction && act == "idle")
        if st == .itemAction {
            emo = "ITEM"
            if act == "idle" { act = "missing" }
        }

        if st == .gameReaction {
            let opts = socialConfig?.options ?? activeSocialOptions
            if let seq = opts?.sequence, !seq.isEmpty {
                let idx = ((opts?.durationMs ?? 0) > 0) ? (socialTurnCount % seq.count) : min(socialTurnCount, seq.count - 1)
                let turn = seq[idx]
                let key = (socialConfig?.isOrigin == true) ? turn.origin : turn.target
                if key == "random" {
                    let chosen: EmotionKind = [.happy, .sad, .normal].randomElement() ?? .normal
                    emotion = chosen; emo = chosen.rawValue; act = "idle"; type = "mood"
                } else if let e = EmotionKind(rawValue: key) {
                    emotion = e; emo = e.rawValue; act = "idle"; type = "mood"
                } else if key.contains(".") {
                    let parts = key.split(separator: ".").map(String.init)
                    if parts.count == 3 {
                        type = parts[0]
                        if let e = EmotionKind(rawValue: parts[1]) { emotion = e }
                        emo = parts[1]
                        act = parts[2]
                    } else if parts.count == 2 {
                        type = "performance"
                        if let e = EmotionKind(rawValue: parts[0]) { emotion = e }
                        emo = parts[0]
                        act = parts[1]
                    }
                } else {
                    act = key
                    type = "performance"
                }
            }
        }

        func lookup(_ ct: String, _ cat: String, _ e: String, _ a: String) -> [AssetVariation]? {
            world.catalog.variations(charType: ct, category: cat, emotionOrTarget: e, action: a)
        }

        var variations = lookup(characterType, type, emo, act) ?? lookup(characterType, type, "normal", act)
        if variations == nil && type == "performance" {
            variations = lookup(characterType, "mood", emo, act) ?? lookup(characterType, "mood", "normal", act)
        }
        if variations == nil && st == .itemAction {
            variations = lookup(characterType, "performance", "ITEM", "generic")
        }
        if variations == nil && characterType != "speaki" {
            variations = lookup("speaki", type, emo, act) ?? lookup("speaki", type, "normal", act)
            if variations == nil && type == "performance" {
                variations = lookup("speaki", "mood", emo, act) ?? lookup("speaki", "mood", "normal", act)
            }
            if variations == nil && st == .itemAction {
                variations = lookup("speaki", "performance", "ITEM", "generic")
            }
        }

        guard let list = variations, !list.isEmpty else {
            currentAsset = nil
            return
        }

        let assetKey = "\(characterType)_\(type)_\(emo)_\(act)"
        let chosenIndex: Int
        let memoryLimit = world.playtestConfig.antiRepeatMemory
        if list.count > 1 && memoryLimit > 0 {
            let recent = recentAssetIndices[assetKey] ?? []
            let nonRecent = list.indices.filter { !recent.contains($0) }
            let distinctMedia = nonRecent.filter { idx in
                let candidate = list[idx]
                return !recent.contains { rIdx in
                    guard rIdx >= 0 && rIdx < list.count else { return false }
                    let prev = list[rIdx]
                    return prev.imagefile == candidate.imagefile ||
                        (candidate.soundfile != nil && prev.soundfile == candidate.soundfile)
                }
            }
            let distinctImage = nonRecent.filter { idx in
                let img = list[idx].imagefile
                return !recent.contains { rIdx in
                    rIdx >= 0 && rIdx < list.count && list[rIdx].imagefile == img
                }
            }
            if let picked = distinctMedia.randomElement() {
                chosenIndex = picked
            } else if let picked = distinctImage.randomElement() {
                chosenIndex = picked
            } else if let picked = nonRecent.randomElement() {
                chosenIndex = picked
            } else {
                let lastPicked = recent.last
                let fallback = list.indices.filter { $0 != lastPicked }
                chosenIndex = fallback.randomElement() ?? Int.random(in: 0..<list.count)
            }
            var updated = recent
            updated.append(chosenIndex)
            if updated.count > memoryLimit {
                updated.removeFirst(updated.count - memoryLimit)
            }
            recentAssetIndices[assetKey] = updated
        } else {
            chosenIndex = Int.random(in: 0..<list.count)
        }
        let chosen = list[chosenIndex]

        currentAssetKey = assetKey
        currentAsset = chosen
        animator.setMotion(chosen.movePattern)

        let suppress = isMissing && suppressMissingItemSound
        suppressMissingItemSound = false
        if !suppress {
            playAssetSound(chosen, world: world)
        }
    }

    public func playAssetSound(_ asset: AssetVariation, world: GameWorld) {
        if world.audio.isContextSuspended { return }
        let effectivePitch = (asset.pitch ?? 1.0) * stats.voicePitch

        if let seq = asset.soundSequence, !seq.isEmpty {
            let handle = world.audio.playSequence(seq, pitch: effectivePitch, loop: asset.loopSound ?? false)
            currentVoice = handle
            if let dur = asset.actionDuration, dur > 0 {
                actionDurationMs = dur
            }
            return
        }

        guard let file = asset.soundfile, !file.isEmpty else { return }
        let handle = world.audio.playSound(fileName: file, pitch: effectivePitch)
        currentVoice = handle
        handle?.onEnded = { [weak self, weak handle] in
            if self?.currentVoice === handle {
                self?.currentVoice = nil
            }
        }
        if let dur = asset.actionDuration, dur > 0 {
            actionDurationMs = dur
        } else if let v = handle, v.durationSec.isFinite, v.durationSec > 0 {
            actionDurationMs = (v.durationSec / (asset.pitch ?? 1.0)) * 1000.0 + 500.0
        }
    }

    public func stopCurrentVoice() {
        currentVoice?.stop()
        currentVoice = nil
    }

    public func stopCriticalWail() {
        criticalWailVoice?.stop()
        criticalWailVoice = nil
    }

    public func setExpression(action: String, emotion emo: EmotionKind, world: GameWorld) {
        currentAction = action
        emotion = emo
        applySelectedAsset(for: state, world: world)
    }

    public func approachItem(_ item: ItemEntity, offset: Double = 100.0, world: GameWorld) {
        state = .itemApproaching
        targetItem = item
        itemApproachOffset = offset
        suppressMissingItemSound = false

        world.messages.logItemReaction(self, item: item)

        let dx = pos.x - item.pos.x
        let dy = pos.y - item.pos.y
        let dist = hypot(dx, dy)
        let effectiveOffset = offset * stats.sizeScale

        var dest = pos
        var nextFacingLeft = facingLeft
        if dist <= effectiveOffset {
            if abs(item.pos.x - pos.x) > 1.0 {
                nextFacingLeft = item.pos.x < pos.x
            }
        } else if dist > 0 {
            dest = LogicalPoint(x: item.pos.x + (dx / dist) * effectiveOffset,
                                y: item.pos.y + (dy / dist) * effectiveOffset)
        } else {
            dest = LogicalPoint(x: item.pos.x + effectiveOffset, y: item.pos.y)
        }

        onStateChanged(to: .itemApproaching, world: world)
        targetPos = dest
        if dist <= effectiveOffset { facingLeft = nextFacingLeft }
        isDestinationSet = true
    }

    public func performItemAction(_ item: ItemEntity, world: GameWorld) {
        state = .itemAction
        activeItem = item
        _ = world.items.requestItemUsage(character: self, item: item)
        actionElapsedMs = 0
        stateElapsedMs = 0
        targetItem = nil
        onStateChanged(to: .itemAction, world: world)
    }

    public func findNearbyFood(world: GameWorld, range: Double? = nil) -> ItemEntity? {
        let effective = range.map {
            stats.itemReactionRange(baseRange: $0) * world.playtestConfig.itemReactionRangeScale
        } ?? world.playtestConfig.foodReactionRadius
        let candidates = world.items.placedItems.filter { it in
            guard world.catalog.items[it.id]?.isFood == true else { return false }
            return pos.distance(to: it.pos) <= effective
        }
        return candidates.randomElement()
    }

    public func decideNextDestination(world: GameWorld) {
        let w = world.roomSize.width
        let h = world.roomSize.height
        currentAction = "walking"
        isDestinationSet = true

        if state == .giftLeaving {
            let offscreenMargin = max(160.0, stats.scaledSize * 0.75 + 120.0)
            targetPos = LogicalPoint(x: pos.x < w / 2 ? -offscreenMargin : w + offscreenMargin, y: pos.y)
            return
        }
        if state == .giftReturning {
            targetPos = LogicalPoint(x: w * 0.4 + Double.random(in: -50...50), y: h * 0.5 + Double.random(in: -50...50))
            return
        }
        if state == .itemApproaching, let item = targetItem {
            targetPos = item.pos
            return
        }
        if state == .gameApproaching {
            return
        }
        decideWanderingDestination(roomWidth: w, roomHeight: h, world: world)
    }

    open func decideWanderingDestination(roomWidth: Double, roomHeight: Double, world: GameWorld) {
        if stats.hunger < 30 {
            if let food = findNearbyFood(world: world) {
                approachItem(food, world: world)
                return
            }
            if state != .idle {
                transition(to: .idle, world: world)
            }
            isDestinationSet = false
            return
        }

        if (kind == .speaki || kind == .child) && stats.friendship >= 20 {
            if let statue = world.items.placedItems.first(where: { $0.id == "MasterStatue" }) {
                if Double.random(in: 0..<1) < (stats.friendship / 500.0) {
                    approachItem(statue, offset: Double.random(in: 50...150), world: world)
                    return
                }
            }
        }

        if !world.items.placedItems.isEmpty && Double.random(in: 0..<1) < world.playtestConfig.wanderingItemInterestChance {
            let searchRange = stats.itemReactionRange(baseRange: 500.0) * world.playtestConfig.itemReactionRangeScale
            let penalty = world.playtestConfig.itemBoredomPenalty
            let nearby = world.items.placedItems.filter { it in
                let isFood = (world.catalog.items[it.id]?.isFood == true)
                let effectiveRange = isFood ? world.playtestConfig.foodReactionRadius : searchRange
                guard pos.distance(to: it.pos) <= effectiveRange else { return false }
                if stats.hunger >= 90 && isFood { return false }
                if stats.friendship < 20 && it.id == "MasterStatue" { return false }
                if it.id != "DeathWimple", !isFood,
                   itemBoredomRemainingMs[it.uuid] != nil, penalty > 0 {
                    if Double.random(in: 0..<1) < penalty { return false }
                }
                return true
            }
            if let picked = nearby.randomElement() {
                approachItem(picked, world: world)
                return
            }
        }

        targetItem = nil
        targetPos = LogicalPoint(
            x: Double.random(in: 50...max(60, roomWidth - 50)),
            y: Double.random(in: 50...max(60, roomHeight - 50))
        )
        isDestinationSet = true
    }

    open func onArrival(world: GameWorld) {
        transition(to: .idle, world: world)
    }

    open func tryHideWhenFriendshipLow(world: GameWorld) -> Bool { false }
    open func checkGiftEventInterruption(world: GameWorld) {}

    open func updateSocialRequest(dtMs: Double, world: GameWorld) {
        guard canInteract, stats.hunger > 0, state != .dying,
              (state == .idle || state == .walking), !isInteracting else { return }

        socialRequestElapsedMs += dtMs
        let params = world.social.getSocialRequestParams(baseIntervalMs: 10000, baseChance: 0.2)
        guard socialRequestElapsedMs >= params.intervalMs else { return }
        socialRequestElapsedMs = 0

        if Double.random(in: 0..<1) < params.chance {
            _ = world.social.requestSocialAction(initiator: self, target: nil, actionId: nil)
        }
    }

    public func checkStuck(dtMs: Double, world: GameWorld) {
        let movementStates: Set<CharacterState> = [.walking, .itemApproaching, .gameApproaching, .giftLeaving, .giftReturning]
        let thresholdMs = 40000.0

        if movementStates.contains(state) && isDestinationSet {
            if pos.distance(to: lastStuckCheckPos) > 0.5 {
                stuckMoveElapsedMs = 0
                lastStuckCheckPos = pos
            } else {
                stuckMoveElapsedMs += dtMs
                if stuckMoveElapsedMs > thresholdMs {
                    attemptAutoRecovery(world: world, reason: "movement_stuck")
                }
            }
        } else {
            stuckMoveElapsedMs = 0
            lastStuckCheckPos = pos
        }

        if state == .gameApproaching || state == .gameReaction || state == .itemApproaching {
            var stateThreshold = thresholdMs
            if state == .gameReaction, let dur = (socialConfig?.options ?? activeSocialOptions)?.durationMs, dur > 0 {
                stateThreshold = max(thresholdMs, dur + 10000.0)
            }
            if stateElapsedMs > stateThreshold {
                attemptAutoRecovery(world: world, reason: "state_timeout_\(state.rawValue)")
            }
        }
    }

    public func clearSocialState(world: GameWorld, resetState: Bool, stopVoice: Bool) {
        socialConfig = nil
        activeSocialOptions = nil
        socialFootImage = nil
        socialTurnCount = 0
        isMySocialTurn = false
        removeSocialStatesFromStack()
        isDestinationSet = false
        emojiOverlay = nil
        emojiRemainingMs = nil
        if stopVoice { stopCurrentVoice() }
        if resetState && state != .dying && !isPendingDeletion {
            state = popStateStack() ?? .idle
            onStateChanged(to: state, world: world)
        }
    }

    public func attemptAutoRecovery(world: GameWorld, reason: String = "auto_recovery") {
        world.diagnostics.logStuckRecovery(character: self, reason: reason)
        _ = world.social.cancelSocialInteraction(self, skipSelfReset: true)
        clearSocialState(world: world, resetState: true, stopVoice: false)
        stateStack.removeAll()
        targetItem = nil
        stateElapsedMs = 0
        stuckMoveElapsedMs = 0
    }

    public func onResetInteractionTimeout(world: GameWorld) {
        guard state != .dying && !isPendingDeletion else { return }
        world.resetSpeakiAppearance(self)
        world.input.cleanupInteraction(self)
    }

    public func showEmoji(_ emoji: String, durationMs: Double? = nil) {
        emojiOverlay = emoji
        emojiRemainingMs = durationMs
    }

    open func getStateLabel() -> String {
        switch state {
        case .idle: return stats.hunger <= 30 ? "おなかすいた" : "ぼーっとしてる"
        case .walking: return stats.friendship <= GameConstants.fearfulThreshold ? "逃走中" : "おさんぽ"
        case .itemApproaching: return "興味津々"
        case .itemAction: return "ｱｲﾃﾑ使用中"
        case .userInteracting: return isPetting ? "なでられてる" : "かまって"
        case .gameApproaching, .gameReaction: return "おしゃべり中"
        case .giftLeaving, .giftSearching, .giftReturning: return "おつかい"
        case .giftWaitForUserReaction: return "プレゼント!"
        case .dying: return "ぐったり"
        default: return state.rawValue
        }
    }

    public func destroy() {
        stopCurrentVoice()
        stopCriticalWail()
        bounceVx = 0
        bounceVy = 0
        collisionSlowdownRemainingMs = 0
        targetItem = nil
        activeItem = nil
        carryingItem = nil
        socialConfig = nil
        activeSocialOptions = nil
    }
}

/// 大人のスピキ
public final class AdultSpeaki: CharacterEntity {
    public init(id: Int, name: String, x: Double, y: Double, stats: CharacterStats, speed: Double? = nil) {
        super.init(id: id, kind: .speaki, name: name, x: x, y: y, decayPolicy: AdultOrChildDecayPolicy(), speed: speed, stats: stats)
    }

    public override func decideWanderingDestination(roomWidth: Double, roomHeight: Double, world: GameWorld) {
        if stats.friendship <= GameConstants.fearfulThreshold {
            if hasHunger && stats.hunger < 30, let food = findNearbyFood(world: world) {
                approachItem(food, world: world)
                return
            }
            targetItem = nil
            targetPos = LogicalPoint(x: 60 + Double.random(in: -15...15), y: 80 + Double.random(in: -15...15))
            isDestinationSet = true
            return
        }
        super.decideWanderingDestination(roomWidth: roomWidth, roomHeight: roomHeight, world: world)
    }

    public override func tryHideWhenFriendshipLow(world: GameWorld) -> Bool {
        guard stats.friendship <= GameConstants.fearfulThreshold, stateElapsedMs >= 1200.0 else { return false }
        let comfortRadius = max(70.0, 55.0 * stats.sizeScale)
        let dist = pos.distance(to: GameConstants.hideoutPosition)
        guard dist > comfortRadius else { return false }
        state = .walking
        onStateChanged(to: .walking, world: world)
        targetPos = GameConstants.hideoutPosition
        isDestinationSet = true
        return true
    }

    public override func checkGiftEventInterruption(world: GameWorld) {
        guard stats.hunger > 0 else { return }
        if state.isGiftEvent || state == .userInteracting || state.isSocial || state == .itemAction {
            return
        }
        if world.giftPartner === self {
            world.giftPartner = nil
        }
        let canStart = stats.friendship >= 31.0 && world.timeSinceLastGiftMs >= 30000.0 && world.giftPartner == nil
        guard canStart else { return }
        transition(to: .giftLeaving, world: world)
        world.giftPartner = self
    }

    public override func getStateLabel() -> String { "ｽﾋﾟｷ" }
}

/// こどもスピキ
public final class ChildSpeaki: CharacterEntity {
    public var growthMs: Double = 0
    private var childSocialElapsedMs: Double = 0

    public init(id: Int, name: String, x: Double, y: Double, stats: CharacterStats, speed: Double? = nil) {
        super.init(
            id: id, kind: .child, name: name, x: x, y: y,
            decayPolicy: AdultOrChildDecayPolicy(),
            speed: speed ?? Double.random(in: 1.0...3.0),
            stats: stats
        )
    }

    public override func update(dtMs: Double, world: GameWorld) {
        if !world.settings.growthStopEnabled {
            growthMs += dtMs
        }
        let canEvolve = (state == .idle || state == .walking) && state != .dying
        if canEvolve && growthMs > 60000.0 && stats.hunger >= 75.0 {
            isPendingEvolution = true
            return
        }
        super.update(dtMs: dtMs, world: world)
    }

    public override func decideWanderingDestination(roomWidth: Double, roomHeight: Double, world: GameWorld) {
        if stats.friendship <= GameConstants.fearfulThreshold {
            if hasHunger && stats.hunger < 30, let food = findNearbyFood(world: world) {
                approachItem(food, world: world)
                return
            }
            targetItem = nil
            targetPos = LogicalPoint(x: 60 + Double.random(in: -15...15), y: 80 + Double.random(in: -15...15))
            isDestinationSet = true
            return
        }
        super.decideWanderingDestination(roomWidth: roomWidth, roomHeight: roomHeight, world: world)
    }

    public override func tryHideWhenFriendshipLow(world: GameWorld) -> Bool {
        guard stats.friendship <= GameConstants.fearfulThreshold, stateElapsedMs >= 1200.0 else { return false }
        let comfortRadius = max(70.0, 55.0 * stats.sizeScale)
        let dist = pos.distance(to: GameConstants.hideoutPosition)
        guard dist > comfortRadius else { return false }
        state = .walking
        onStateChanged(to: .walking, world: world)
        targetPos = GameConstants.hideoutPosition
        isDestinationSet = true
        return true
    }

    public override func updateSocialRequest(dtMs: Double, world: GameWorld) {
        super.updateSocialRequest(dtMs: dtMs, world: world)
        guard canInteract, state == .idle, !isInteracting else { return }

        childSocialElapsedMs += dtMs
        let params = world.social.getSocialRequestParams(baseIntervalMs: 15000, baseChance: 0.15)
        guard childSocialElapsedMs >= params.intervalMs else { return }
        childSocialElapsedMs = 0

        if Double.random(in: 0..<1) < params.chance {
            _ = world.social.requestSocialAction(initiator: self, target: nil, actionId: nil)
        }
    }

    public override func getStateLabel() -> String { "こども" }
}

/// 赤ちゃんスピキ（好感度の自然減少対象外）
public final class BabySpeaki: CharacterEntity {
    public var idleGrowthMs: Double = 0

    public init(id: Int, name: String, x: Double, y: Double, stats: CharacterStats) {
        super.init(id: id, kind: .baby, name: name, x: x, y: y, decayPolicy: BabyDecayPolicy(), speed: 0.0, stats: stats)
    }

    public override func update(dtMs: Double, world: GameWorld) {
        if !isInteracting && !world.settings.growthStopEnabled {
            idleGrowthMs += dtMs
        }
        if state == .idle && idleGrowthMs > 60000.0 {
            isPendingEvolution = true
            return
        }
        super.update(dtMs: dtMs, world: world)
    }

    public override func updateSocialRequest(dtMs: Double, world: GameWorld) {
        guard canInteract, state == .idle, !isInteracting else { return }
        socialRequestElapsedMs += dtMs
        let params = world.social.getSocialRequestParams(baseIntervalMs: 15000, baseChance: 0.15)
        guard socialRequestElapsedMs >= params.intervalMs else { return }
        socialRequestElapsedMs = 0
        if Double.random(in: 0..<1) < params.chance {
            _ = world.social.requestSocialAction(initiator: self, target: nil, actionId: nil)
        }
    }

    public override func decideWanderingDestination(roomWidth: Double, roomHeight: Double, world: GameWorld) {
        isDestinationSet = false
    }

    public override func approachItem(_ item: ItemEntity, offset: Double = 100.0, world: GameWorld) {
        // 赤ちゃんはアイテムへ接近しない
    }

    public override func getStateLabel() -> String { "赤ちゃん" }
}

/// 特殊 NPC 基底クラス
public class NPCCharacter: CharacterEntity {
    public var completedActions: Int = 0
    public var pendingRetireAfterAbility: Bool = false

    public init(id: Int, kind: CharacterKind, name: String, x: Double, y: Double, size: Double = 200, speed: Double = 1.2, sizeScale: Double = 1.0) {
        let stats = CharacterStats(baseSize: size, sizeScale: sizeScale)
        super.init(id: id, kind: kind, name: name, x: x, y: y, decayPolicy: NPCDecayPolicy(), canInteract: false, speed: speed, stats: stats)
    }

    public override func updateSocialRequest(dtMs: Double, world: GameWorld) {}

    public override func decideWanderingDestination(roomWidth: Double, roomHeight: Double, world: GameWorld) {
        targetItem = nil
        targetPos = LogicalPoint(
            x: Double.random(in: 100...max(120, roomWidth - 100)),
            y: Double.random(in: 100...max(120, roomHeight - 100))
        )
        isDestinationSet = true
    }

    public override func getStateLabel() -> String {
        switch state {
        case .idle: return "\(name)(待機中)"
        case .walking: return "\(name)(移動中)"
        case .abilityAction: return "\(name)(特殊行動)"
        default: return name
        }
    }
}

/// ごはん係（ポーシャー / エシュール）
public final class FeederNPC: NPCCharacter {
    public let normalSpeed: Double
    public let rescueItemId: String
    public let dashMultiplier: Double
    public weak var rescueTarget: CharacterEntity?

    public init(
        id: Int, kind: CharacterKind, name: String, x: Double, y: Double,
        size: Double, speed: Double, rescueItemId: String, dashMultiplier: Double, sizeScale: Double = 1.0
    ) {
        self.normalSpeed = speed
        self.rescueItemId = rescueItemId
        self.dashMultiplier = dashMultiplier
        super.init(id: id, kind: kind, name: name, x: x, y: y, size: size, speed: speed, sizeScale: sizeScale)
    }

    public override func decideWanderingDestination(roomWidth: Double, roomHeight: Double, world: GameWorld) {
        let threshold = world.playtestConfig.feederHungerThreshold
        if let hungry = world.characters.first(where: {
            $0 !== self && $0.hasHunger && $0.stats.hunger <= threshold && ($0.state == .idle || $0.state == .walking)
        }) {
            rescueTarget = hungry
            targetPos = hungry.pos
            baseSpeed = normalSpeed * dashMultiplier
            isDestinationSet = true
        } else {
            rescueTarget = nil
            baseSpeed = normalSpeed
            super.decideWanderingDestination(roomWidth: roomWidth, roomHeight: roomHeight, world: world)
        }
    }

    public override func onArrival(world: GameWorld) {
        if let target = rescueTarget {
            let placeX = (pos.x + target.pos.x) / 2.0
            let placeY = (pos.y + target.pos.y) / 2.0
            state = .abilityAction
            currentAction = "place_item"
            actionDurationMs = 1500.0
            actionElapsedMs = 0
            completedActions += 1
            if world.playtestConfig.feederMaxActions > 0 && completedActions >= world.playtestConfig.feederMaxActions {
                pendingRetireAfterAbility = true
            }
            world.items.addItem(id: rescueItemId, type: "item", x: placeX, y: placeY)
            onStateChanged(to: .abilityAction, world: world)
        } else {
            super.onArrival(world: world)
        }
        rescueTarget = nil
        baseSpeed = normalSpeed
        waitDurationMs = Double.random(in: 2000...8000)
    }

    public override func getStateLabel() -> String {
        if rescueTarget != nil { return "\(name)(救助中)" }
        return super.getStateLabel()
    }
}

/// アイテム定期配置 NPC（ウニンセ、トリスピキ、羊スピキ、俳人ヴィヴィ、ホバギスピキ、ガヴィア）
public final class ItemDropperNPC: NPCCharacter {
    public let dropItemTypes: [String]
    public let dropIntervalMs: Double
    private var dropElapsedMs: Double = 0

    public init(
        id: Int, kind: CharacterKind, name: String, x: Double, y: Double,
        size: Double = 200, speed: Double = 1.2, dropItemTypes: [String], dropIntervalMs: Double, sizeScale: Double = 1.0
    ) {
        self.dropItemTypes = dropItemTypes
        self.dropIntervalMs = dropIntervalMs
        super.init(id: id, kind: kind, name: name, x: x, y: y, size: size, speed: speed, sizeScale: sizeScale)
    }

    public override func update(dtMs: Double, world: GameWorld) {
        super.update(dtMs: dtMs, world: world)
        if state != .abilityAction && state != .dying {
            dropElapsedMs += dtMs
            if dropElapsedMs >= dropIntervalMs {
                dropElapsedMs = 0
                if let itemId = dropItemTypes.randomElement() {
                    state = .abilityAction
                    currentAction = "place_item"
                    actionDurationMs = 1500.0
                    actionElapsedMs = 0
                    completedActions += 1
                    if world.playtestConfig.helperNPCMaxActions > 0 && completedActions >= world.playtestConfig.helperNPCMaxActions {
                        pendingRetireAfterAbility = true
                    }
                    world.items.addItem(id: itemId, type: "item", x: pos.x, y: pos.y + 20.0)
                    onStateChanged(to: .abilityAction, world: world)
                }
            }
        }
    }
}
