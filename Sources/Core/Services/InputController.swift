import Foundation

/// マウス/トラックパッド入力（撫で・叩き・ドラッグ・右クリック・CHAT限定中止）を制御するクラス
public final class InputController {
    private struct PendingChatTap {
        weak var speaki: CharacterEntity?
        let startX: Double
        let startY: Double
        var lastX: Double
        var lastY: Double
        var moved: Bool
    }

    private unowned let world: GameWorld
    private var pendingChatTap: PendingChatTap?

    public init(world: GameWorld) {
        self.world = world
    }

    public func findSpeakiAt(x: Double, y: Double) -> CharacterEntity? {
        for s in world.characters.reversed() where s.canInteract {
            let hitSize = s.stats.hitRadius
            if abs(s.pos.x - x) < hitSize && abs(s.pos.y - y) < hitSize {
                return s
            }
        }
        return nil
    }

    public func findItemAt(x: Double, y: Double) -> ItemEntity? {
        for it in world.items.placedItems.reversed() {
            if it.isHit(x: x, y: y) { return it }
        }
        return nil
    }

    public func handlePointerDown(x: Double, y: Double) {
        pendingChatTap = nil

        if let item = findItemAt(x: x, y: y), let carrier = item.carriedBy {
            carrier.carryingItem = nil
            item.carriedBy = nil
            return
        }

        guard let speaki = findSpeakiAt(x: x, y: y) else {
            world.interactTarget = nil
            return
        }

        let allowed: Set<CharacterState> = [.idle, .walking, .userInteracting, .gameApproaching, .gameReaction]
        guard allowed.contains(speaki.state) else {
            world.interactTarget = nil
            return
        }

        // おしゃべり(CHAT)の中止は「叩く」（上半分タップ）のみ許可（怯え中でも -50 まで許可）
        if world.social.isInChat(speaki) {
            if y < speaki.pos.y {
                pendingChatTap = PendingChatTap(
                    speaki: speaki, startX: x, startY: y, lastX: x, lastY: y, moved: false
                )
            }
            world.interactTarget = nil
            return
        }

        let wasInSocial = speaki.state.isSocial
        if wasInSocial {
            _ = world.social.cancelSocialInteraction(speaki, skipSelfReset: true)
        }

        world.interactTarget = speaki
        speaki.isInteracting = true
        speaki.postInteractionResetRemainingMs = nil
        speaki.lastMousePos = LogicalPoint(x: x, y: y)
        speaki.dragStartPos = LogicalPoint(x: x, y: y)
        speaki.isPetting = false
        speaki.isActuallyDragging = false
        speaki.isMovingByDrag = false

        if !wasInSocial && speaki.state != .userInteracting {
            speaki.pushStateStack(speaki.state)
        }

        speaki.state = .userInteracting
        let isFearful = speaki.stats.friendship <= GameConstants.fearfulThreshold
        speaki.startedWhileFearful = isFearful
        speaki.isUpperHalfStart = (y < speaki.pos.y)
        speaki.isDraggingMode = isFearful ? false : (y >= speaki.pos.y)
        speaki.onStateChanged(to: .userInteracting, world: world)
    }

    public func handlePointerMove(x: Double, y: Double) {
        if var pending = pendingChatTap {
            let dx = x - pending.lastX
            let dy = y - pending.lastY
            let dist = hypot(dx, dy)
            let distStart = hypot(x - pending.startX, y - pending.startY)
            pending.lastX = x
            pending.lastY = y
            if distStart > 10.0 || dist > 3.0 {
                pending.moved = true
            }
            pendingChatTap = pending
            return
        }

        guard let speaki = world.interactTarget, speaki.isInteracting else { return }

        let dx = x - speaki.lastMousePos.x
        let dy = y - speaki.lastMousePos.y
        let dist = hypot(dx, dy)
        let distFromStart = hypot(x - speaki.dragStartPos.x, y - speaki.dragStartPos.y)
        speaki.lastMousePos = LogicalPoint(x: x, y: y)

        if distFromStart > 10.0 {
            speaki.isActuallyDragging = true
        }

        let maxPetStep = 40.0 * max(1.0, speaki.stats.sizeScale)
        if speaki.isDraggingMode && speaki.stats.friendship > GameConstants.fearfulThreshold && !speaki.startedWhileFearful {
            if speaki.isActuallyDragging {
                speaki.isMovingByDrag = true
                speaki.pos.x += dx
                speaki.pos.y += dy
            }
        } else if !speaki.isDraggingMode && dist > 3.0 && dist < maxPetStep {
            speaki.isPetting = true
            speaki.pettingActiveRemainingMs = 250.0
            speaki.animator.targetPetSkewX = -dx * 2.0
            speaki.animator.targetPetRotateX = -dy
            speaki.animator.targetPetScale = 1.05
            speaki.refreshMoodNow(world: world)

            if world.highlightedCharId == speaki.id {
                world.messages.logUserInteraction(speaki, isHit: false)
            }

            speaki.pettingHeartElapsedMs += 60.0
            if speaki.pettingHeartElapsedMs >= 300.0 {
                speaki.pettingHeartElapsedMs = 0
                world.emitHeartEffect(near: speaki)
            }
        }
    }

    public func handlePointerUp(isCancel: Bool = false) {
        if let pending = pendingChatTap {
            pendingChatTap = nil
            if isCancel { return }
            if !pending.moved,
               let s = pending.speaki,
               !s.isPendingDeletion,
               s.state != .dying,
               world.social.isInChat(s) {
                _ = world.social.cancelSocialInteraction(s, skipSelfReset: true)
                s.isInteracting = false
                s.isPetting = false
                s.isActuallyDragging = false
                s.isMovingByDrag = false
                s.isDraggingMode = false
                s.startedWhileFearful = false
                s.lastMousePos = LogicalPoint(x: pending.startX, y: pending.startY)
                s.stateElapsedMs = 0
                s.state = .userInteracting
                handleSpeakiTap(s)
                s.postInteractionResetRemainingMs = 2000.0
                world.interactTarget = nil
                world.scheduleAutoSave()
            }
            return
        }

        guard let speaki = world.interactTarget else { return }
        let isTap = !speaki.isPetting && !speaki.isActuallyDragging
        let isFearful = speaki.stats.friendship <= GameConstants.fearfulThreshold || speaki.startedWhileFearful

        if isTap {
            if speaki.isUpperHalfStart {
                handleSpeakiTap(speaki)
                speaki.postInteractionResetRemainingMs = 2000.0
                world.interactTarget = nil
            } else {
                speaki.postInteractionResetRemainingMs = nil
                cleanupInteraction(speaki)
            }
        } else {
            speaki.isInteracting = false
            if speaki.isActuallyDragging && !isFearful {
                speaki.postInteractionResetRemainingMs = 2000.0
            }
            cleanupInteraction(speaki)
        }

        world.scheduleAutoSave()
    }

    public func handleRightClick(x: Double, y: Double) {
        if world.items.removeDeathWimpleAt(x: x, y: y) {
            return
        }
        guard let speaki = findSpeakiAt(x: x, y: y) else {
            _ = world.items.removeItemAt(x: x, y: y)
            return
        }
        if speaki.state.isSocial && !world.social.isInChat(speaki) {
            _ = world.social.cancelSocialInteraction(speaki)
        }
    }

    public func handleSpeakiTap(_ speaki: CharacterEntity) {
        // 叩く：機嫌 -2.5/秒 × 2秒（好感度 -5、下限 -50）
        speaki.stats.addMoodModifier(
            source: "slap",
            ratePerSec: GameConstants.slapMoodRate,
            durationSec: GameConstants.slapMoodDurationSec,
            minFriendship: GameConstants.friendshipMin
        )
        speaki.refreshMoodNow(world: world)
        world.emitHitEffect(at: speaki.lastMousePos)

        if world.highlightedCharId == speaki.id {
            world.messages.logUserInteraction(speaki, isHit: true)
        }

        if speaki.stats.friendship <= GameConstants.fearfulThreshold {
            speaki.isInteracting = false
            if world.giftPartner === speaki {
                world.completeGiftEvent(nil)
            }
            speaki.state = .idle
            speaki.setExpression(action: "idle", emotion: .sad, world: world)
        } else {
            speaki.setExpression(action: "surprised", emotion: .sad, world: world)
        }
        world.scheduleAutoSave()
    }

    public func cleanupInteraction(_ speaki: CharacterEntity) {
        let wasMoving = speaki.isMovingByDrag
        speaki.isInteracting = false
        speaki.isPetting = false
        speaki.pettingActiveRemainingMs = 0
        speaki.isActuallyDragging = false
        speaki.isMovingByDrag = false
        speaki.startedWhileFearful = false
        speaki.isUpperHalfStart = false
        speaki.stateElapsedMs = 0
        speaki.isDestinationSet = false

        if wasMoving {
            speaki.state = .idle
        } else {
            speaki.state = speaki.popStateStack() ?? .idle
        }
        speaki.stopCurrentVoice()
        speaki.refreshMoodNow(world: world)
        speaki.onStateChanged(to: speaki.state, world: world)
        if world.interactTarget === speaki {
            world.interactTarget = nil
        }
    }
}
