import Foundation

/// スピキ同士（大人・子供・赤ちゃん）の衝突跳ね返り、および許可時限定の楕円形ソフト押し出し分離を担当するクラス
public final class OverlapResolver {
    private var pairBounceCooldownsMs: [UInt64: Double] = [:]

    public init() {}

    public func resetBounceCooldowns() {
        pairBounceCooldownsMs.removeAll()
    }

    public func minOverlapDistance(between a: CharacterEntity, and b: CharacterEntity, settings: OverlapSettings) -> Double {
        guard a.kind.isOverlapTarget, b.kind.isOverlapTarget, settings.minDistanceRatio > 0.001 else {
            return 0
        }
        return ((a.stats.scaledSize + b.stats.scaledSize) * 0.5) * settings.minDistanceRatio
    }

    public func resolveOverlaps(
        characters: [CharacterEntity],
        roomSize: (width: Double, height: Double),
        settings: OverlapSettings,
        dtMs: Double
    ) -> Int {
        guard settings.minDistanceRatio > 0.001 else { return 0 }

        let targets = characters.filter {
            $0.kind.isOverlapTarget && !$0.isPendingDeletion && $0.state != .dying &&
            $0.state != .giftLeaving && $0.state != .giftSearching && $0.state != .giftReturning
        }
        guard targets.count >= 2 else { return 0 }

        let dtScale = min(2.0, max(0.25, dtMs / 16.6667))
        let maxX = max(40.0, roomSize.width - 40.0)
        let maxY = max(40.0, roomSize.height - 40.0)
        let vertRatio = settings.verticalRatio

        func weight(for c: CharacterEntity) -> Double {
            if c.isMovingByDrag || c.isInteracting || c.isPendingDeletion || c.state == .dying { return 0.0 }
            return c.kind == .baby ? 0.25 : 1.0
        }

        var dxAccum = Array(repeating: 0.0, count: targets.count)
        var dyAccum = Array(repeating: 0.0, count: targets.count)
        var touched = false

        for i in 0..<(targets.count - 1) {
            let a = targets[i]
            let wa = weight(for: a)
            for j in (i + 1)..<targets.count {
                let b = targets[j]
                let wb = weight(for: b)
                let wSum = wa + wb
                if wSum <= 0 { continue }

                let rx = ((a.stats.scaledSize + b.stats.scaledSize) * 0.5) * settings.minDistanceRatio
                if rx <= 1.0 { continue }
                let ry = rx * vertRatio

                var dx = b.pos.x - a.pos.x
                var dy = b.pos.y - a.pos.y

                if abs(dx) >= rx || abs(dy) >= ry { continue }

                if abs(dx) < 0.001 && abs(dy) < 0.001 {
                    let angle = Double((a.id * 73 + b.id * 31) % 360) * (.pi / 180.0)
                    dx = cos(angle) * 0.5
                    dy = sin(angle) * 0.5
                }

                let norm = hypot(dx / rx, dy / ry)
                if norm >= 1.0 || norm <= 0 { continue }

                let rawDist = hypot(dx, dy)
                let ux = rawDist > 0 ? dx / rawDist : 1.0
                let uy = rawDist > 0 ? dy / rawDist : 0.0
                let targetBoundary = rawDist / norm
                let penetration = max(0.0, targetBoundary - rawDist)
                if penetration <= 0 { continue }

                let effectivePush = max(0.15, settings.pushStrength)
                var pairPush = min(penetration, penetration * effectivePush * dtScale)
                if a.state == .gameReaction && b.state == .gameReaction && a.socialConfig?.partner === b {
                    pairPush *= 0.35
                }

                let shiftAX = -ux * pairPush * (wa / wSum)
                let shiftAY = -uy * pairPush * (wa / wSum)
                let shiftBX = ux * pairPush * (wb / wSum)
                let shiftBY = uy * pairPush * (wb / wSum)

                dxAccum[i] += shiftAX
                dyAccum[i] += shiftAY
                dxAccum[j] += shiftBX
                dyAccum[j] += shiftBY
                touched = true

                if a.state == .gameApproaching || b.state == .gameApproaching {
                    widenSocialTargetsIfNeeded(a: a, b: b, minSep: targetBoundary, maxX: maxX)
                }
            }
        }

        guard touched else { return 0 }
        var movedCount = 0
        for (idx, c) in targets.enumerated() {
            if abs(dxAccum[idx]) > 0.0001 || abs(dyAccum[idx]) > 0.0001 {
                c.pos.x = min(maxX, max(40.0, c.pos.x + dxAccum[idx]))
                c.pos.y = min(maxY, max(40.0, c.pos.y + dyAccum[idx]))
                movedCount += 1
            }
        }
        return movedCount
    }

    public func resolveCollisionsWithBounce(
        characters: [CharacterEntity],
        roomSize: (width: Double, height: Double),
        settings: OverlapSettings,
        dtMs: Double
    ) -> Int {
        if !pairBounceCooldownsMs.isEmpty {
            for key in Array(pairBounceCooldownsMs.keys) {
                guard let rem = pairBounceCooldownsMs[key] else { continue }
                let next = rem - dtMs
                if next <= 0 {
                    pairBounceCooldownsMs.removeValue(forKey: key)
                } else {
                    pairBounceCooldownsMs[key] = next
                }
            }
        }

        guard settings.minDistanceRatio > 0.001 else { return 0 }

        let targets = characters.filter {
            $0.kind.isOverlapTarget && !$0.isPendingDeletion && $0.state != .dying &&
            $0.state != .giftLeaving && $0.state != .giftSearching && $0.state != .giftReturning
        }
        guard targets.count >= 2 else { return 0 }

        func velocity(for c: CharacterEntity) -> (vx: Double, vy: Double) {
            let isMovingState = (c.state == .walking || c.state == .itemApproaching || c.state == .gameApproaching)
            if isMovingState && c.isDestinationSet && !c.isMovingByDrag && !c.isInteracting && c.distanceToTarget > 5.0 {
                let spd = c.getMoveSpeed() * 60.0
                let ang = atan2(c.targetPos.y - c.pos.y, c.targetPos.x - c.pos.x)
                return (cos(ang) * spd + c.bounceVx, sin(ang) * spd + c.bounceVy)
            }
            return (c.bounceVx, c.bounceVy)
        }

        func weight(for c: CharacterEntity) -> Double {
            if c.isMovingByDrag || c.isInteracting || c.isPendingDeletion || c.state == .dying { return 0.0 }
            return c.kind == .baby ? 0.35 : 1.0
        }

        var bouncedPairs = 0
        for i in 0..<(targets.count - 1) {
            let a = targets[i]
            let wa = weight(for: a)
            for j in (i + 1)..<targets.count {
                let b = targets[j]
                let wb = weight(for: b)
                let wSum = wa + wb
                if wSum <= 0 { continue }

                if a.socialConfig?.partner === b { continue }
                if a.state == .giftLeaving || a.state == .giftReturning ||
                    b.state == .giftLeaving || b.state == .giftReturning {
                    continue
                }

                let lo = UInt64(min(a.id, b.id))
                let hi = UInt64(max(a.id, b.id))
                let pairKey = (lo << 32) | (hi & 0xFFFF_FFFF)
                if pairBounceCooldownsMs[pairKey] != nil { continue }

                let rx = ((a.stats.scaledSize + b.stats.scaledSize) * 0.5) * settings.minDistanceRatio
                if rx <= 1.0 { continue }
                let ry = rx * settings.verticalRatio

                var dx = b.pos.x - a.pos.x
                var dy = b.pos.y - a.pos.y
                if abs(dx) >= rx || abs(dy) >= ry { continue }

                if abs(dx) < 0.001 && abs(dy) < 0.001 {
                    let angle = Double((a.id * 73 + b.id * 31) % 360) * (.pi / 180.0)
                    dx = cos(angle) * 0.5
                    dy = sin(angle) * 0.5
                }

                let norm = hypot(dx / rx, dy / ry)
                if norm >= 1.0 || norm <= 0 { continue }

                let rawDist = hypot(dx, dy)
                let ux = rawDist > 0 ? dx / rawDist : 1.0
                let uy = rawDist > 0 ? dy / rawDist : 0.0

                let vA = velocity(for: a)
                let vB = velocity(for: b)
                let closingSpeed = (vA.vx - vB.vx) * ux + (vA.vy - vB.vy) * uy
                if closingSpeed <= 1.0 { continue }

                pairBounceCooldownsMs[pairKey] = 280.0
                bouncedPairs += 1

                // 同一アイテムへ接近中のスピキ同士：先頭を妨害せず、後続を回り込ませる
                if a.state == .itemApproaching && b.state == .itemApproaching,
                   let item = a.targetItem, item === b.targetItem {
                    let distA = a.pos.distance(to: item.pos)
                    let distB = b.pos.distance(to: item.pos)
                    let aLeads = (abs(distA - distB) > 0.001) ? (distA < distB) : (a.id < b.id)
                    let leader = aLeads ? a : b
                    let trailer = aLeads ? b : a
                    if weight(for: trailer) > 0 {
                        deflectAroundItem(
                            mover: trailer,
                            other: leader,
                            item: item,
                            impulseSpeed: 45.0 * settings.pushStrength * max(0.5, trailer.stats.sizeScale),
                            roomSize: roomSize
                        )
                    }
                    continue
                }

                // 同一アイテムを使用中のキャラと接近中キャラ：接近側を反対側の側面へ回り込ませる
                if a.state == .itemApproaching && b.state == .itemAction,
                   let item = a.targetItem, item === b.activeItem {
                    if wa > 0 {
                        deflectAroundItem(
                            mover: a,
                            other: b,
                            item: item,
                            impulseSpeed: 35.0 * settings.pushStrength * max(0.5, a.stats.sizeScale),
                            roomSize: roomSize
                        )
                    }
                    continue
                }
                if b.state == .itemApproaching && a.state == .itemAction,
                   let item = b.targetItem, item === a.activeItem {
                    if wb > 0 {
                        deflectAroundItem(
                            mover: b,
                            other: a,
                            item: item,
                            impulseSpeed: 35.0 * settings.pushStrength * max(0.5, b.stats.sizeScale),
                            roomSize: roomSize
                        )
                    }
                    continue
                }

                // 通常のスピキ同士の衝突（強い跳ね返りをやめ、方向転換＋大幅減速＋ごく小さなクッション）
                let avgScale = max(0.5, (a.stats.scaledSize + b.stats.scaledSize) / 320.0)
                let rawBounce = max(12.0 * avgScale, min(55.0 * avgScale, closingSpeed * 0.18))
                let baseImpulse = rawBounce * settings.pushStrength
                let aMoving = (a.state == .walking || a.state == .itemApproaching || a.state == .gameApproaching) && a.isDestinationSet
                let bMoving = (b.state == .walking || b.state == .itemApproaching || b.state == .gameApproaching) && b.isDestinationSet

                if wa > 0 {
                    a.bounceVx = 0
                    a.bounceVy = 0
                    if baseImpulse > 0.001 {
                        let factorA = (wb <= 0) ? 1.0 : max(wa / wSum, aMoving ? 0.75 : 0.35)
                        a.applyBounceImpulse(vx: -ux * baseImpulse * factorA, vy: -uy * baseImpulse * factorA)
                    }
                    a.redirectWalkAfterBounce(normalX: -ux, normalY: -uy, roomSize: roomSize)
                    a.triggerCollisionSlowdown()
                }
                if wb > 0 {
                    b.bounceVx = 0
                    b.bounceVy = 0
                    if baseImpulse > 0.001 {
                        let factorB = (wa <= 0) ? 1.0 : max(wb / wSum, bMoving ? 0.75 : 0.35)
                        b.applyBounceImpulse(vx: ux * baseImpulse * factorB, vy: uy * baseImpulse * factorB)
                    }
                    b.redirectWalkAfterBounce(normalX: ux, normalY: uy, roomSize: roomSize)
                    b.triggerCollisionSlowdown()
                }
            }
        }
        return bouncedPairs
    }

    private func deflectAroundItem(
        mover: CharacterEntity,
        other: CharacterEntity,
        item: ItemEntity,
        impulseSpeed: Double,
        roomSize: (width: Double, height: Double)
    ) {
        var fx = mover.pos.x - item.pos.x
        var fy = mover.pos.y - item.pos.y
        let fLen = hypot(fx, fy)
        if fLen > 0.001 {
            fx /= fLen
            fy /= fLen
        } else {
            let angle = Double((mover.id * 53 + other.id * 29) % 360) * (.pi / 180.0)
            fx = cos(angle)
            fy = sin(angle)
        }
        let p1x = -fy
        let p1y = fx
        let p2x = fy
        let p2y = -fx
        let d1 = hypot((mover.pos.x + p1x * 20.0) - other.pos.x, (mover.pos.y + p1y * 20.0) - other.pos.y)
        let d2 = hypot((mover.pos.x + p2x * 20.0) - other.pos.x, (mover.pos.y + p2y * 20.0) - other.pos.y)
        let perpX = (d1 >= d2) ? p1x : p2x
        let perpY = (d1 >= d2) ? p1y : p2y

        if impulseSpeed > 0.001 {
            mover.applyBounceImpulse(
                vx: (perpX * 0.85 + fx * 0.35) * impulseSpeed,
                vy: (perpY * 0.85 + fy * 0.35) * impulseSpeed
            )
        }

        var dirX = fx * 0.5 + perpX * 0.85
        var dirY = fy * 0.5 + perpY * 0.85
        let dirLen = hypot(dirX, dirY)
        if dirLen > 0.001 {
            dirX /= dirLen
            dirY /= dirLen
        }
        let flankDist = max(20.0, mover.itemApproachOffset * mover.stats.sizeScale)
        let maxX = max(60.0, roomSize.width - 50.0)
        let maxY = max(60.0, roomSize.height - 50.0)
        mover.targetPos = LogicalPoint(
            x: min(maxX, max(50.0, item.pos.x + dirX * flankDist)),
            y: min(maxY, max(50.0, item.pos.y + dirY * flankDist))
        )
        mover.isDestinationSet = true
        if abs(mover.targetPos.x - mover.pos.x) > 1.0 {
            mover.facingLeft = mover.targetPos.x < mover.pos.x
        }
    }

    private func widenSocialTargetsIfNeeded(a: CharacterEntity, b: CharacterEntity, minSep: Double, maxX: Double) {
        guard let partner = a.socialConfig?.partner, partner === b else { return }
        guard a.state == .gameApproaching && b.state == .gameApproaching else { return }
        let curTargetGap = hypot(b.targetPos.x - a.targetPos.x, b.targetPos.y - a.targetPos.y)
        let desiredGap = ceil(minSep) + 6.0
        guard curTargetGap < desiredGap else { return }

        let midX = (a.targetPos.x + b.targetPos.x) * 0.5
        let half = desiredGap * 0.5
        if a.targetPos.x <= b.targetPos.x {
            a.targetPos.x = min(maxX, max(40.0, midX - half))
            b.targetPos.x = min(maxX, max(40.0, midX + half))
        } else {
            b.targetPos.x = min(maxX, max(40.0, midX - half))
            a.targetPos.x = min(maxX, max(40.0, midX + half))
        }
    }
}
