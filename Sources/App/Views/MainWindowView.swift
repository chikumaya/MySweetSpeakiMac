import SwiftUI
import AppKit
import SpriteKit
import SpeakiCore

/// AppKit SKView + NSDraggingDestination ラッパー
/// SwiftUI の .dropDestination を使わず AppKit 側で受けることで、
/// マウスのドラッグ＆ドロップ配置と SKScene のマウス操作を完璧に両立する。
struct SpeakiRoomViewContainer: NSViewRepresentable {
    let scene: SpeakiRoomScene
    let onDropItem: (String, String, LogicalPoint) -> Void

    func makeNSView(context: Context) -> DroppableSKView {
        let view = DroppableSKView()
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 60
        view.allowsTransparency = false
        view.onDropPayload = { payload, skViewPoint in
            let parts = payload.split(separator: ":", maxSplits: 2).map(String.init)
            guard parts.count >= 2, parts[0] == "item" else { return }
            let itemId = parts[1]
            let itemType = parts.count >= 3 ? parts[2] : "item"
            let scenePt = scene.convertPoint(fromView: skViewPoint)
            let logical = scene.toLogicalPoint(scenePt)
            onDropItem(itemId, itemType, logical)
        }
        view.presentScene(scene)
        return view
    }

    func updateNSView(_ nsView: DroppableSKView, context: Context) {
        if nsView.scene !== scene {
            nsView.presentScene(scene)
        }
    }
}

final class DroppableSKView: SKView {
    var onDropPayload: ((String, CGPoint) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.string])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let payload = sender.draggingPasteboard.string(forType: .string),
              payload.hasPrefix("item:") else {
            return false
        }
        let localPt = convert(sender.draggingLocation, from: nil)
        onDropPayload?(payload, localPt)
        return true
    }
}

/// メインウィンドウレイアウト（左: ルーム 80% / 右: サイドバー 20%）
struct MainWindowView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        ZStack {
            if !vm.isGameStarted {
                TitleScreenView(vm: vm)
            } else {
                HStack(spacing: 0) {
                    roomPane
                    Divider()
                    SideMenuView(vm: vm)
                }
            }
        }
        .sheet(item: $vm.activeModal) { modal in
            ModalContainerSheet(modal: modal, vm: vm)
        }
    }

    private var roomPane: some View {
        ZStack {
            SpeakiRoomViewContainer(scene: vm.scene) { itemId, itemType, logicalPt in
                vm.placeItem(id: itemId, type: itemType, at: logicalPt)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // チャレンジモード幸福度ゲージ＆育つかぼちゃ（右上）
            if vm.gameMode != .relaxed {
                happinessHUD
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(14)
                    .allowsHitTesting(false)
            }

            // 選択配置中インジケーター（上中央）
            if let itemId = vm.selectedPlacementItemId {
                let displayName = vm.catalog.items[itemId]?.name.trimmingCharacters(in: .whitespaces) ?? (itemId == "RandomGift" ? "ランダムアイテム" : itemId)
                HStack(spacing: 8) {
                    Text("配置モード: \(displayName)（クリックで配置）")
                        .font(.caption.bold())
                    Button("解除") { vm.selectedPlacementItemId = nil }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial)
                .cornerRadius(10)
                .shadow(radius: 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 12)
            }

            // プレゼント受け取り UI
            if vm.isGiftUIVisible {
                VStack(spacing: 12) {
                    Text("何かを持ってきてくれたようだ！")
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.95))
                        .cornerRadius(12)
                        .shadow(radius: 6)

                    Button(action: { vm.acceptGift() }) {
                        Text("ｱﾘｶﾞﾄｳ!")
                            .font(.title3.bold())
                            .padding(.horizontal, 26)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .shadow(radius: 6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 42)
            }

            // 観察ウィンドウ（浮動オーバーレイ）
            if vm.isObservationWindowOpen {
                ObservationWindowView(vm: vm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(14)
            }

            // 統合バランス・設定調整パネル（右下）
            if vm.isPlaytestPanelOpen {
                PlaytestTuningPanelView(vm: vm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(14)
            }

            // ゲームクリアオーバーレイ
            if vm.isGameCleared && !vm.isGameClearOverlayDismissed {
                ZStack {
                    Color.black.opacity(0.45)
                    VStack(spacing: 16) {
                        Text("Game Clear!")
                            .font(.system(size: 42, weight: .black, design: .rounded))
                            .foregroundColor(.yellow)
                        Text("スピキたちの幸福がいっぱいになりました！")
                            .font(.title3.bold())
                            .foregroundColor(.white)
                        Button("飼育を続ける") {
                            vm.isGameClearOverlayDismissed = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.large)
                    }
                    .padding(32)
                    .background(.ultraThinMaterial)
                    .cornerRadius(20)
                }
            }
        }
    }

    private var happinessHUD: some View {
        let ratio = min(1.0, max(0.0, vm.happiness / max(1.0, vm.maxHappiness)))
        let pumpkinSize = 36.0 + ratio * 74.0
        return VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 8) {
                if let sun = vm.textures.nsImage(for: "icon_sun.png") {
                    Image(nsImage: sun)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                }
                ProgressView(value: ratio)
                    .tint(.yellow)
                    .frame(width: 140)
                Text("\(Int((ratio * 100).rounded()))%")
                    .font(.caption.monospacedDigit().bold())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial)
            .cornerRadius(10)

            if let pumpkin = vm.textures.nsImage(for: "item_pumpkin.png") {
                Image(nsImage: pumpkin)
                    .resizable()
                    .scaledToFit()
                    .frame(width: pumpkinSize, height: pumpkinSize)
                    .shadow(radius: 4)
            }
        }
    }
}
