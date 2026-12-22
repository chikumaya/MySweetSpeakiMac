import Foundation

/// キャラクターの状態パターン基底プロトコル
public protocol CharacterStateBehavior {
    var stateKind: CharacterState { get }
    func update(character: CharacterEntity, dtMs: Double, world: GameWorld)
}

public struct IdleStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .idle

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        if character is BabySpeaki {
            if character.stateElapsedMs >= 1500.0 && !character.isVoicePlaying {
                character.onStateChanged(to: .idle, world: world)
            }
            return
        }

        if character.tryHideWhenFriendshipLow(world: world) {
            return
        }

        if character.stateElapsedMs > character.waitDurationMs && !character.isVoicePlaying {
            if character.hasHunger && character.stats.hunger <= 0 && character.findNearbyFood(world: world) == nil {
                character.stateElapsedMs = 0
                character.onStateChanged(to: .idle, world: world)
                return
            }
            character.transition(to: .walking, world: world)
        }
    }
}

public struct WalkingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .walking

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        if character.hasHunger && character.stats.hunger <= 0 {
            character.transition(to: .idle, world: world)
            return
        }
        let threshold: Double = (character as? FeederNPC)?.rescueTarget != nil ? 150.0 : 10.0
        if character.isDestinationSet && character.distanceToTarget <= threshold {
            character.onArrival(world: world)
        }
    }
}

public struct ItemApproachingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .itemApproaching

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        guard let target = character.targetItem else {
            character.transition(to: .idle, world: world)
            return
        }

        if character.hasHunger && character.stats.hunger <= 0 && !(world.catalog.items[target.id]?.isFood ?? false) {
            character.targetItem = nil
            character.transition(to: .idle, world: world)
            return
        }

        let arrived: Bool
        if target.id == "DeathWimple" {
            let minRing = ItemSystem.deathWimpleRingRadius(for: character, item: target)
            let distToItem = character.pos.distance(to: target.pos)
            arrived = (character.isDestinationSet && character.distanceToTarget <= 10.0) ||
                (distToItem >= minRing - 16.0 && distToItem <= minRing + 16.0)
        } else {
            let reachRadius = max(character.itemApproachOffset * character.stats.sizeScale + 12.0, 20.0)
            arrived = (character.isDestinationSet && character.distanceToTarget <= 10.0) ||
                character.pos.distance(to: target.pos) <= reachRadius
        }
        if arrived {
            character.performItemAction(target, world: world)
        }
    }
}

public struct ItemActionStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .itemAction

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        let dur = character.actionDurationMs > 0 ? character.actionDurationMs : 3000.0
        let deathWimpleHatched = character.currentAction == "DeathWimple" &&
            character.activeItem != nil &&
            !world.items.placedItems.contains(where: { $0 === character.activeItem })

        if character.actionElapsedMs > dur || deathWimpleHatched {
            character.activeItem = nil
            let next = character.popStateStack() ?? .idle
            character.transition(to: next, world: world)
            return
        }

        if character.currentAction == "ToyPumpkin" ||
            (character.currentAction == "MasterStatue" && character.stats.friendship >= 25.0) {
            character.heartSpawnElapsedMs += dtMs
            if character.heartSpawnElapsedMs >= 800.0 {
                character.heartSpawnElapsedMs = 0
                world.emitHeartEffect(near: character)
            }
        }
    }
}

public struct UserInteractingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .userInteracting

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        // インタラクト（ドラッグ等）中の場合は解除されない
        if character.isInteracting { return }

        if let remaining = character.postInteractionResetRemainingMs {
            let next = remaining - dtMs
            character.postInteractionResetRemainingMs = next
            if next <= 0 {
                character.postInteractionResetRemainingMs = nil
                character.onResetInteractionTimeout(world: world)
            }
            return
        }

        if !character.isVoicePlaying && !character.isPreparingVoice && character.stateElapsedMs > 2000.0 {
            let next = character.popStateStack() ?? .idle
            character.transition(to: next, world: world)
        }
    }
}

public struct SocialStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        guard let config = character.socialConfig,
              let partner = config.partner,
              world.characters.contains(where: { $0 === partner }),
              !partner.isPendingDeletion,
              partner.state.isSocial else {
            character.clearSocialState(world: world, resetState: true, stopVoice: true)
            return
        }

        if stateKind == .gameApproaching {
            var forceArrived = false
            if !character.isDestinationSet {
                if character.pos.distance(to: partner.pos) < 200.0 {
                    forceArrived = true
                }
            }
            let arrived = (character.isDestinationSet && character.distanceToTarget <= 10.0) || forceArrived
            if arrived {
                character.state = .gameReaction
                character.activeSocialOptions = config.options
                partner.activeSocialOptions = config.options
                character.actionElapsedMs = 0
                character.stateElapsedMs = 0
                if character.actionDurationMs <= 0 {
                    character.actionDurationMs = 9000.0
                }
                character.onStateChanged(to: .gameReaction, world: world)
            }
        } else {
            // GAME_REACTION 経過時間管理（機嫌・好感度積分は CharacterEntity.update で連続実行）
            if config.isInitiator,
               partner.state == .gameReaction,
               let opts = config.options ?? character.activeSocialOptions {
                if let durationMs = opts.durationMs, durationMs > 0 {
                    opts.elapsedMs += dtMs
                    if opts.elapsedMs >= durationMs {
                        opts.onComplete?(character)
                        opts.onComplete?(partner)
                        character.clearSocialState(world: world, resetState: true, stopVoice: true)
                        partner.clearSocialState(world: world, resetState: true, stopVoice: true)
                        return
                    }
                }
            }

            // 相手ターン中は待機タイマーを止める
            guard character.isMySocialTurn else {
                character.actionElapsedMs = 0
                return
            }

            let curDuration = character.actionDurationMs > 0 ? character.actionDurationMs : 3000.0
            if character.actionElapsedMs > curDuration {
                character.socialTurnCount += 1
                character.isMySocialTurn = false

                let opts = config.options ?? character.activeSocialOptions
                let maxTurns = opts?.sequence.count ?? 3
                let isDurationBased = (opts?.durationMs ?? 0) > 0
                let bothFinished = !isDurationBased &&
                    character.socialTurnCount >= maxTurns &&
                    partner.socialTurnCount >= maxTurns

                if !bothFinished {
                    partner.isMySocialTurn = true
                    partner.actionElapsedMs = 0
                    partner.applySelectedAsset(for: .gameReaction, world: world)
                } else {
                    opts?.onComplete?(character)
                    opts?.onComplete?(partner)
                    character.clearSocialState(world: world, resetState: true, stopVoice: true)
                    partner.clearSocialState(world: world, resetState: true, stopVoice: true)
                }
            }
        }
    }
}

public struct AbilityActionStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .abilityAction

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        let dur = character.actionDurationMs > 0 ? character.actionDurationMs : 3000.0
        if character.actionElapsedMs > dur {
            if let npc = character as? NPCCharacter, npc.pendingRetireAfterAbility {
                world.handleNPCRetired(npc)
                return
            }
            let next = character.popStateStack() ?? .idle
            character.transition(to: next, world: world)
        }
    }
}

public struct GiftLeavingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .giftLeaving

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        if character.isDestinationSet && character.distanceToTarget <= 10.0 {
            character.transition(to: .giftSearching, world: world)
        }
    }
}

public struct GiftSearchingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .giftSearching

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        if character.stateElapsedMs > 5000.0 {
            character.transition(to: .giftReturning, world: world)
        }
    }
}

public struct GiftReturningStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .giftReturning

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        if character.isDestinationSet && character.distanceToTarget <= 10.0 {
            world.startGiftReceiveEvent(speaki: character)
        }
    }
}

public struct GiftWaitingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .giftWaitForUserReaction

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        if character.stateElapsedMs > 10000.0 {
            world.hideGiftUI()
            character.transition(to: .giftTimeout, world: world)
        }
    }
}

public struct GiftFinishStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        let dur = (stateKind == .giftReaction) ? (character.actionDurationMs > 0 ? character.actionDurationMs : 4000.0) : 5000.0
        if character.stateElapsedMs > dur {
            world.completeGiftEvent(character)
            character.transition(to: .idle, world: world)
        }
    }
}

public struct DyingStateBehavior: CharacterStateBehavior {
    public let stateKind: CharacterState = .dying

    public func update(character: CharacterEntity, dtMs: Double, world: GameWorld) {
        let duration = 3000.0
        character.stats.deathProgress = min(1.0, character.stateElapsedMs / duration)
        if character.stats.deathProgress >= 1.0 {
            character.isPendingDeletion = true
        }
    }
}
