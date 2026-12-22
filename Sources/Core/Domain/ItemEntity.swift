import Foundation

public enum ItemUpdateResult: Equatable {
    case none
    case delete
    case transform(ItemTransformConfig)
}

/// フィールドに配置されたアイテムを表すモデルクラス
public final class ItemEntity: Identifiable {
    public let uuid = UUID()
    public var id: String
    public var type: String
    public var pos: LogicalPoint
    public var baseSize: Double
    public var sizeScale: Double

    public var scaledSize: Double {
        (baseSize * sizeScale).rounded()
    }

    public var elapsedMs: Double = 0
    public var isInitialGift: Bool
    public var displayText: String?
    public var textDisplayRemainingMs: Double = 0

    public var maxDurability: Int
    public var durability: Int
    public var lifespanMs: Double?
    public var sourceCharId: Int? = nil
    public weak var carriedBy: CharacterEntity?

    public init(
        id: String,
        definition: ItemDefinition?,
        x: Double,
        y: Double,
        type: String? = nil,
        sizeScale: Double = 1.0,
        isInitialGift: Bool = true
    ) {
        self.id = id
        self.type = definition?.type ?? type ?? "item"
        let defaultBase = self.type == "furniture" ? 100.0 : 40.0
        self.baseSize = definition?.size ?? defaultBase
        self.sizeScale = GameConstants.clampScale(sizeScale)
        self.pos = LogicalPoint(x: x, y: y)
        self.isInitialGift = isInitialGift

        if let text = definition?.text, !text.isEmpty {
            self.displayText = text
            self.textDisplayRemainingMs = 15000
        }

        // 食べ物は durability 未指定なら 1 回で消滅
        if let dur = definition?.durability {
            self.maxDurability = dur
        } else if definition?.nutrition != nil {
            self.maxDurability = 1
        } else {
            self.maxDurability = -1
        }
        self.durability = self.maxDurability

        if let sec = definition?.lifespan {
            self.lifespanMs = sec * 1000.0
        }
    }

    public func update(dtMs: Double, definition: ItemDefinition?, transformDurationOverrideMs: Double? = nil) -> ItemUpdateResult {
        elapsedMs += dtMs
        if textDisplayRemainingMs > 0 {
            textDisplayRemainingMs = max(0, textDisplayRemainingMs - dtMs)
        }

        if let life = lifespanMs, elapsedMs > life {
            return .delete
        }

        if let tr = definition?.transform {
            let dur = transformDurationOverrideMs ?? tr.duration
            if elapsedMs >= dur {
                return .transform(tr)
            }
        }

        return .none
    }

    /// アイテム使用/消費。消滅すべきなら true を返す
    @discardableResult
    public func consume() -> Bool {
        if maxDurability <= 0 { return false }
        durability -= 1
        return durability <= 0
    }

    public func isHit(x: Double, y: Double) -> Bool {
        let half = scaledSize / 2.0
        return abs(pos.x - x) < half && abs(pos.y - y) < half
    }

    @discardableResult
    public func setScale(_ scale: Double) -> Double {
        sizeScale = GameConstants.clampScale(scale, fallback: sizeScale)
        return sizeScale
    }

    public var durabilityOpacity: Double {
        if maxDurability > 0 && durability < maxDurability {
            return 0.2 + (Double(durability) / Double(maxDurability)) * 0.8
        }
        return 1.0
    }
}
