import AppKit
import SpriteKit
import SpeakiCore

/// SpriteKit (Metal) による低CPUルーム描画シーン
/// GameWorld の左上原点座標を SpriteKit の左下原点座標へ変換し、
/// ダーティチェック付きノードプールで60fps描画コストを最小化する。
@MainActor
final class SpeakiRoomScene: SKScene {
    let world: GameWorld
    let textures: AssetTextureStore

    var onPeriodicUIUpdate: (() -> Void)?
    var onClickPlaceAt: ((LogicalPoint) -> Bool)?

    private var backgroundNode: SKSpriteNode?
    private var hideoutNode: SKSpriteNode?
    private var charNodes: [Int: CharacterVisualNode] = [:]
    private var itemNodes: [UUID: ItemVisualNode] = [:]

    private var lastUpdateTime: TimeInterval?
    private var uiSyncAccumMs: Double = 0

    init(world: GameWorld, textures: AssetTextureStore, size: CGSize = CGSize(width: GameConstants.defaultRoomWidth, height: GameConstants.defaultRoomHeight)) {
        self.world = world
        self.textures = textures
        super.init(size: size)
        self.scaleMode = .resizeFill
        self.backgroundColor = NSColor(calibratedRed: 0.96, green: 0.94, blue: 0.89, alpha: 1.0)
        setupStaticEnvironment()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupStaticEnvironment() {
        let bg = SKSpriteNode(texture: textures.texture(for: "backgrounds/background.png"))
        bg.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        bg.zPosition = 0
        addChild(bg)
        self.backgroundNode = bg

        if let hideoutTex = textures.texture(for: "hideout.png") {
            let hideout = SKSpriteNode(texture: hideoutTex)
            let aspect = hideoutTex.size().width > 0 ? hideoutTex.size().height / hideoutTex.size().width : 1.0
            let w: CGFloat = 280
            hideout.size = CGSize(width: w, height: w * aspect)
            hideout.anchorPoint = CGPoint(x: 0, y: 1) // 左上アンカー
            hideout.zPosition = 2000
            addChild(hideout)
            self.hideoutNode = hideout
        }
        layoutStaticEnvironment()
    }

    private func layoutStaticEnvironment() {
        if let bg = backgroundNode {
            bg.position = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            if let tex = bg.texture, tex.size().width > 0, tex.size().height > 0 {
                // aspect-fill
                let sx = size.width / tex.size().width
                let sy = size.height / tex.size().height
                let scale = max(sx, sy)
                bg.size = CGSize(width: tex.size().width * scale, height: tex.size().height * scale)
            } else {
                bg.size = size
            }
        }
        if let hideout = hideoutNode {
            // CSS: top: -20px; left: -20px; width: 280px;
            hideout.position = CGPoint(x: -20, y: size.height + 20)
        }
    }

    override func didMove(to view: SKView) {
        super.didMove(to: view)
        lastUpdateTime = nil
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        if size.width > 120, size.height > 120 {
            world.roomSize = (Double(size.width), Double(size.height))
        }
        layoutStaticEnvironment()
    }

    // MARK: - 座標変換
    func toSKPoint(_ p: LogicalPoint) -> CGPoint {
        CGPoint(x: p.x, y: Double(size.height) - p.y)
    }

    func toLogicalPoint(_ p: CGPoint) -> LogicalPoint {
        LogicalPoint(x: Double(p.x), y: Double(size.height - p.y))
    }

    // MARK: - フレームループ
    override func update(_ currentTime: TimeInterval) {
        if let last = lastUpdateTime, currentTime <= last {
            return
        }
        let dtMs: Double
        if let last = lastUpdateTime {
            dtMs = min(100.0, max(0.0, (currentTime - last) * 1000.0))
        } else {
            dtMs = 16.6667
        }
        lastUpdateTime = currentTime

        if world.isGameStarted && !world.isPausedForDebug {
            world.step(dtMs: dtMs)
        }

        syncEntities()
        flushParticleEffects()
        world.diagnostics.recordFrame(
            dtMs: dtMs,
            skNodeCount: children.count,
            skCharNodeCount: charNodes.count,
            skItemNodeCount: itemNodes.count
        )

        uiSyncAccumMs += dtMs
        if uiSyncAccumMs >= 250.0 {
            uiSyncAccumMs = 0
            onPeriodicUIUpdate?()
        }
    }

    func forceSyncNow() {
        syncEntities()
        flushParticleEffects()
    }

    private func syncEntities() {
        // キャラクター同期（プール差分更新）
        var activeCharIds = Set<Int>()
        activeCharIds.reserveCapacity(world.characters.count)

        for char in world.characters {
            activeCharIds.insert(char.id)
            let node: CharacterVisualNode
            if let existing = charNodes[char.id] {
                node = existing
            } else {
                node = CharacterVisualNode(textures: textures)
                charNodes[char.id] = node
                addChild(node)
            }
            node.sync(
                with: char,
                position: toSKPoint(char.pos),
                isHighlighted: world.highlightedCharId == char.id
            )
        }

        for (id, node) in charNodes where !activeCharIds.contains(id) {
            node.removeFromParent()
            charNodes.removeValue(forKey: id)
        }

        // アイテム同期（プール差分更新）
        var activeItemIDs = Set<UUID>()
        activeItemIDs.reserveCapacity(world.items.placedItems.count)

        for item in world.items.placedItems {
            activeItemIDs.insert(item.uuid)
            let node: ItemVisualNode
            if let existing = itemNodes[item.uuid] {
                node = existing
            } else {
                node = ItemVisualNode(textures: textures)
                itemNodes[item.uuid] = node
                addChild(node)
            }
            let def = world.catalog.items[item.id]
            node.sync(with: item, definition: def, position: toSKPoint(item.pos))
        }

        for (uuid, node) in itemNodes where !activeItemIDs.contains(uuid) {
            node.removeFromParent()
            itemNodes.removeValue(forKey: uuid)
        }
    }

    private func flushParticleEffects() {
        guard !world.pendingParticles.isEmpty else { return }
        let batch = world.pendingParticles
        world.pendingParticles.removeAll(keepingCapacity: true)

        for evt in batch {
            let pt = toSKPoint(evt.pos)
            switch evt.kind {
            case .heart:
                let label = SKLabelNode(text: "❤️")
                label.fontSize = 24
                label.position = pt
                label.zPosition = 2500
                label.setScale(0.01)
                label.alpha = 0.0
                addChild(label)

                let phase1 = SKAction.group([
                    SKAction.moveBy(x: 0, y: 20, duration: 0.24),
                    SKAction.scale(to: 1.2, duration: 0.24),
                    SKAction.rotate(toAngle: -15.0 * (.pi / 180.0), duration: 0.24),
                    SKAction.fadeAlpha(to: 1.0, duration: 0.24)
                ])
                phase1.timingMode = .easeOut

                let phase2 = SKAction.group([
                    SKAction.moveBy(x: 20, y: 80, duration: 0.96),
                    SKAction.scale(to: 0.8, duration: 0.96),
                    SKAction.rotate(toAngle: 15.0 * (.pi / 180.0), duration: 0.96),
                    SKAction.fadeAlpha(to: 0.0, duration: 0.96)
                ])
                phase2.timingMode = .easeOut

                label.run(.sequence([phase1, phase2, .removeFromParent()]))

            case .hit:
                let spark = SKSpriteNode(texture: Self.hitSparkTexture, size: CGSize(width: 60, height: 60))
                spark.position = pt
                spark.zPosition = 2500
                spark.setScale(0.2)
                spark.zRotation = 0
                spark.alpha = 0.0
                addChild(spark)

                let phase1 = SKAction.group([
                    SKAction.scale(to: 1.5, duration: 0.08),
                    SKAction.rotate(toAngle: -20.0 * (.pi / 180.0), duration: 0.08),
                    SKAction.fadeAlpha(to: 1.0, duration: 0.08)
                ])
                phase1.timingMode = .easeOut

                let phase2 = SKAction.group([
                    SKAction.scale(to: 2.0, duration: 0.32),
                    SKAction.rotate(toAngle: -45.0 * (.pi / 180.0), duration: 0.32),
                    SKAction.fadeAlpha(to: 0.0, duration: 0.32)
                ])
                phase2.timingMode = .easeOut

                spark.run(.sequence([phase1, phase2, .removeFromParent()]))

            case .grief:
                let ring = SKShapeNode(circleOfRadius: 16)
                ring.position = pt
                ring.zPosition = 2490
                ring.fillColor = .clear
                ring.strokeColor = NSColor.systemIndigo.withAlphaComponent(0.8)
                ring.lineWidth = 2.5
                addChild(ring)
                let expand = SKAction.scale(to: 3.4, duration: 0.75)
                expand.timingMode = .easeOut
                let ringFade = SKAction.fadeOut(withDuration: 0.75)
                ring.run(.sequence([.group([expand, ringFade]), .removeFromParent()]))

                let tear = SKLabelNode(text: "💧")
                tear.fontSize = 20
                tear.position = CGPoint(x: pt.x + Double.random(in: -14...14), y: pt.y + 18)
                tear.zPosition = 2500
                addChild(tear)
                let fall = SKAction.moveBy(x: 0, y: -36, duration: 0.9)
                fall.timingMode = .easeIn
                let tearFade = SKAction.fadeOut(withDuration: 0.9)
                tear.run(.sequence([.group([fall, tearFade]), .removeFromParent()]))
            }
        }
    }

    // MARK: - 共有プロシージャルテクスチャ
    private static let hitSparkTexture: SKTexture = {
        let size: CGFloat = 60
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size),
            pixelsHigh: Int(size),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        if let gfx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gfx
            let ctx = gfx.cgContext
            ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

            let pts: [(CGFloat, CGFloat)] = [
                (0.50, 0.00), (0.61, 0.35), (0.98, 0.35), (0.68, 0.57),
                (0.79, 0.91), (0.50, 0.70), (0.21, 0.91), (0.32, 0.57),
                (0.02, 0.35), (0.39, 0.35)
            ]
            let path = CGMutablePath()
            for (idx, p) in pts.enumerated() {
                let pt = CGPoint(x: p.0 * size, y: (1.0 - p.1) * size)
                if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            ctx.addPath(path)
            ctx.clip()

            let colors: [CGColor] = [
                NSColor.white.cgColor,
                NSColor.white.cgColor,
                NSColor(calibratedRed: 1.0, green: 235.0 / 255.0, blue: 59.0 / 255.0, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 244.0 / 255.0, green: 67.0 / 255.0, blue: 54.0 / 255.0, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 244.0 / 255.0, green: 67.0 / 255.0, blue: 54.0 / 255.0, alpha: 0.9).cgColor
            ]
            let locations: [CGFloat] = [0.0, 0.10, 0.40, 0.80, 1.0]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations) {
                let center = CGPoint(x: size * 0.5, y: size * 0.5)
                ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: size * 0.5, options: [.drawsAfterEndLocation])
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let img = NSImage(size: NSSize(width: size, height: size))
        img.addRepresentation(rep)
        let tex = SKTexture(image: img)
        tex.filteringMode = .linear
        return tex
    }()

    // MARK: - マウス / トラックパッド入力
    override func mouseDown(with event: NSEvent) {
        guard world.isGameStarted else { return }
        let skPos = event.location(in: self)
        let logical = toLogicalPoint(skPos)
        if let onPlace = onClickPlaceAt, onPlace(logical) {
            return
        }
        world.input.handlePointerDown(x: logical.x, y: logical.y)
    }

    override func mouseDragged(with event: NSEvent) {
        guard world.isGameStarted else { return }
        let logical = toLogicalPoint(event.location(in: self))
        world.input.handlePointerMove(x: logical.x, y: logical.y)
    }

    override func mouseUp(with event: NSEvent) {
        guard world.isGameStarted else { return }
        world.input.handlePointerUp(isCancel: false)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard world.isGameStarted else { return }
        let logical = toLogicalPoint(event.location(in: self))
        world.input.handleRightClick(x: logical.x, y: logical.y)
    }
}

// MARK: - キャラクター描画ノード
@MainActor
private final class CharacterVisualNode: SKNode {
    private static let warpGridCount = 4
    private static let warpSourcePositions: [SIMD2<Float>] = {
        var pts: [SIMD2<Float>] = []
        pts.reserveCapacity((warpGridCount + 1) * (warpGridCount + 1))
        for row in 0...warpGridCount {
            let v = Float(row) / Float(warpGridCount)
            for col in 0...warpGridCount {
                let u = Float(col) / Float(warpGridCount)
                pts.append(SIMD2<Float>(u, v))
            }
        }
        return pts
    }()

    private static let happyGlowTexture = makeRadialGlowTexture(
        color: NSColor(calibratedRed: 1.0, green: 215.0 / 255.0, blue: 0.0, alpha: 1.0)
    )
    private static let highlightGlowTexture = makeRadialGlowTexture(
        color: NSColor(calibratedRed: 1.0, green: 20.0 / 255.0, blue: 147.0 / 255.0, alpha: 1.0)
    )

    private static let cssFilterShader: SKShader = {
        let source = """
        void main() {
            vec4 c = texture2D(u_texture, v_tex_coord);
            if (c.a <= 0.001) {
                gl_FragColor = vec4(0.0);
            } else {
                vec3 rgb = c.rgb / c.a;
                float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
                rgb = mix(rgb, vec3(luma), clamp(a_extra.x, 0.0, 1.0));
                rgb = mix(vec3(luma), rgb, a_filter.z);
                float cH = cos(a_filter.x);
                float sH = sin(a_filter.x);
                mat3 hueMat = mat3(
                    vec3(0.213 + cH * 0.787 - sH * 0.213, 0.213 - cH * 0.213 + sH * 0.143, 0.213 - cH * 0.213 - sH * 0.787),
                    vec3(0.715 - cH * 0.715 - sH * 0.715, 0.715 + cH * 0.285 + sH * 0.140, 0.715 - cH * 0.715 + sH * 0.715),
                    vec3(0.072 - cH * 0.072 + sH * 0.928, 0.072 - cH * 0.072 - sH * 0.283, 0.072 + cH * 0.928 + sH * 0.072)
                );
                rgb = hueMat * rgb;
                rgb = (rgb - 0.5) * a_filter.w + 0.5;
                rgb = rgb * a_filter.y;
                rgb = clamp(rgb, 0.0, 1.0);
                gl_FragColor = vec4(rgb * c.a, c.a) * v_color_mix.a;
            }
        }
        """
        let shader = SKShader(source: source)
        shader.attributes = [
            SKAttribute(name: "a_filter", type: .vectorFloat4),
            SKAttribute(name: "a_extra", type: .vectorFloat2)
        ]
        return shader
    }()

    private static func makeRadialGlowTexture(color: NSColor) -> SKTexture {
        let size: CGFloat = 128
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size),
            pixelsHigh: Int(size),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        if let gfx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gfx
            let ctx = gfx.cgContext
            ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

            let colors: [CGColor] = [
                color.withAlphaComponent(0.75).cgColor,
                color.withAlphaComponent(0.42).cgColor,
                color.withAlphaComponent(0.0).cgColor
            ]
            let locations: [CGFloat] = [0.0, 0.45, 1.0]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations) {
                let center = CGPoint(x: size * 0.5, y: size * 0.5)
                ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: size * 0.5, options: [])
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let img = NSImage(size: NSSize(width: size, height: size))
        img.addRepresentation(rep)
        let tex = SKTexture(image: img)
        tex.filteringMode = .linear
        return tex
    }

    private unowned let textures: AssetTextureStore
    private let bodySprite = SKSpriteNode()
    private let happyGlowSprite = SKSpriteNode(texture: happyGlowTexture)
    private let highlightGlowSprite = SKSpriteNode(texture: highlightGlowTexture)
    private let highlightMarkerContainer = SKNode()
    private let highlightMarkerLabel = SKLabelNode(text: "▼")
    private let giftSprite = SKSpriteNode()
    private let footImageSprite = SKSpriteNode()
    private let emojiContainer = SKNode()
    private let emojiLabel = SKLabelNode()
    private let nameTagBg = SKShapeNode()
    private let nameTagLabel = SKLabelNode()
    private let bubbleBg = SKShapeNode()
    private let bubbleLabel = SKLabelNode()
    private let statusBarsNode = SKNode()
    private let friendshipFillSprite: SKSpriteNode
    private let hungerFillSprite: SKSpriteNode

    private let barWidth: CGFloat = 60.0
    private let barHeight: CGFloat = 3.5

    private var cachedImageKey: String?
    private var cachedAnimatedPath: String?
    private var cachedScaledSize: Double = -1
    private var cachedSpeechText: String?
    private var cachedBubbleWidth: CGFloat = 60.0
    private var cachedName: String?
    private var cachedEmoji: String?
    private var cachedFootImage: String?
    private var cachedHappyGlowing: Bool = false
    private var cachedHighlighted: Bool = false
    private var cachedHunger: Double = -1000
    private var cachedFriendship: Double = -1000
    private var cachedGaugesVisible: Bool?
    private var isFilterShaderAttached: Bool = false

    init(textures: AssetTextureStore) {
        self.textures = textures
        self.friendshipFillSprite = SKSpriteNode(
            color: NSColor(calibratedRed: 1.0, green: 105.0 / 255.0, blue: 180.0 / 255.0, alpha: 1.0),
            size: CGSize(width: 60, height: 3.5)
        )
        self.hungerFillSprite = SKSpriteNode(
            color: NSColor(calibratedRed: 1.0, green: 165.0 / 255.0, blue: 0.0, alpha: 1.0),
            size: CGSize(width: 60, height: 3.5)
        )
        super.init()

        happyGlowSprite.zPosition = -2
        happyGlowSprite.isHidden = true
        addChild(happyGlowSprite)

        highlightGlowSprite.zPosition = -1
        highlightGlowSprite.isHidden = true
        addChild(highlightGlowSprite)

        footImageSprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        footImageSprite.size = CGSize(width: 80, height: 80)
        footImageSprite.zPosition = -0.5
        footImageSprite.isHidden = true
        addChild(footImageSprite)

        bodySprite.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        bodySprite.zPosition = 0
        addChild(bodySprite)

        if let giftTex = textures.texture(for: "gift.png") {
            giftSprite.texture = giftTex
            let aspect = giftTex.size().width > 0 ? giftTex.size().height / giftTex.size().width : 1.0
            giftSprite.size = CGSize(width: 60, height: 60 * aspect)
        } else {
            giftSprite.size = CGSize(width: 60, height: 60)
        }
        giftSprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        giftSprite.zPosition = 50
        giftSprite.isHidden = true
        addChild(giftSprite)

        // フィールドステータスバー（好感度 / 空腹度）
        let barGap: CGFloat = 2.5
        let topY = (barHeight + barGap) * 0.5
        let bottomY = -(barHeight + barGap) * 0.5
        let trackRect = CGRect(x: -barWidth * 0.5, y: -barHeight * 0.5, width: barWidth, height: barHeight)

        let friendshipTrack = SKShapeNode(rect: trackRect, cornerRadius: 1.75)
        friendshipTrack.fillColor = NSColor.black.withAlphaComponent(0.22)
        friendshipTrack.strokeColor = .clear
        friendshipTrack.position = CGPoint(x: 0, y: topY)
        statusBarsNode.addChild(friendshipTrack)

        friendshipFillSprite.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        friendshipFillSprite.position = CGPoint(x: -barWidth * 0.5, y: topY)
        friendshipFillSprite.zPosition = 1
        statusBarsNode.addChild(friendshipFillSprite)

        let hungerTrack = SKShapeNode(rect: trackRect, cornerRadius: 1.75)
        hungerTrack.fillColor = NSColor.black.withAlphaComponent(0.22)
        hungerTrack.strokeColor = .clear
        hungerTrack.position = CGPoint(x: 0, y: bottomY)
        statusBarsNode.addChild(hungerTrack)

        hungerFillSprite.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        hungerFillSprite.position = CGPoint(x: -barWidth * 0.5, y: bottomY)
        hungerFillSprite.zPosition = 1
        statusBarsNode.addChild(hungerFillSprite)

        statusBarsNode.zPosition = 70
        statusBarsNode.alpha = 0.78
        addChild(statusBarsNode)

        // ネームタグ
        nameTagBg.fillColor = NSColor.white.withAlphaComponent(0.78)
        nameTagBg.strokeColor = NSColor.white.withAlphaComponent(0.9)
        nameTagBg.lineWidth = 1.0
        nameTagBg.zPosition = 80
        nameTagBg.isHidden = true
        addChild(nameTagBg)

        nameTagLabel.fontName = "HiraginoSans-W6"
        nameTagLabel.fontSize = 11
        nameTagLabel.fontColor = NSColor(calibratedRed: 93.0 / 255.0, green: 109.0 / 255.0, blue: 126.0 / 255.0, alpha: 1.0)
        nameTagLabel.verticalAlignmentMode = .center
        nameTagLabel.horizontalAlignmentMode = .center
        nameTagBg.addChild(nameTagLabel)

        // セリフ吹き出し
        bubbleBg.fillColor = NSColor.white.withAlphaComponent(0.88)
        bubbleBg.strokeColor = NSColor(calibratedRed: 1.0, green: 20.0 / 255.0, blue: 147.0 / 255.0, alpha: 1.0)
        bubbleBg.lineWidth = 2.0
        bubbleBg.zPosition = 100
        bubbleBg.isHidden = true
        addChild(bubbleBg)

        bubbleLabel.fontName = "HiraginoSans-W6"
        bubbleLabel.fontSize = 13
        bubbleLabel.fontColor = NSColor(calibratedRed: 44.0 / 255.0, green: 62.0 / 255.0, blue: 80.0 / 255.0, alpha: 1.0)
        bubbleLabel.verticalAlignmentMode = .center
        bubbleLabel.horizontalAlignmentMode = .center
        bubbleBg.addChild(bubbleLabel)

        // ハイライト ▼ マーカー
        highlightMarkerContainer.zPosition = 110
        highlightMarkerContainer.isHidden = true
        addChild(highlightMarkerContainer)

        highlightMarkerLabel.fontSize = 24
        highlightMarkerLabel.fontColor = NSColor(calibratedRed: 1.0, green: 20.0 / 255.0, blue: 147.0 / 255.0, alpha: 1.0)
        highlightMarkerLabel.verticalAlignmentMode = .center
        highlightMarkerLabel.horizontalAlignmentMode = .center
        highlightMarkerContainer.addChild(highlightMarkerLabel)

        // 絵文字オーバーレイ
        emojiContainer.zPosition = 150
        emojiContainer.isHidden = true
        addChild(emojiContainer)

        emojiLabel.fontSize = 32
        emojiLabel.verticalAlignmentMode = .center
        emojiLabel.horizontalAlignmentMode = .center
        emojiContainer.addChild(emojiLabel)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func sync(with char: CharacterEntity, position skPos: CGPoint, isHighlighted: Bool) {
        self.isHidden = (char.state == .giftSearching)
        let dist = char.animator.distortion
        // GameWorld の translateY/bobOffsetY は下向き正（bobOffsetYは負が上向き）→ SpriteKit では符号反転
        self.position = CGPoint(
            x: skPos.x + dist.translateX,
            y: skPos.y - dist.translateY - dist.bobOffsetY
        )
        self.zPosition = CGFloat(500.0 + char.pos.y * 0.1)

        let scaledSize = char.stats.scaledSize
        let imagePath = char.currentAsset?.imagefile
        if cachedImageKey != imagePath || abs(cachedScaledSize - scaledSize) > 0.5 {
            cachedImageKey = imagePath
            cachedScaledSize = scaledSize
            applyBodyTexture(imagePath: imagePath, targetSize: scaledSize)
        }

        // 左右反転・CSS準拠3D歪み・回転
        let flipX: CGFloat = char.facingLeft ? 1.0 : -1.0
        applyBodyTransform(dist: dist, flipX: flipX)

        // 死亡・幸せ発光・モーションフィルター (SKShader)
        applyBodyFilters(char: char, dist: dist)

        // 幸せ発光・ハイライト枠 & ▼マーカー
        happyGlowSprite.size = CGSize(width: scaledSize * 1.45, height: scaledSize * 1.45)
        let showHappyGlow = char.isHappyGlowing && char.state != .dying
        if cachedHappyGlowing != showHappyGlow {
            cachedHappyGlowing = showHappyGlow
            happyGlowSprite.removeAction(forKey: "happyShimmer")
            if showHappyGlow {
                happyGlowSprite.isHidden = false
                happyGlowSprite.alpha = 0.72
                happyGlowSprite.setScale(0.96)
                let up = SKAction.group([
                    SKAction.fadeAlpha(to: 1.0, duration: 1.0),
                    SKAction.scale(to: 1.06, duration: 1.0)
                ])
                up.timingMode = .easeInEaseOut
                let down = SKAction.group([
                    SKAction.fadeAlpha(to: 0.72, duration: 1.0),
                    SKAction.scale(to: 0.96, duration: 1.0)
                ])
                down.timingMode = .easeInEaseOut
                happyGlowSprite.run(.repeatForever(.sequence([up, down])), withKey: "happyShimmer")
            } else {
                happyGlowSprite.isHidden = true
            }
        }

        highlightGlowSprite.size = CGSize(width: scaledSize * 1.35, height: scaledSize * 1.35)
        highlightGlowSprite.isHidden = !isHighlighted
        highlightMarkerContainer.position = CGPoint(x: 0, y: scaledSize * 0.5 + 48.0)
        if cachedHighlighted != isHighlighted {
            cachedHighlighted = isHighlighted
            highlightMarkerLabel.removeAction(forKey: "markerBounce")
            if isHighlighted {
                highlightMarkerContainer.isHidden = false
                highlightMarkerLabel.position = .zero
                let up = SKAction.moveBy(x: 0, y: 10, duration: 0.5)
                up.timingMode = .easeInEaseOut
                let down = up.reversed()
                highlightMarkerLabel.run(.repeatForever(.sequence([up, down])), withKey: "markerBounce")
            } else {
                highlightMarkerContainer.isHidden = true
            }
        }

        // ギフト画像オーバーレイ
        let showGift = [
            CharacterState.giftReturning,
            CharacterState.giftWaitForUserReaction,
            CharacterState.giftReaction
        ].contains(char.state)
        giftSprite.isHidden = !showGift
        if showGift {
            giftSprite.position = CGPoint(x: 0, y: scaledSize * 0.5 - 15.0)
            giftSprite.xScale = flipX
        }

        // 絵文字オーバーレイ
        if cachedEmoji != char.emojiOverlay {
            cachedEmoji = char.emojiOverlay
            emojiLabel.removeAction(forKey: "emojiBounce")
            if let emoji = char.emojiOverlay, !emoji.isEmpty {
                emojiLabel.text = emoji
                emojiLabel.position = .zero
                emojiLabel.setScale(1.1)
                emojiContainer.isHidden = false
                let bounceUp = SKAction.group([
                    SKAction.scale(to: 1.2, duration: 0.5),
                    SKAction.moveTo(y: 5.0, duration: 0.5)
                ])
                bounceUp.timingMode = .easeInEaseOut
                let bounceDown = SKAction.group([
                    SKAction.scale(to: 1.1, duration: 0.5),
                    SKAction.moveTo(y: 0.0, duration: 0.5)
                ])
                bounceDown.timingMode = .easeInEaseOut
                emojiLabel.run(.repeatForever(.sequence([bounceUp, bounceDown])), withKey: "emojiBounce")
            } else {
                emojiContainer.isHidden = true
            }
        }
        emojiContainer.position = CGPoint(x: 0, y: scaledSize * 0.5 + 44.0)

        // 足元ソーシャル画像（かぼちゃ・キャンディ等）
        let footPath = (char.state == .gameReaction) ? char.socialFootImage : nil
        if cachedFootImage != footPath {
            cachedFootImage = footPath
            if let fPath = footPath, let tex = textures.texture(for: fPath) {
                footImageSprite.texture = tex
                let aspect = tex.size().width > 0 ? tex.size().height / tex.size().width : 1.0
                footImageSprite.size = CGSize(width: 80, height: 80 * aspect)
                footImageSprite.isHidden = false
            } else {
                footImageSprite.isHidden = true
            }
        }
        footImageSprite.position = CGPoint(x: 0, y: -scaledSize * 0.5 - 8.0)

        // ネームタグ
        if cachedName != char.name {
            cachedName = char.name
            if !char.name.isEmpty {
                nameTagLabel.text = char.name
                let w = max(36.0, nameTagLabel.frame.width + 16.0)
                let h = max(18.0, nameTagLabel.frame.height + 6.0)
                nameTagBg.path = CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: 10, cornerHeight: 10, transform: nil)
                nameTagBg.isHidden = false
            } else {
                nameTagBg.isHidden = true
            }
        }
        nameTagBg.position = CGPoint(x: 0, y: scaledSize * 0.5 + 14.0)

        // セリフ吹き出し（Web版と同様に currentAsset?.text がある間表示）
        let voiceText = char.currentAsset?.text
        if cachedSpeechText != voiceText {
            cachedSpeechText = voiceText
            if let text = voiceText, !text.isEmpty {
                bubbleLabel.text = text
                let w = max(60.0, bubbleLabel.frame.width + 20.0)
                let h = max(26.0, bubbleLabel.frame.height + 10.0)
                cachedBubbleWidth = w
                bubbleBg.path = CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: 14, cornerHeight: 14, transform: nil)
                bubbleBg.isHidden = false
            } else {
                bubbleBg.isHidden = true
            }
        }
        bubbleBg.position = CGPoint(x: scaledSize * 0.5 + cachedBubbleWidth * 0.5 + 8.0, y: 0)

        // フィールドステータスバー（好感度 / 空腹度）
        let gaugesVisible = (char.state != .dying && char.stats.deathProgress <= 0 && char.canInteract)
        if cachedGaugesVisible != gaugesVisible {
            cachedGaugesVisible = gaugesVisible
            statusBarsNode.isHidden = !gaugesVisible
        }
        if gaugesVisible {
            statusBarsNode.position = CGPoint(x: 0, y: -scaledSize * 0.5 - 12.0)
            let h = char.stats.hunger
            let f = char.stats.friendship
            if abs(cachedHunger - h) >= 0.5 || abs(cachedFriendship - f) >= 0.5 {
                cachedHunger = h
                cachedFriendship = f
                let fRatio = CGFloat(max(0.0, min(1.0, (f + 50.0) / 100.0)))
                let hRatio = CGFloat(max(0.0, min(1.0, h / 100.0)))
                friendshipFillSprite.size = CGSize(width: barWidth * fRatio, height: barHeight)
                hungerFillSprite.size = CGSize(width: barWidth * hRatio, height: barHeight)
            }
        }
    }

    private func applyBodyTransform(dist: VisualDistortion, flipX: CGFloat) {
        let needsWarp = abs(dist.skewX) >= 0.01 || abs(dist.rotateXDeg) >= 0.01 || abs(dist.rotateYDeg) >= 0.01
        guard needsWarp else {
            if bodySprite.warpGeometry != nil {
                bodySprite.warpGeometry = nil
            }
            bodySprite.xScale = flipX * CGFloat(dist.scaleX)
            bodySprite.yScale = CGFloat(dist.scaleY)
            bodySprite.zRotation = CGFloat(-dist.rotateZDeg) * (.pi / 180.0)
            return
        }

        let W = max(1.0, Double(bodySprite.size.width))
        let H = max(1.0, Double(bodySprite.size.height))
        let flip = Double(flipX)
        let skRad = dist.skewX * (.pi / 180.0)
        let tanSkew = tan(skRad)
        let rzRad = dist.rotateZDeg * (.pi / 180.0)
        let cosZ = cos(rzRad), sinZ = sin(rzRad)
        let ryRad = dist.rotateYDeg * (.pi / 180.0)
        let cosY = cos(ryRad), sinY = sin(ryRad)
        let rxRad = dist.rotateXDeg * (.pi / 180.0)
        let cosX = cos(rxRad), sinX = sin(rxRad)

        let s = flip * (cosY >= 0 ? 1.0 : -1.0)
        bodySprite.xScale = CGFloat(s)
        bodySprite.yScale = 1.0
        bodySprite.zRotation = 0.0

        var dst: [SIMD2<Float>] = []
        dst.reserveCapacity(Self.warpSourcePositions.count)

        for src in Self.warpSourcePositions {
            let px = (Double(src.x) - 0.5) * W
            let py = -Double(src.y) * H

            // 1. scale(scaleX * flip, scaleY)
            let x1 = px * dist.scaleX * flip
            let y1 = py * dist.scaleY
            // 2. skewX
            let x2 = x1 + y1 * tanSkew
            let y2 = y1
            // 3. rotateZ
            let x3 = x2 * cosZ - y2 * sinZ
            let y3 = x2 * sinZ + y2 * cosZ
            // 4. rotateY
            let x4 = x3 * cosY
            let y4 = y3
            let z4 = -x3 * sinY
            // 5. rotateX
            let x5 = x4
            let y5 = y4 * cosX - z4 * sinX
            let z5 = y4 * sinX + z4 * cosX
            // 6. perspective(800px)
            let persp = 800.0 / max(100.0, 800.0 - z5)
            let x6 = x5 * persp
            let y6 = y5 * persp

            let du = Float((x6 * s) / W + 0.5)
            let dv = Float(-y6 / H)
            dst.append(SIMD2<Float>(du, dv))
        }

        bodySprite.warpGeometry = SKWarpGeometryGrid(
            columns: Self.warpGridCount,
            rows: Self.warpGridCount,
            sourcePositions: Self.warpSourcePositions,
            destinationPositions: dst
        )
    }

    private func applyBodyFilters(char: CharacterEntity, dist: VisualDistortion) {
        if char.state == .dying {
            // 元バージョンの brightness = max(0, 1.0 - p * 1.2) を SpriteKit ネイティブの黒ブレンドで確実に再現
            if isFilterShaderAttached {
                bodySprite.shader = nil
                isFilterShaderAttached = false
            }
            let p = max(0.0, min(1.0, char.stats.deathProgress))
            let darkness = min(1.0, p * 1.2)
            bodySprite.color = .black
            bodySprite.colorBlendFactor = CGFloat(darkness)
            bodySprite.alpha = 1.0
            return
        }

        bodySprite.colorBlendFactor = 0.0
        let hueRad = (dist.hueRotateDeg ?? 0.0) * (.pi / 180.0)
        let saturate = dist.saturate
        let contrast = dist.contrast
        let grayscale = 0.0
        let brightness: Double
        if char.isHappyGlowing &&
            dist.hueRotateDeg == nil &&
            abs(dist.brightness - 1.0) < 0.001 &&
            abs(dist.saturate - 1.0) < 0.001 &&
            abs(dist.contrast - 1.0) < 0.001 {
            brightness = 1.0 + 0.18 * (0.5 + 0.5 * sin(CACurrentMediaTime() * Double.pi))
        } else {
            brightness = dist.brightness
        }
        bodySprite.alpha = CGFloat(max(0.0, min(1.0, dist.opacity)))

        let isNeutral = abs(hueRad) < 0.001 &&
            abs(brightness - 1.0) < 0.001 &&
            abs(saturate - 1.0) < 0.001 &&
            abs(contrast - 1.0) < 0.001 &&
            grayscale < 0.001

        if isNeutral {
            if isFilterShaderAttached {
                bodySprite.shader = nil
                isFilterShaderAttached = false
            }
        } else {
            if !isFilterShaderAttached {
                bodySprite.shader = Self.cssFilterShader
                isFilterShaderAttached = true
            }
            bodySprite.setValue(
                SKAttributeValue(vectorFloat4: SIMD4<Float>(Float(hueRad), Float(brightness), Float(saturate), Float(contrast))),
                forAttribute: "a_filter"
            )
            bodySprite.setValue(
                SKAttributeValue(vectorFloat2: SIMD2<Float>(Float(grayscale), 0)),
                forAttribute: "a_extra"
            )
        }
    }

    private func applyBodyTexture(imagePath: String?, targetSize: Double) {
        if cachedAnimatedPath != imagePath {
            bodySprite.removeAction(forKey: "gifLoop")
            cachedAnimatedPath = imagePath
            if let seq = textures.animatedTextures(for: imagePath) {
                bodySprite.texture = seq.textures.first
                let animate = SKAction.animate(with: seq.textures, timePerFrame: seq.frameDuration, resize: false, restore: false)
                bodySprite.run(.repeatForever(animate), withKey: "gifLoop")
            } else {
                bodySprite.texture = textures.texture(for: imagePath)
            }
        }

        if let tex = bodySprite.texture, tex.size().width > 0, tex.size().height > 0 {
            let maxSide = max(tex.size().width, tex.size().height)
            let ratio = CGFloat(targetSize) / maxSide
            bodySprite.size = CGSize(width: tex.size().width * ratio, height: tex.size().height * ratio)
        } else {
            bodySprite.size = CGSize(width: targetSize, height: targetSize)
        }
        bodySprite.position = CGPoint(x: 0, y: -bodySprite.size.height * 0.5)
    }
}

// MARK: - アイテム描画ノード
@MainActor
private final class ItemVisualNode: SKNode {
    private unowned let textures: AssetTextureStore
    private let sprite = SKSpriteNode()
    private let labelBg = SKShapeNode()
    private let labelNode = SKLabelNode()
    private let durabilityBg = SKShapeNode()
    private let durabilityLabel = SKLabelNode()

    private var cachedImagePath: String?
    private var cachedScaledSize: Double = -1
    private var cachedText: String?
    private var cachedDurability: Int?

    init(textures: AssetTextureStore) {
        self.textures = textures
        super.init()

        sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        addChild(sprite)

        labelBg.fillColor = NSColor.white.withAlphaComponent(0.9)
        labelBg.strokeColor = NSColor(calibratedWhite: 0.25, alpha: 0.3)
        labelBg.lineWidth = 1.0
        labelBg.zPosition = 20
        labelBg.isHidden = true
        addChild(labelBg)

        labelNode.fontName = "HiraginoSans-W6"
        labelNode.fontSize = 12
        labelNode.fontColor = NSColor(calibratedWhite: 0.15, alpha: 1.0)
        labelNode.verticalAlignmentMode = .center
        labelNode.horizontalAlignmentMode = .center
        labelBg.addChild(labelNode)

        durabilityBg.fillColor = NSColor.black.withAlphaComponent(0.68)
        durabilityBg.strokeColor = NSColor.white.withAlphaComponent(0.55)
        durabilityBg.lineWidth = 1.0
        durabilityBg.zPosition = 21
        durabilityBg.isHidden = true
        addChild(durabilityBg)

        durabilityLabel.fontName = "HiraginoSans-W6"
        durabilityLabel.fontSize = 10
        durabilityLabel.fontColor = .white
        durabilityLabel.verticalAlignmentMode = .center
        durabilityLabel.horizontalAlignmentMode = .center
        durabilityBg.addChild(durabilityLabel)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func sync(with item: ItemEntity, definition: ItemDefinition?, position skPos: CGPoint) {
        self.position = skPos
        self.zPosition = CGFloat(200.0 + item.pos.y * 0.1)

        let path = definition?.imagefile
        let scaled = item.scaledSize
        if cachedImagePath != path || abs(cachedScaledSize - scaled) > 0.5 {
            cachedImagePath = path
            cachedScaledSize = scaled
            sprite.removeAction(forKey: "itemGifLoop")
            if let seq = textures.animatedTextures(for: path) {
                sprite.texture = seq.textures.first
                let anim = SKAction.animate(with: seq.textures, timePerFrame: seq.frameDuration, resize: false, restore: false)
                sprite.run(.repeatForever(anim), withKey: "itemGifLoop")
            } else {
                sprite.texture = textures.texture(for: path)
            }
            if let tex = sprite.texture, tex.size().width > 0, tex.size().height > 0 {
                let maxSide = max(tex.size().width, tex.size().height)
                let ratio = CGFloat(scaled) / maxSide
                sprite.size = CGSize(width: tex.size().width * ratio, height: tex.size().height * ratio)
            } else {
                sprite.size = CGSize(width: scaled, height: scaled)
            }
        }

        sprite.alpha = CGFloat(item.durabilityOpacity)

        let visibleText = item.textDisplayRemainingMs > 0 ? item.displayText : nil
        if cachedText != visibleText {
            cachedText = visibleText
            if let txt = visibleText, !txt.isEmpty {
                labelNode.text = txt
                let w = max(54.0, labelNode.frame.width + 16.0)
                let h = max(24.0, labelNode.frame.height + 10.0)
                labelBg.path = CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: 8, cornerHeight: 8, transform: nil)
                labelBg.isHidden = false
            } else {
                labelBg.isHidden = true
            }
        }
        labelBg.position = CGPoint(x: 0, y: scaled * 0.55 + 16.0)

        let showDurability: Int? = (item.maxDurability > 0 && definition?.isFood != true) ? item.durability : nil
        if cachedDurability != showDurability {
            cachedDurability = showDurability
            if let rem = showDurability {
                durabilityLabel.text = "残\(rem)"
                let w = max(28.0, durabilityLabel.frame.width + 10.0)
                let h = max(16.0, durabilityLabel.frame.height + 6.0)
                durabilityBg.path = CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: 6, cornerHeight: 6, transform: nil)
                durabilityBg.isHidden = false
            } else {
                durabilityBg.isHidden = true
            }
        }
        durabilityBg.position = CGPoint(x: scaled * 0.35, y: -scaled * 0.35)
    }
}
