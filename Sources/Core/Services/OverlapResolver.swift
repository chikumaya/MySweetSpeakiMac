import Foundation

/// スピキ同士（大人・子供・赤ちゃん）の楕円形ソフト押し出し分離を担当するクラス
public final class OverlapResolver {
    public init() {}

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
        dtMs: Double,
        items: [ItemEntity] = []
    ) -> Int {
        let deathWimples = items.filter { $0.id == "DeathWimple" }
        let doPairwise = settings.minDistanceRatio > 0.001 && settings.pushStrength > 0.001
        guard doPairwise || !deathWimples.isEmpty else { return 0 }

        let targets = characters.filter {
            $0.kind.isOverlapTarget && !$0.isPendingDeletion && $0.state != .dying &&
            $0.state != .giftLeaving && $0.state != .giftSearching && $0.state != .giftReturning
        }
        guard !targets.isEmpty else { return 0 }

        let dtScale = min(2.0, max(0.25, dtMs / 16.6667))
        let maxX = max(40.0, roomSize.width - 40.0)
        let maxY = max(40.0, roomSize.height - 40.0)
        let vertRatio = settings.verticalRatio
        var movedIDs = Set<Int>()

        if doPairwise && targets.count >= 2 {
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

                    var pairPush = min(penetration, penetration * settings.pushStrength * dtScale)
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

            if touched {
                for (idx, c) in targets.enumerated() {
                    if abs(dxAccum[idx]) > 0.0001 || abs(dyAccum[idx]) > 0.0001 {
                        c.pos.x = min(maxX, max(40.0, c.pos.x + dxAccum[idx]))
                        c.pos.y = min(maxY, max(40.0, c.pos.y + dyAccum[idx]))
                        movedIDs.insert(c.id)
                    }
                }
            }
        }

        if !deathWimples.isEmpty {
            let dwPush = max(0.35, settings.pushStrength)
            for dw in deathWimples {
                for c in targets {
                    if c.isMovingByDrag || c.isInteracting || c.isPendingDeletion || c.state == .dying { continue }
                    let minDist = ItemSystem.deathWimpleRingRadius(for: c, item: dw) - 8.0 * c.stats.sizeScale
                    var dx = c.pos.x - dw.pos.x
                    var dy = c.pos.y - dw.pos.y
                    var rawDist = hypot(dx, dy)
                    if rawDist < 0.001 {
                        let angle = Double(c.id % 12) * (.pi / 6.0)
                        dx = cos(angle)
                        dy = sin(angle)
                        rawDist = 1.0
                    }
                    guard rawDist < minDist else { continue }
                    let penetration = minDist - rawDist
                    let push = min(penetration, penetration * dwPush * dtScale)
                    c.pos.x = min(maxX, max(40.0, c.pos.x + (dx / rawDist) * push))
                    c.pos.y = min(maxY, max(40.0, c.pos.y + (dy / rawDist) * push))
                    movedIDs.insert(c.id)
                }
            }
        }

        return movedIDs.count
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
