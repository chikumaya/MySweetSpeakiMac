import SwiftUI
import SpeakiCore

struct SideMenuView: View {
    @ObservedObject var vm: GameViewModel

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            tabBarSection
            Divider()
            tabContentSection
            Divider()
            footerSection
        }
        .frame(minWidth: 268, idealWidth: 280, maxWidth: 310)
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - ヘッダー
    private var headerSection: some View {
        HStack(spacing: 8) {
            Button(action: { vm.activeModal = .unlock }) {
                HStack(spacing: 6) {
                    if let img = vm.textures.nsImage(for: "icon_unlock.png") {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                    } else {
                        Image(systemName: "lock.open.fill")
                    }
                    Text("機能解放")
                        .font(.system(size: 13, weight: .bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)

            Button(action: { vm.activeModal = .tutorial }) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.bordered)
            .help("あそびかた / チュートリアル")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(red: 0.99, green: 0.94, blue: 0.84))
    }

    // MARK: - タブ切替
    private var tabBarSection: some View {
        HStack(spacing: 0) {
            ForEach(SidebarTab.allCases, id: \.rawValue) { tab in
                Button(action: { vm.activeSidebarTab = tab }) {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: vm.activeSidebarTab == tab ? .bold : .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(vm.activeSidebarTab == tab ? Color(red: 1.0, green: 0.91, blue: 0.72) : Color.clear)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - タブ本体
    @ViewBuilder
    private var tabContentSection: some View {
        if vm.activeSidebarTab == .items {
            itemsTabView
        } else {
            speakisTabView
        }
    }

    private var itemsTabView: some View {
        VStack(spacing: 0) {
            // 所持プラスチック表示
            HStack(spacing: 6) {
                if let img = vm.textures.nsImage(for: "icon_prastic.png") {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                }
                Text("プラスチック:")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("\(vm.plastics)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(.orange)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.08))

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    // ランダムアイテムボタン
                    randomGiftTile

                    // 通常・解放済みアイテム
                    ForEach(vm.sortedMenuItems, id: \.id) { entry in
                        itemGridTile(
                            id: entry.id,
                            name: entry.def.name.trimmingCharacters(in: .whitespaces),
                            imagePath: entry.def.imagefile,
                            itemType: entry.def.type ?? "item",
                            cooldownSec: vm.itemCooldownSeconds[entry.id] ?? 0
                        )
                    }
                }
                .padding(10)
            }

            Text("ドラッグ＆ドロップ、またはクリック後に部屋をクリックで配置")
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
        }
    }

    private var randomGiftTile: some View {
        let isSelected = vm.selectedPlacementItemId == "RandomGift"
        let disabled = vm.plastics <= 0
        return Button(action: {
            if !disabled {
                vm.toggleSelectPlacementItem(id: "RandomGift", type: "item")
            }
        }) {
            VStack(spacing: 4) {
                ZStack {
                    if let img = vm.textures.nsImage(for: "gift.png") {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 38, height: 38)
                    }
                }
                Text("ランダム (1)")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(isSelected ? Color.orange.opacity(0.25) : Color.secondary.opacity(0.08))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.orange : Color.clear, lineWidth: 2)
            )
            .opacity(disabled ? 0.45 : 1.0)
        }
        .buttonStyle(.plain)
        .onDrag {
            guard !disabled else { return NSItemProvider() }
            return NSItemProvider(object: "item:RandomGift:item" as NSString)
        }
    }

    private func itemGridTile(id: String, name: String, imagePath: String?, itemType: String, cooldownSec: Int) -> some View {
        let isSelected = vm.selectedPlacementItemId == id
        return Button(action: {
            vm.toggleSelectPlacementItem(id: id, type: itemType)
        }) {
            VStack(spacing: 4) {
                ZStack {
                    if let img = vm.textures.nsImage(for: imagePath) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 38, height: 38)
                    } else {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.gray.opacity(0.2))
                            .frame(width: 38, height: 38)
                    }
                    if cooldownSec > 0 {
                        Text("\(cooldownSec)s")
                            .font(.system(size: 12, weight: .heavy, design: .monospaced))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.68))
                            .cornerRadius(6)
                    }
                }
                Text(name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(isSelected ? Color.orange.opacity(0.25) : Color.secondary.opacity(0.08))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.orange : Color.clear, lineWidth: 2)
            )
            .opacity(cooldownSec > 0 ? 0.55 : 1.0)
        }
        .buttonStyle(.plain)
        .onDrag {
            guard cooldownSec <= 0 else { return NSItemProvider() }
            return NSItemProvider(object: "item:\(id):\(itemType)" as NSString)
        }
    }

    // MARK: - スピキたち一覧タブ
    private var speakisTabView: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: { vm.isObservationWindowOpen.toggle() }) {
                    Label(
                        vm.isObservationWindowOpen ? "観察ウィンドウを閉じる" : "観察ウィンドウを開く",
                        systemImage: "text.bubble.fill"
                    )
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(vm.playableCharacters) { row in
                        SpeakiRowCard(row: row, vm: vm)
                    }

                    if !vm.npcCharacters.isEmpty {
                        Divider().padding(.vertical, 4)
                        Text("滞在中のなかまたち")
                            .font(.caption.bold())
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(vm.npcCharacters) { npc in
                            NPCRowCard(npc: npc, vm: vm)
                        }
                    }
                }
                .padding(10)
            }
        }
    }

    // MARK: - フッター（サイズ・重なり・おしゃべり・音量はバランス調整パネルへ集約）
    private var footerSection: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button(action: { vm.togglePlaytestPanel() }) {
                    Label("バランス・設定調整", systemImage: "slider.horizontal.3")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(vm.isPlaytestPanelOpen ? .purple : .accentColor)
                .controlSize(.small)

                Button(action: { vm.saveNow() }) {
                    HStack(spacing: 3) {
                        Image(systemName: "externaldrive.fill")
                        Text(vm.lastSavedAt.map { Self.timeFormatter.string(from: $0) } ?? "保存")
                            .lineLimit(1)
                    }
                    .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("手動保存")
            }

            HStack(spacing: 8) {
                Button("データ初期化") {
                    vm.activeModal = .confirmReset
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)

                Spacer()

                Button("開発メモ・引用") {
                    vm.activeModal = .memoCredits
                }
                .buttonStyle(.link)
                .font(.caption2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(NSColor.controlBackgroundColor))
    }
}

private struct SpeakiRowCard: View {
    let row: SpeakiRowSnapshot
    @ObservedObject var vm: GameViewModel
    @State private var isEditingName = false
    @State private var draftName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button(action: { vm.toggleHighlight(id: row.id) }) {
                    Text(row.isHighlighted ? "★" : "☆")
                        .font(.system(size: 15))
                        .foregroundColor(row.isHighlighted ? .orange : .secondary)
                }
                .buttonStyle(.plain)

                if isEditingName {
                    TextField("名前", text: $draftName, onCommit: {
                        vm.renameCharacter(id: row.id, newName: draftName)
                        isEditingName = false
                    })
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                } else {
                    Text(row.name)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                        .onTapGesture {
                            draftName = row.name
                            isEditingName = true
                        }
                }

                Spacer()

                if row.isFearful {
                    Text("怯え")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.purple.opacity(0.2))
                        .foregroundColor(.purple)
                        .cornerRadius(4)
                }
                Text(row.stateLabel)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(row.isInChat ? Color.pink.opacity(0.18) : Color.secondary.opacity(0.12))
                    .cornerRadius(4)
            }

            // 好感度 (-50..50) & 機嫌 (-5.0..+5.0/s) & 空腹 (0..100)
            HStack(spacing: 6) {
                statMiniBar(title: "好感", value: row.friendship + 50.0, maxVal: 100.0, label: String(format: "%.0f", row.friendship), tint: row.friendship >= 0 ? .pink : .purple)
                statMiniBar(
                    title: "機嫌",
                    value: min(10.0, max(0.0, row.mood + 5.0)),
                    maxVal: 10.0,
                    label: String(format: "%+.1f", row.mood),
                    tint: row.mood > GameConstants.moodHappyThreshold ? .orange : (row.mood < GameConstants.moodSadThreshold ? .indigo : .teal)
                )
                if row.kind != .baby {
                    statMiniBar(title: "満腹", value: row.hunger, maxVal: 100.0, label: String(format: "%.0f", row.hunger), tint: row.hunger > 30 ? .green : .red)
                }
            }

            HStack(spacing: 6) {
                Text("大きさ")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Slider(
                    value: Binding(
                        get: { row.sizeScale * 100.0 },
                        set: { vm.setCharacterScale(id: row.id, scale: $0 / 100.0) }
                    ),
                    in: 100...400,
                    step: 5
                )
                .controlSize(.mini)
                Text("\(Int((row.sizeScale * 100).rounded()))%")
                    .font(.caption2.monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
            }
        }
        .padding(8)
        .background(row.isHighlighted ? Color.orange.opacity(0.12) : Color.secondary.opacity(0.07))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(row.isHighlighted ? Color.orange : Color.clear, lineWidth: 1.5)
        )
    }

    private func statMiniBar(title: String, value: Double, maxVal: Double, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                Text(title).font(.system(size: 10)).foregroundColor(.secondary)
                Spacer()
                Text(label).font(.system(size: 10, design: .monospaced))
            }
            ProgressView(value: min(maxVal, max(0, value)), total: maxVal)
                .tint(tint)
                .controlSize(.mini)
        }
    }
}

private struct NPCRowCard: View {
    let npc: NPCRowSnapshot
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(npc.name).font(.caption.bold())
                Spacer()
                if npc.maxActions > 0 {
                    Text("残 \(max(0, npc.maxActions - npc.completedActions))/\(npc.maxActions)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.16))
                        .foregroundColor(.orange)
                        .cornerRadius(4)
                }
                Text(npc.stateLabel).font(.caption2).foregroundColor(.secondary)
            }
            HStack(spacing: 6) {
                Text("大きさ").font(.caption2).foregroundColor(.secondary)
                Slider(
                    value: Binding(
                        get: { npc.sizeScale * 100.0 },
                        set: { vm.setCharacterScale(id: npc.id, scale: $0 / 100.0) }
                    ),
                    in: 100...400,
                    step: 5
                )
                .controlSize(.mini)
                Text("\(Int((npc.sizeScale * 100).rounded()))%")
                    .font(.caption2.monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
            }
        }
        .padding(7)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(7)
    }
}
