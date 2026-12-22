import SwiftUI
import AppKit
import SpeakiCore

// MARK: - タイトル画面
struct TitleScreenView: View {
    @ObservedObject var vm: GameViewModel

    private static let savedDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .short
        df.timeStyle = .short
        return df
    }()

    var body: some View {
        ZStack {
            // 空色背景 + トリッカルロゴ背景
            Color(red: 0.53, green: 0.81, blue: 0.92)
                .ignoresSafeArea()

            if let logo = vm.textures.nsImage(for: "backgrounds/trickal_logo.jpg") {
                Image(nsImage: logo)
                    .resizable()
                    .scaledToFill()
                    .opacity(0.28)
                    .blur(radius: 3)
                    .ignoresSafeArea()
            }

            // 背景を横切るスピキの装飾
            TitleFloatingSpritesView(textures: vm.textures)

            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text("My Sweet Speaki")
                        .font(.system(size: 46, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 3)

                    Text("〜 もう一つの平日農場 〜（ネイティブ macOS 版）")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.95))
                        .shadow(color: .black.opacity(0.2), radius: 3)
                }

                VStack(spacing: 12) {
                    if let summary = vm.saveSummary {
                        Button(action: { vm.resumeSavedGame() }) {
                            VStack(spacing: 3) {
                                Text("つづきから再開")
                                    .font(.title3.bold())
                                Text("\(summary.modeTitle) / スピキ \(summary.speakiCount)人 / プラ \(summary.plastics) / 幸福度 \(summary.happinessPct)% (\(Self.savedDateFormatter.string(from: summary.savedAt)))")
                                    .font(.caption)
                                    .opacity(0.92)
                            }
                            .frame(width: 390, height: 56)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                    }

                    Button(action: { vm.startNewGame(mode: .relaxed) }) {
                        Text("のんびり育成モード")
                            .font(.title3.bold())
                            .frame(width: 390, height: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                    Button(action: { vm.startNewGame(mode: .challenge) }) {
                        Text("チャレンジモード")
                            .font(.title3.bold())
                            .frame(width: 390, height: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)

                    HStack(spacing: 10) {
                        Button("モード説明") {
                            vm.activeModal = .modeGuide
                        }
                        .buttonStyle(.bordered)

                        Button("もちもちほっぺ防衛戦モード") {
                            vm.activeModal = .defenseInfo
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 2)
                }
                .padding(24)
                .background(.ultraThinMaterial)
                .cornerRadius(20)
                .shadow(color: .black.opacity(0.18), radius: 14)

                Text("本作品は「トリッカル・もちもちほっペ大作戦」の非公式ファン二次創作です。")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.25))
                    .cornerRadius(8)
            }
            .padding(32)
        }
    }
}

private struct TitleFloatingSpritesView: View {
    let textures: AssetTextureStore
    @State private var offsetPhase: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let s1 = textures.nsImage(for: "images/speaki_happy_idle.png") ?? textures.nsImage(for: "speaki_happy_idle.png") {
                    Image(nsImage: s1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 110, height: 110)
                        .position(x: geo.size.width * 0.14, y: geo.size.height * 0.78 + sin(offsetPhase) * 14)
                        .opacity(0.85)
                }
                if let s2 = textures.nsImage(for: "images/speaki_happy_idle2.png") ?? textures.nsImage(for: "speaki_happy_idle2.png") {
                    Image(nsImage: s2)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 110, height: 110)
                        .scaleEffect(x: -1, y: 1)
                        .position(x: geo.size.width * 0.86, y: geo.size.height * 0.76 + cos(offsetPhase) * 14)
                        .opacity(0.85)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 観察メッセージ浮動ウィンドウ
struct ObservationWindowView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "eye.fill")
                    .foregroundColor(.orange)
                Text(vm.highlightedCharName.map { "観察中: \($0)" } ?? "スピキに ★ を付けて観察")
                    .font(.caption.bold())
                    .lineLimit(1)
                Spacer()
                Button(action: { vm.toggleAutoRotateObservation() }) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(vm.autoRotateObservationTarget ? "\(vm.observationNextSwitchSec)s" : "固定")
                            .monospacedDigit()
                    }
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((vm.autoRotateObservationTarget ? Color.orange : Color.secondary).opacity(0.18))
                    .foregroundColor(vm.autoRotateObservationTarget ? .orange : .secondary)
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("1分ごとに観察対象をランダム切替")

                Button(action: { vm.setObservationWindowOpen(false) }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider()

            if vm.recentMessages.isEmpty {
                Text(vm.highlightedCharName == nil ? "サイドバー「ｽﾋﾟｷたち」タブの ☆ を押すと様子が見れます。" : "（観察メッセージを待っています...）")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(vm.recentMessages.enumerated()), id: \.offset) { idx, msg in
                    Text(msg)
                        .font(.caption)
                        .opacity(idx == vm.recentMessages.count - 1 ? 1.0 : 0.72)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .frame(width: 300)
        .background(.regularMaterial)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.orange.opacity(0.4), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 8)
    }
}

// MARK: - 各種モーダル群
struct ModalContainerSheet: View {
    let modal: ActiveModal
    @ObservedObject var vm: GameViewModel

    var body: some View {
        switch modal {
        case .unlock:
            UnlockModalView(vm: vm)
        case .tutorial:
            TutorialModalView(vm: vm)
        case .modeGuide:
            ModeGuideModalView(vm: vm)
        case .defenseInfo:
            DefenseInfoModalView(vm: vm)
        case .memoCredits:
            MemoCreditsModalView(vm: vm)
        case .confirmReset:
            ConfirmResetModalView(vm: vm)
        }
    }
}

private struct UnlockModalView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("機能解放ショップ")
                    .font(.title2.bold())
                Spacer()
                Text("所持プラスチック: \(vm.plastics)")
                    .font(.headline)
                    .foregroundColor(.orange)
                Button("閉じる") { vm.activeModal = nil }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(vm.sortedUnlockEntries, id: \.id) { entry in
                        unlockCard(entry)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
    }

    private func unlockCard(_ entry: (id: String, name: String, desc: String, price: Int)) -> some View {
        let purchased = vm.isUnlockPurchased(entry.id)
        let toggleable = vm.isToggleableUnlock(entry.id)
        let isEnabled = vm.isUnlockEnabled(entry.id)
        let isLevelBased = vm.isLevelUnlock(entry.id)
        let unlockedLv = vm.unlockedLevel(for: entry.id)
        let effectiveLv = vm.effectiveLevel(for: entry.id)
        let maxTunable = vm.maxTunableLevel(for: entry.id)
        let needsPlasticResummon = vm.needsPlasticResummon(for: entry.id)
        let levelText = vm.unlockLevelText(entry.id)
        let cleanedDesc = sanitizeHTMLText(entry.desc)

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.headline)
                    if isLevelBased && unlockedLv > 0 {
                        Text("適用 Lv.\(effectiveLv) / 解放 Lv.\(unlockedLv)")
                            .font(.caption.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((effectiveLv != unlockedLv ? Color.purple : Color.blue).opacity(0.15))
                            .cornerRadius(4)
                    } else if let lv = levelText {
                        Text(lv)
                            .font(.caption.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.15))
                            .cornerRadius(4)
                    }
                }
                Text(cleanedDesc)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            if isLevelBased {
                HStack(spacing: 6) {
                    if unlockedLv > 0 {
                        Button("-") {
                            vm.setActiveMitigationLevel(id: entry.id, level: effectiveLv - 1)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(effectiveLv <= 0)

                        Button("+") {
                            vm.setActiveMitigationLevel(id: entry.id, level: effectiveLv + 1)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(effectiveLv >= maxTunable)
                    }

                    if purchased {
                        Text("解放済み")
                            .font(.caption.bold())
                            .foregroundColor(.green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.green.opacity(0.14))
                            .cornerRadius(6)
                    } else {
                        Button("解放 (\(entry.price)個)") {
                            vm.unlockFeature(entry.id, price: entry.price)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(vm.plastics < entry.price)
                    }
                }
            } else if purchased && toggleable {
                if needsPlasticResummon {
                    Button("再呼出 (プラ\(vm.playtestConfig.npcResummonPlasticCost)個)") {
                        vm.toggleFeature(entry.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(vm.plastics < vm.playtestConfig.npcResummonPlasticCost)
                } else {
                    Toggle("", isOn: Binding(
                        get: { isEnabled },
                        set: { _ in vm.toggleFeature(entry.id) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            } else if purchased {
                Text("解放済み")
                    .font(.caption.bold())
                    .foregroundColor(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.14))
                    .cornerRadius(6)
            } else {
                Button("解放 (\(entry.price)個)") {
                    vm.unlockFeature(entry.id, price: entry.price)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(vm.plastics < entry.price)
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(10)
    }

    private func sanitizeHTMLText(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: .caseInsensitive) {
            let range = NSRange(location: 0, length: text.utf16.count)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct TutorialModalView: View {
    @ObservedObject var vm: GameViewModel
    @State private var pageIndex: Int = 0

    var body: some View {
        let pages = vm.tutorialPages
        return VStack(spacing: 12) {
            HStack {
                Text("あそびかた")
                    .font(.title2.bold())
                Spacer()
                if !pages.isEmpty {
                    Text("\(pageIndex + 1) / \(pages.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                Button("閉じる") { vm.activeModal = nil }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            if pages.isEmpty {
                Text("画像説明リソースが見つかりませんでした。スピキを撫でたりアイテムをドラッグして遊べます。")
                    .padding()
            } else {
                if let img = NSImage(contentsOf: pages[min(pageIndex, pages.count - 1)]) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 380)
                        .cornerRadius(8)
                }

                HStack {
                    Button("前へ") {
                        pageIndex = max(0, pageIndex - 1)
                    }
                    .disabled(pageIndex <= 0)

                    Spacer()

                    Button("次へ") {
                        pageIndex = min(pages.count - 1, pageIndex + 1)
                    }
                    .disabled(pageIndex >= pages.count - 1)
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 500)
    }
}

private struct ModeGuideModalView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ゲームモード説明")
                    .font(.title2.bold())
                Spacer()
                Button("閉じる") { vm.activeModal = nil }
                    .keyboardShortcut(.cancelAction)
            }
            Divider()

            Text("のんびり育成モード")
                .font(.headline)
                .foregroundColor(.orange)
            Text("空腹・好感度減少の緩和とリロード短縮が最大状態で始まり、自分のペースでゆるく愛でることができます。")
                .font(.callout)

            Text("チャレンジモード")
                .font(.headline)
                .foregroundColor(.blue)
            Text("初期状態からプラスチックを集めて機能を解放しながら、スピキたちを幸福にしてかぼちゃを育ててゲームクリアを目指すモードです。")
                .font(.callout)

            Spacer()
        }
        .padding(20)
        .frame(width: 460, height: 280)
    }
}

private struct DefenseInfoModalView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("もちもちほっぺ防衛戦モード")
                    .font(.title2.bold())
                Spacer()
                Button("閉じる") { vm.activeModal = nil }
                    .keyboardShortcut(.cancelAction)
            }
            Divider()

            if let gifURL = vm.textures.resolveURL(for: "demo.gif") {
                AnimatedGIFNSImageView(url: gifURL)
                    .frame(height: 220)
                    .cornerRadius(8)
            }

            Text("もちもちほっぺ防衛戦モード（準備中・デモ映像）\n本編ではスピキたちの育成・交流をお楽しみください。")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
        }
        .padding(20)
        .frame(width: 480, height: 370)
    }
}

private struct AnimatedGIFNSImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let iv = NSImageView()
        iv.animates = true
        iv.imageScaling = .scaleProportionallyDown
        iv.image = NSImage(contentsOf: url)
        return iv
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {
        if nsView.image == nil {
            nsView.image = NSImage(contentsOf: url)
        }
    }
}

private struct MemoCreditsModalView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("開発メモ・引用")
                    .font(.title2.bold())
                Spacer()
                Button("閉じる") { vm.activeModal = nil }
                    .keyboardShortcut(.cancelAction)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("・原作: トリッカル・もちもちほっぺ大作戦 (Epid Games)")
                    Text("・ベースWeb版: My Sweet Speaki (https://fus-ro-dah.github.io/MySweetSpeaki/)")
                    Text("・ローカルカスタム＆ネイティブ macOS (Swift + SpriteKit Metal + SwiftUI + AVFoundation) 移植版")
                    Divider()
                    Text("主なカスタム仕様:")
                        .font(.headline)
                    Text("• オートセーブ（5秒周期 + デバウンス保存 + 終了時即時保存）＆BGM音量保存")
                    Text("• おしゃべり：6〜20秒ランダム持続、2秒毎の機嫌・好感度上昇（+1〜+10ライブ調整）、発生頻度 0%〜500%、叩く・仲間の死で中断")
                    Text("• 食べ物標準耐久 1回、機嫌連動の空腹減衰、好感度・機嫌自然減衰下限 -40（赤ちゃんは好感度非減衰）")
                    Text("• 怯え中も -50 まで叩く可能（ドラッグのみ不可）、仲間死亡時の「ひきつけ⇄ヌンデ」リピート哀悼")
                    Text("• 個別 / 一括拡大縮小 (100%〜400%) に応じた当たり判定・反応範囲・速度・ウィンプル継承")
                    Text("• スピキ同士のみ楕円ソフト重なり制限（ライブ調整可能）")
                }
                .font(.caption)
            }
        }
        .padding(20)
        .frame(width: 520, height: 390)
    }
}

private struct ConfirmResetModalView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(spacing: 16) {
            Text("セーブデータの初期化")
                .font(.title3.bold())
            Text("現在のオートセーブを削除してタイトル画面に戻りますか？")
                .font(.callout)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Button("キャンセル") {
                    vm.activeModal = nil
                }
                .keyboardShortcut(.cancelAction)

                Button("初期化してタイトルへ") {
                    vm.resetSaveAndRestartToTitle()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(24)
        .frame(width: 380)
    }
}
