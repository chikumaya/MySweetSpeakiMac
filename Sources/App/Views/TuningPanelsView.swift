import SwiftUI
import SpeakiCore

/// 統合バランス・設定調整パネル（非モーダル浮動）
/// 音量・サイズ・重なり制限・スピキ行動・アイテム／餌・NPC・死の重みを種類ごとにライブ調整できる。
private enum PlaytestTuningTab: String, CaseIterable {
    case displayAudio = "表示・音量"
    case speaki = "スピキ行動"
    case items = "アイテム・餌"
    case npc = "NPC"
    case death = "死・お別れ"
}

struct PlaytestTuningPanelView: View {
    @ObservedObject var vm: GameViewModel
    @State private var selectedTab: PlaytestTuningTab = .displayAudio
    @State private var copiedFeedback: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("バランス・設定調整")
                    .font(.headline)
                Spacer()
                Button(copiedFeedback ? "コピー済" : "JSONコピー") {
                    vm.copyPlaytestConfigToClipboard()
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        copiedFeedback = false
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(action: { vm.isPlaytestPanelOpen = false }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Text("プリセット:")
                    .font(.caption2.bold())
                    .foregroundColor(.secondary)
                ForEach(PlaytestPreset.allCases, id: \.rawValue) { preset in
                    let preview = preset.applied(to: vm.playtestConfig)
                    let isSelected = preview == vm.playtestConfig
                    Button(preset.label) {
                        vm.applyPlaytestPreset(preset)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isSelected ? .purple : .gray.opacity(0.35))
                    .foregroundColor(isSelected ? .white : .primary)
                    .controlSize(.small)
                }
                Spacer()
            }

            HStack(spacing: 4) {
                ForEach(PlaytestTuningTab.allCases, id: \.rawValue) { tab in
                    let isSelected = (selectedTab == tab)
                    Button(action: { selectedTab = tab }) {
                        Text(tab.rawValue)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .padding(.horizontal, 4)
                            .background(isSelected ? Color.purple : Color.clear)
                            .foregroundColor(isSelected ? .white : .primary)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.black.opacity(0.06))
            .cornerRadius(8)

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 10) {
                    switch selectedTab {
                    case .displayAudio:
                        displayAudioSection
                    case .speaki:
                        speakiSection
                    case .items:
                        itemsSection
                    case .npc:
                        npcSection
                    case .death:
                        deathSection
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 4)
                .padding(.trailing, 14)
                .padding(.vertical, 4)
            }
            .frame(minHeight: 240, maxHeight: 380)
        }
        .padding(14)
        .frame(width: 430)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 12, x: 0, y: 4)
    }

    // MARK: - 表示・音量
    private var displayAudioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("音量")

                HStack(spacing: 8) {
                    Button(action: { vm.toggleBGMMute() }) {
                        Image(systemName: vm.isBGMMuted ? "speaker.slash.fill" : "music.note")
                            .font(.caption)
                            .frame(width: 18)
                    }
                    .buttonStyle(.plain)
                    Text("BGM")
                        .font(.caption)
                        .frame(width: 42, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { vm.bgmVolume * 100.0 },
                            set: { vm.setBGMVolume($0 / 100.0) }
                        ),
                        in: 0...100,
                        step: 1
                    )
                    .controlSize(.small)
                    Text("\(Int((vm.bgmVolume * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .bold()
                        .frame(width: 38, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    Button(action: { vm.toggleVoiceMute() }) {
                        Image(systemName: vm.isVoiceMuted ? "speaker.slash.fill" : "waveform")
                            .font(.caption)
                            .frame(width: 18)
                    }
                    .buttonStyle(.plain)
                    Text("キャラ")
                        .font(.caption)
                        .frame(width: 42, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { vm.voiceVolume * 100.0 },
                            set: { vm.setVoiceVolume($0 / 100.0) }
                        ),
                        in: 0...100,
                        step: 1
                    )
                    .controlSize(.small)
                    Text("\(Int((vm.voiceVolume * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .bold()
                        .frame(width: 38, alignment: .trailing)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("一括サイズ")

                sliderRow(
                    title: "スピキ一括",
                    valueText: "\(Int((vm.globalCharScale * 100).rounded()))%",
                    value: Binding(
                        get: { vm.globalCharScale * 100.0 },
                        set: { vm.setSpeakiScale($0 / 100.0) }
                    ),
                    range: 100...400,
                    step: 5
                )

                sliderRow(
                    title: "NPC・アイテム一括",
                    valueText: "\(Int((vm.globalNPCItemScale * 100).rounded()))%",
                    value: Binding(
                        get: { vm.globalNPCItemScale * 100.0 },
                        set: { vm.setNPCAndItemScale($0 / 100.0) }
                    ),
                    range: 100...400,
                    step: 5
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    sectionHeader("重なり制限")
                    Spacer()
                    Button("標準へ") {
                        vm.applyOverlapPreset(.default)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                HStack(spacing: 6) {
                    ForEach(OverlapPreset.allCases, id: \.rawValue) { preset in
                        let isSelected = abs(vm.overlapSettings.minDistanceRatio - preset.settings.minDistanceRatio) < 0.01 &&
                            abs(vm.overlapSettings.pushStrength - preset.settings.pushStrength) < 0.01
                        Button(preset.label) {
                            vm.applyOverlapPreset(preset)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isSelected ? .blue : .gray.opacity(0.35))
                        .foregroundColor(isSelected ? .white : .primary)
                        .controlSize(.mini)
                    }
                }

                sliderRow(
                    title: "最小距離比率",
                    valueText: "\(Int((vm.overlapSettings.minDistanceRatio * 100).rounded()))%",
                    value: Binding(
                        get: { vm.overlapSettings.minDistanceRatio * 100.0 },
                        set: { val in
                            var next = vm.overlapSettings
                            next.minDistanceRatio = val / 100.0
                            vm.setOverlapSettings(next)
                        }
                    ),
                    range: 0...100,
                    step: 1
                )

                sliderRow(
                    title: "押し出しの強さ",
                    valueText: "\(Int((vm.overlapSettings.pushStrength * 100).rounded()))%",
                    value: Binding(
                        get: { vm.overlapSettings.pushStrength * 100.0 },
                        set: { val in
                            var next = vm.overlapSettings
                            next.pushStrength = val / 100.0
                            vm.setOverlapSettings(next)
                        }
                    ),
                    range: 5...100,
                    step: 1
                )

                sliderRow(
                    title: "上下の余裕比率",
                    valueText: "\(Int((vm.overlapSettings.verticalRatio * 100).rounded()))%",
                    value: Binding(
                        get: { vm.overlapSettings.verticalRatio * 100.0 },
                        set: { val in
                            var next = vm.overlapSettings
                            next.verticalRatio = val / 100.0
                            vm.setOverlapSettings(next)
                        }
                    ),
                    range: 30...100,
                    step: 1
                )
            }
        }
    }

    // MARK: - スピキ行動
    private var speakiSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    sectionHeader("おしゃべり")
                    Spacer()
                    Button("標準へ") {
                        vm.applyChatFreqPreset(.default)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                HStack(spacing: 5) {
                    ForEach(ChatFreqPreset.allCases, id: \.rawValue) { preset in
                        let isSelected = abs(vm.chatFrequency - preset.multiplier) < 0.05
                        Button(preset.label) {
                            vm.applyChatFreqPreset(preset)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isSelected ? .pink : .gray.opacity(0.35))
                        .foregroundColor(isSelected ? .white : .primary)
                        .controlSize(.mini)
                    }
                }

                sliderRow(
                    title: "おしゃべり発生頻度",
                    valueText: "\(Int((vm.chatFrequency * 100).rounded()))%",
                    value: Binding(
                        get: { vm.chatFrequency * 100.0 },
                        set: { vm.setChatFrequency($0 / 100.0) }
                    ),
                    range: 0...500,
                    step: 10
                )

                sliderRow(
                    title: "おしゃべり機嫌上昇",
                    valueText: "+\(vm.chatGain)/秒",
                    value: Binding(
                        get: { Double(vm.chatGain) },
                        set: { vm.setChatGain(Int($0.rounded())) }
                    ),
                    range: Double(GameConstants.chatGainMin)...Double(GameConstants.chatGainMax),
                    step: 1
                )

                Text("※ おしゃべり中断は「叩く」または「仲間の死」で発生。好感度は 機嫌 × ランダム秒 で上昇します。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("自律行動・ゆらぎ")

                sliderRow(
                    title: "待機時間 (最小)",
                    valueText: String(format: "%.1f秒", vm.playtestConfig.idleWaitMinSec),
                    value: Binding(
                        get: { vm.playtestConfig.idleWaitMinSec },
                        set: { val in
                            var next = vm.playtestConfig
                            next.idleWaitMinSec = val
                            if next.idleWaitMaxSec < val { next.idleWaitMaxSec = val }
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0.5...8.0,
                    step: 0.5
                )

                sliderRow(
                    title: "待機時間 (最大)",
                    valueText: String(format: "%.1f秒", vm.playtestConfig.idleWaitMaxSec),
                    value: Binding(
                        get: { vm.playtestConfig.idleWaitMaxSec },
                        set: { val in
                            var next = vm.playtestConfig
                            next.idleWaitMaxSec = max(next.idleWaitMinSec, val)
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 1.0...15.0,
                    step: 0.5
                )

                sliderRow(
                    title: "直近リアクション重複回避数",
                    valueText: vm.playtestConfig.antiRepeatMemory == 0 ? "オフ" : "直近\(vm.playtestConfig.antiRepeatMemory)件回避",
                    value: Binding(
                        get: { Double(vm.playtestConfig.antiRepeatMemory) },
                        set: { val in
                            var next = vm.playtestConfig
                            next.antiRepeatMemory = Int(val.rounded())
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...5,
                    step: 1
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("ステータス減衰")

                Toggle("解放状況に関わらず緩和Lvを自由調整", isOn: Binding(
                    get: { vm.playtestConfig.allowUnrestrictedLevelTuning },
                    set: { val in
                        var next = vm.playtestConfig
                        next.allowUnrestrictedLevelTuning = val
                        vm.setPlaytestConfig(next)
                    }
                ))
                .font(.caption)

                mitigationLevelRow(
                    id: "hungerDecay",
                    title: "空腹度減少の緩和",
                    unlockedLv: vm.unlockedLevel(for: "hungerDecay"),
                    activeLv: vm.effectiveHungerDecayLv,
                    maxLv: vm.maxTunableLevel(for: "hungerDecay")
                )

                mitigationLevelRow(
                    id: "affectionDecay",
                    title: "好感度・機嫌減少の緩和",
                    unlockedLv: vm.unlockedLevel(for: "affectionDecay"),
                    activeLv: vm.effectiveAffectionDecayLv,
                    maxLv: vm.maxTunableLevel(for: "affectionDecay")
                )
                let mitigatedRate = GameConstants.defaultBaselineMood * (2.0 / (2.0 + Double(max(0, vm.effectiveAffectionDecayLv))))
                Text(String(format: "既定機嫌: %.2f/秒 → %.2f/秒（空腹度30未満で -1.0/秒 追加）",
                            GameConstants.defaultBaselineMood,
                            mitigatedRate))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - アイテム・餌
    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("反応範囲・興味")

                sliderRow(
                    title: "餌に反応する範囲",
                    valueText: "\(Int(vm.playtestConfig.foodReactionRadius.rounded()))px",
                    value: Binding(
                        get: { vm.playtestConfig.foodReactionRadius },
                        set: { val in
                            var next = vm.playtestConfig
                            next.foodReactionRadius = val
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 100...2000,
                    step: 50
                )

                sliderRow(
                    title: "アイテム反応距離倍率（餌以外）",
                    valueText: "\(Int((vm.playtestConfig.itemReactionRangeScale * 100).rounded()))%",
                    value: Binding(
                        get: { vm.playtestConfig.itemReactionRangeScale * 100.0 },
                        set: { val in
                            var next = vm.playtestConfig
                            next.itemReactionRangeScale = val / 100.0
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 40...200,
                    step: 10
                )

                sliderRow(
                    title: "散歩中のアイテム興味確率",
                    valueText: "\(Int((vm.playtestConfig.wanderingItemInterestChance * 100).rounded()))%",
                    value: Binding(
                        get: { vm.playtestConfig.wanderingItemInterestChance * 100.0 },
                        set: { val in
                            var next = vm.playtestConfig
                            next.wanderingItemInterestChance = val / 100.0
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...80,
                    step: 5
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("飽き（単調化防止）")

                sliderRow(
                    title: "同じアイテムへの飽き時間",
                    valueText: vm.playtestConfig.itemBoredomCooldownSec <= 0 ? "オフ" : "\(Int(vm.playtestConfig.itemBoredomCooldownSec.rounded()))秒",
                    value: Binding(
                        get: { vm.playtestConfig.itemBoredomCooldownSec },
                        set: { val in
                            var next = vm.playtestConfig
                            next.itemBoredomCooldownSec = val
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...120,
                    step: 5
                )

                sliderRow(
                    title: "飽き中の興味減衰率",
                    valueText: "\(Int((vm.playtestConfig.itemBoredomPenalty * 100).rounded()))%",
                    value: Binding(
                        get: { vm.playtestConfig.itemBoredomPenalty * 100.0 },
                        set: { val in
                            var next = vm.playtestConfig
                            next.itemBoredomPenalty = val / 100.0
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...100,
                    step: 5
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("消費・リロード")

                sliderRow(
                    title: "永続アイテムの使用回数上限",
                    valueText: vm.playtestConfig.permanentItemMaxUses == 0 ? "無制限" : "\(vm.playtestConfig.permanentItemMaxUses)回",
                    value: Binding(
                        get: { Double(vm.playtestConfig.permanentItemMaxUses) },
                        set: { val in
                            var next = vm.playtestConfig
                            next.permanentItemMaxUses = Int(val.rounded())
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...30,
                    step: 1
                )

                mitigationLevelRow(
                    id: "cooldownReduction",
                    title: "アイテムリロード時間短縮",
                    unlockedLv: vm.unlockedLevel(for: "cooldownReduction"),
                    activeLv: vm.effectiveReloadReductionLv,
                    maxLv: vm.maxTunableLevel(for: "cooldownReduction")
                )
            }
        }
    }

    // MARK: - NPC
    private var npcSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("ポーシャー給餌")

                sliderRow(
                    title: "ポーシャー給餌トリガー空腹度",
                    valueText: "\(Int(vm.playtestConfig.feederHungerThreshold.rounded()))%以下",
                    value: Binding(
                        get: { vm.playtestConfig.feederHungerThreshold },
                        set: { val in
                            var next = vm.playtestConfig
                            next.feederHungerThreshold = val
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 5...80,
                    step: 5
                )

                sliderRow(
                    title: "ポーシャーの給餌回数上限",
                    valueText: vm.playtestConfig.feederMaxActions == 0 ? "常駐" : "\(vm.playtestConfig.feederMaxActions)回",
                    value: Binding(
                        get: { Double(vm.playtestConfig.feederMaxActions) },
                        set: { val in
                            var next = vm.playtestConfig
                            next.feederMaxActions = Int(val.rounded())
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...20,
                    step: 1
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("ともだちNPC・帰宅復帰")

                sliderRow(
                    title: "ともだちNPCの行動回数上限",
                    valueText: vm.playtestConfig.helperNPCMaxActions == 0 ? "常駐" : "\(vm.playtestConfig.helperNPCMaxActions)回",
                    value: Binding(
                        get: { Double(vm.playtestConfig.helperNPCMaxActions) },
                        set: { val in
                            var next = vm.playtestConfig
                            next.helperNPCMaxActions = Int(val.rounded())
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...20,
                    step: 1
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text("NPC帰宅後の再登場ルール")
                        .font(.caption)
                    Picker("", selection: Binding(
                        get: { vm.playtestConfig.npcReturnPolicy },
                        set: { val in
                            var next = vm.playtestConfig
                            next.npcReturnPolicy = val
                            vm.setPlaytestConfig(next)
                        }
                    )) {
                        ForEach(NPCReturnPolicy.allCases, id: \.rawValue) { policy in
                            Text(policy.label).tag(policy)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if vm.playtestConfig.npcReturnPolicy == .autoCooldown {
                    sliderRow(
                        title: "自動復帰クールダウン",
                        valueText: "\(Int(vm.playtestConfig.npcReturnCooldownSec.rounded()))秒",
                        value: Binding(
                            get: { vm.playtestConfig.npcReturnCooldownSec },
                            set: { val in
                                var next = vm.playtestConfig
                                next.npcReturnCooldownSec = val
                                vm.setPlaytestConfig(next)
                            }
                        ),
                        range: 5...180,
                        step: 5
                    )
                } else if vm.playtestConfig.npcReturnPolicy == .plasticResummon {
                    sliderRow(
                        title: "再呼出時のプラスチック消費",
                        valueText: "\(vm.playtestConfig.npcResummonPlasticCost)個",
                        value: Binding(
                            get: { Double(vm.playtestConfig.npcResummonPlasticCost) },
                            set: { val in
                                var next = vm.playtestConfig
                                next.npcResummonPlasticCost = Int(val.rounded())
                                vm.setPlaytestConfig(next)
                            }
                        ),
                        range: 1...5,
                        step: 1
                    )
                }
            }

            if !vm.npcCharacters.isEmpty || !vm.npcReturnCooldownSeconds.isEmpty || !vm.npcNeedsPlasticResummon.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    sectionHeader("NPC稼働・復帰状況")
                    ForEach(vm.npcCharacters) { npc in
                        HStack {
                            Text(npc.name).font(.caption2)
                            Spacer()
                            Text(npc.maxActions > 0 ? "残 \(max(0, npc.maxActions - npc.completedActions))/\(npc.maxActions)" : "常駐")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                    }
                    ForEach(vm.npcReturnCooldownSeconds.keys.sorted(), id: \.self) { key in
                        if let sec = vm.npcReturnCooldownSeconds[key] {
                            Text("・\(key): 自動復帰まで \(sec)秒")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
                    ForEach(vm.npcNeedsPlasticResummon.sorted(), id: \.self) { key in
                        Text("・\(key): ショップから再呼出待ち")
                            .font(.caption2)
                            .foregroundColor(.purple)
                    }
                }
            }
        }
    }

    // MARK: - 死・お別れ
    private var deathSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("仲間の死・悲嘆ショック")

                Toggle("仲間の死による悲嘆ショック", isOn: Binding(
                    get: { vm.playtestConfig.griefShockEnabled },
                    set: { val in
                        var next = vm.playtestConfig
                        next.griefShockEnabled = val
                        vm.setPlaytestConfig(next)
                    }
                ))
                .font(.caption.bold())

                sliderRow(
                    title: "悲嘆ショックの届く範囲",
                    valueText: "\(Int(vm.playtestConfig.griefShockRadius.rounded()))px",
                    value: Binding(
                        get: { vm.playtestConfig.griefShockRadius },
                        set: { val in
                            var next = vm.playtestConfig
                            next.griefShockRadius = val
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 100...2000,
                    step: 50
                )
                .disabled(!vm.playtestConfig.griefShockEnabled)

                sliderRow(
                    title: "悲しみ状態の持続時間 (m秒)",
                    valueText: "\(Int(vm.playtestConfig.griefSadDurationSec.rounded()))秒",
                    value: Binding(
                        get: { vm.playtestConfig.griefSadDurationSec },
                        set: { val in
                            var next = vm.playtestConfig
                            next.griefSadDurationSec = val
                            vm.setPlaytestConfig(next)
                        }
                    ),
                    range: 0...60,
                    step: 5
                )
                .disabled(!vm.playtestConfig.griefShockEnabled)

                Text(String(format: "効果: 機嫌 %.1f/秒 × %.0f秒（好感度 %.1f、下限 -40）\nDEATHウィンプルは同じ時間で赤ちゃんスピキへ変化し、右クリックで消すと悲しみ状態が解除されます。",
                            GameConstants.allyDeathMoodRate,
                            vm.playtestConfig.griefSadDurationSec,
                            GameConstants.allyDeathMoodRate * vm.playtestConfig.griefSadDurationSec))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.indigo.opacity(0.08))
                    .cornerRadius(6)

                HStack {
                    Text("累計お別れ数:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(vm.totalDeathCount)人")
                        .font(.caption.monospacedDigit().bold())
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.06))
                .cornerRadius(6)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.bold())
            .foregroundColor(.secondary)
    }

    private func mitigationLevelRow(id: String, title: String, unlockedLv: Int, activeLv: Int, maxLv: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text("適用 Lv.\(activeLv) / 解放 Lv.\(unlockedLv)")
                    .font(.caption2.monospacedDigit().bold())
                    .foregroundColor(activeLv != unlockedLv ? .purple : .primary)
            }
            if maxLv > 0 {
                Slider(
                    value: Binding(
                        get: { Double(activeLv) },
                        set: { val in
                            vm.setActiveMitigationLevel(id: id, level: Int(val.rounded()))
                        }
                    ),
                    in: 0...Double(maxLv),
                    step: 1
                )
                .controlSize(.small)
            } else {
                Text("未解放（自由調整オフ）")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(valueText).font(.caption.monospacedDigit()).bold()
            }
            Slider(value: value, in: range, step: step)
                .controlSize(.small)
        }
    }
}
