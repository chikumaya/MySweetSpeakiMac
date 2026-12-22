# MySweetSpeakiMac 開発引き継ぎドキュメント

最終更新: 2026-12-22（最新コミット: `19f757b` / 基準タグ: `v0.1.0-alpha`, `v0.1.1-alpha`）

---

## 1. プロジェクト概要・コンセプト

元の **`fus-ro-dah.github.io` 版**（ローカルミラー: `/Users/voodoorage/.gemini/antigravity/scratch/MySweetSpeaki`）を、**Swift / SwiftUI / SpriteKit / AVFoundation** でネイティブ macOS アプリへ移植したデスクトップ飼育ゲームです。

> [!IMPORTANT]
> **【最重要原則】原作（`fus-ro-dah.github.io` 版）の忠実再現**
> **下記「2. 原作からの明示的な変更点」に記載された項目以外は、元の `fus-ro-dah.github.io` 版の仕様・挙動・演出を忠実に再現しています。**
> 今後の継続開発においても、明示的な変更指示がない限り、元のバージョンの挙動・データ・演出を崩さないことを最優先としてください。

### α・β テストの基本コンセプト
1. **観賞魚の飼育のように、少ない介入でライフサイクルを観察できる**
2. **配置したアイテムや発生イベントへの反応をなるべく単調にしない**
3. **死が今よりも少し重大なイベントになるようにする**

上記を調整・検証できるよう、ライブ調整パネル（`PlaytestTuningPanelView`）および長時間稼働ログ（`DiagnosticsLogger`）を組み込んでいます。

---

## 2. 原作（`fus-ro-dah.github.io` 版）との設計原則・変更点一覧

### 2.1 忠実再現している範囲（明示的変更点以外すべて）
明示された変更点を除き、以下を含め元の `fus-ro-dah.github.io` 版を忠実に再現しています。
- キャラクター種別（大人・こども・赤ちゃん・ポーシャー・エシュール・各種ともだち NPC・ガヴィア）、進化条件、状態遷移（State パターン）
- モーション・エフェクト（`MotionAnimator` による揺れ・変形、`SKWarpGeometryGrid` による CSS 3D/skew 再現、`SKShader` による CSS フィルタ再現、ヒット火花・ハート・幸せ発光・ハイライト `▼` マーカー）
- 音声・画像・カタログデータ（`Resources/game_catalog.json` と全58音声 `44.1kHz / 2ch` MP3）およびボイスピッチ再現
- アイテム効果・寿命・変形・NPC 召喚・消失音1回制限・`BrokenHobagi`（`慟哭.mp3` 除外）
- 交流イベント（`CRYING` / `PLAY_PUMPKIN` / `HAPPY_DANCE` / `SOOTHE` / `BABY_CARE` / `GIVE_CANDY` / `CHAT`）、プレゼントイベント、メッセージ文面、各種モーダル・ゲームモード（のんびり育成 / チャレンジ）

### 2.2 元の `fus-ro-dah.github.io` 版からの明示的な変更点

| 区分 | 元の `fus-ro-dah.github.io` 版 | 本 macOS 版での変更点 |
| :--- | :--- | :--- |
| **ネイティブ macOS 移植** | Web（HTML / CSS / JS + WebAudio + `localStorage`） | Swift / SwiftUI / SpriteKit（Metal）/ AVFoundation + JSON ファイル保存（`~/Library/Application Support/MySweetSpeaki/save_v1.json`） |
| **機嫌（`mood`）の定義刷新** | 蓄積パラメータ型（好感度とは独立に増減・自然減衰） | **好感度の時間微分 `d(friendship)/dt`** へ変更（好感度は機嫌の時間積分）。表情・Voice は `mood` パラメータで決定（詳細は §6.1） |
| **空腹度と機嫌の因果逆転** | 好感度・機嫌が空腹度減少速度に影響 | 空腹度減少は機嫌非依存の一定値（緩和 Lv のみ連動）とし、逆に **空腹度 `< 30` が機嫌 `-1.0/秒`（下限 `-50`）へ影響** する仕様に変更（詳細は §6.1 / §6.2） |
| **α/β プレイテスト調整機能** | 固定値・一度緩和すると戻せない・永続アイテム/NPCは無制限 | ポーシャー給餌トリガー可変化（`30%` 固定 → `5〜80%`）、**餌に反応する範囲（`foodReactionRadius` `100〜2000px`、既定 `500px`）**、緩和 Lv の任意引き下げ・調整、永続アイテムの消費化（回数上限・`残N` バッジ）、NPC 行動回数制限と3種の再登場ルール、反復回避メモリ・アイテム飽き・待機時間ゆらぎ、仲間の死による悲嘆ショック、プリセット（標準 / 観賞魚 / シビア）＆ JSON エクスポートを追加（詳細は §6.3） |
| **キャラ音量分離と設定 UI 集約** | キャラ個別音量なし、設定がフッター・個別パネルに分散 | BGM とは独立した **キャラ音量・ミュート調整** を追加。一括サイズを **「スピキ一括（`Wimple` 含む）」と「NPC・アイテム一括」の 2 スライダ** へ分割し、サイドバーの個別サイズスライダを廃止。重なり制限・おしゃべり・音量・プレイテスト項目を「バランス・設定調整」パネル（種類別 5 タブ、幅 `430pt`）へ集約してサイドバーフッターを整理（詳細は §6.3 / §6.4） |
| **観察ウィンドウ 60 秒自動切替** | 手動選択のみ | 観察ウィンドウ表示中、生存プレイアブルから **60 秒ごとに別個体へランダム自動切替**（手動選択時はタイマーリセット、ヘッダに切替トグル＆残り秒表示） |
| **`慟哭.mp3` の発動条件変更** | 死亡時に 1 回再生（`v0.1.1-alpha` で死亡時 2 回） | **空腹度 `< 2.0` または好感度 `< -48.0`** の生存中に連続ループ再生し、条件解除または死亡・破棄で即停止する仕様へ変更（`v0.1.1-alpha` が死亡時 2 回再生のロールバック点） |
| **表情上書き条件の追加・変更** | 死亡演出中は直前表情のまま、消失時は `sad` 画像 | **死亡演出中（`.dying`）** は無音で `.sad`＋黒ブレンド、**怯え（`friendship <= -31`）** は `mood` に関わらず `.sad`、**アイテム消失時（`ITEM.missing`）** は `.normal` 表情（`speaki_normal_idle_1.png`）へ変更（詳細は §6.1） |
| **アイテム消失時の移動後リアクション** | 到達前でも即座に消失リアクション | 追跡中に消失しても即座には止まらず、**消失地点まで移動・到達してから** `ITEM.missing`（`スピキガドコジャ.mp3`）を実行 |
| **`DeathWimple` と悲嘆ショックの連動** | 固定 `10 秒` で赤ちゃんスピキへ変化、削除しても悲しみ継続 | 赤ちゃんスピキへの変化時間を **`griefSadDurationSec` に連動**。`DeathWimple` を右クリック削除すると対応する悲嘆ショック（`ally_death_<id>`）と `😢` 絵文字を即解除 |
| **プラスチック探索の画面外完全退出** | 固定 `±100px` へ移動（拡大時に見切れ残存） | 拡大サイズでも完全に描画範囲外へ出る退出マージン（`max(160, scaledSize * 0.75 + 120)`）を適用し、押し出し対象からギフト移動系を除外、`giftSearching` 中は非表示化 |
| **長時間稼働向け診断ログ** | なし | `.diagnostics/diagnostics.jsonl` への 60 秒ハートビート・異常記録ロガー（`DiagnosticsLogger`）を追加（詳細は §8） |
| **安定化・バグ対策ガード** | —（ネイティブ移植・長時間稼働で顕在化した課題） | 24ch 音声プールでのリーク防止（`AVVoiceHandle.setStopAction` 競合対策含む）、赤ちゃん無音時の連打抑制、怯え速度上限・隠れ家振動防止、120Hz ランダム振動正規化、`game_approaching` 40秒スタック防止、アイテム接近時の到達半径判定（`itemApproachOffset`）および `targetItem` / `activeItem` / `carryingItem` 強参照化（ARC 解放対策）を実装（詳細は §7） |

> **継続開発時のチェック**: 新たに仕様を変更する場合は、**「元の `fus-ro-dah.github.io` 版からの明示的な差分」** としてこの表（§2.2）と `Tests/VerifyNativeGame.swift` に必ず追記してください。意図しない差分は回帰バグとして扱います。

---

## 3. Git / GitHub 構成とロールバック手順

- **リポジトリ**: `https://github.com/chikumaya/MySweetSpeakiMac`（リモート `origin`: `git@github.com:chikumaya/MySweetSpeakiMac.git`、SSH 認証済み）
- **デフォルトブランチ**: `main`（`origin/main` 追跡設定済み）
- **基準コミット**: `8a6699b`（244ファイル）／ **最新コミット**: `19f757b`
- **ロールバック用タグ**:
  - `v0.1.0-alpha`（`8a6699bfd4438c7b41bb9e1ffd8be1466370c607`：初期 α ベースライン）
  - `v0.1.1-alpha`（`8d4ad5f`：`慟哭.mp3` 閾値変更実験前のロールバック点。死亡時黒化・死亡時 `慟哭.mp3` ×2・60秒観察切替まで）
- **`.gitignore` 除外対象**:
  - `MySweetSpeaki.app/`、`.build/`、`.build-native/`、`.swiftpm/`、`DerivedData/`
  - `.diagnostics/`（ソークテスト用 JSONL ログ）
  - `.DS_Store`、`*.xcuserstate`、`.vscode/`
- **注意**: GitHub 側の可視性（Private 設定か）は SSH 経由では確認できないため、必要に応じて GitHub の Settings で確認してください。

### ロールバック手順
```bash
# 一時的に v0.1.0-alpha を確認する
git checkout v0.1.0-alpha

# v0.1.0-alpha から新ブランチを切ってやり直す
git checkout -b rollback-alpha v0.1.0-alpha

# 戻した後にアプリを再ビルド・再起動
DEVELOPER_DIR=/Library/Developer/CommandLineTools ./build_app.sh
pkill -x MySweetSpeaki || true
open MySweetSpeaki.app
```

---

## 4. ディレクトリ構成とアーキテクチャ

```text
MySweetSpeakiMac/
├── Package.swift                 # SwiftPM 定義 (macOS 13+, SpeakiCore / MySweetSpeaki)
├── build_app.sh                  # swiftc 直ビルド + MySweetSpeaki.app バンドル生成 + ad-hoc 署名
├── run_tests.sh                  # SpeakiCore ヘッドレス検証ランナー (25スイート)
├── .gitignore
├── Tools/
│   └── export_catalog.mjs        # Web 版からカタログを生成する補助スクリプト
├── Resources/
│   ├── Info.plist
│   ├── game_catalog.json         # 全キャラアセット・アイテム・ショップ・メッセージ定義
│   └── assets/                   # 画像・GIF・背景・説明画像・BGM・ボイス MP3 (全58音声 44.1kHz 2ch)
├── Tests/
│   └── VerifyNativeGame.swift    # 25項目のヘッドレス自動検証テスト
└── Sources/
    ├── Core/                     # SpeakiCore (UI非依存、ヘッドレス実行可能)
    │   ├── Models/
    │   │   ├── GameCatalog.swift
    │   │   ├── GameConstants.swift
    │   │   ├── PlaytestConfig.swift
    │   │   └── SaveModels.swift
    │   ├── Domain/
    │   │   ├── CharacterEntity.swift
    │   │   ├── CharacterStates.swift
    │   │   ├── CharacterStats.swift
    │   │   ├── ItemEntity.swift
    │   │   └── MotionAnimator.swift
    │   └── Services/
    │       ├── AudioService.swift
    │       ├── DiagnosticsLogger.swift
    │       ├── GameWorld.swift
    │       ├── InputController.swift
    │       ├── ItemSystem.swift
    │       ├── MessageService.swift
    │       ├── OverlapResolver.swift
    │       ├── SaveService.swift
    │       └── SocialSystem.swift
    └── App/                      # MySweetSpeaki (SwiftUI + SpriteKit)
        ├── MySweetSpeakiApp.swift
        ├── AssetTextureStore.swift
        ├── GameViewModel.swift
        ├── SpeakiRoomScene.swift
        └── Views/
            ├── MainWindowView.swift
            ├── SideMenuView.swift
            ├── TuningPanelsView.swift
            └── ModalsView.swift
```

### 設計原則
- **UI 非依存のコア (`SpeakiCore`)**: `GameWorld.step(dtMs:)` でシミュレーションが完結し、`Tests/VerifyNativeGame.swift` から `MockAudioService` 経由で決定的に全仕様を検証できます。
- **60fps SpriteKit × 4Hz SwiftUI 分離**: `SpeakiRoomScene`（Metal / SpriteKit）側でノード差分更新と `SKWarpGeometryGrid`・`SKShader` 描画を行い、`GameViewModel` は 250ms 間隔（＋主要イベント時の `onUIInvalidate`）のダーティチェック付き同期で SwiftUI の再描画負荷を抑えています。

---

## 5. 開発環境・ビルド・テスト・起動コマンド

### 環境前提
- 確認済み環境: macOS `27.3`（Build `26C62`、`arm64`）、CommandLineTools `swiftc`
- `/var/db/xcode_select_link` 参照制限を回避するため、ビルド・テスト・`otool`・`git` には **`DEVELOPER_DIR=/Library/Developer/CommandLineTools`** を付けて実行します。
- `build_app.sh` および `run_tests.sh` は `-target "$(uname -m)-apple-macosx13.0"` を明示しています（CommandLineTools がデフォルトで `minos 28.0.0` を埋め込み、LaunchServices `-10825` で起動失敗する問題を回避するため）。

### 主要コマンド
```bash
# 1. ヘッドレス検証テスト実行 (25/25 スイート)
DEVELOPER_DIR=/Library/Developer/CommandLineTools ./run_tests.sh

# 2. ネイティブアプリビルド (MySweetSpeaki.app 生成 & ad-hoc 署名)
DEVELOPER_DIR=/Library/Developer/CommandLineTools ./build_app.sh

# 3. ビルド成果物チェック (minos 13.0 & 署名検証)
DEVELOPER_DIR=/Library/Developer/CommandLineTools otool -l MySweetSpeaki.app/Contents/MacOS/MySweetSpeaki | grep -A3 LC_BUILD_VERSION
codesign --verify --deep --strict MySweetSpeaki.app

# 4. アプリ再起動・稼働確認
pkill -x MySweetSpeaki || true
open MySweetSpeaki.app
pgrep -fl MySweetSpeaki
```

---

## 6. 現行コア仕様（`19f757b` 時点確定済み）

### 6.1 機嫌（`mood`）＝ 好感度の時間微分 `d(friendship)/dt`
実装: `GameConstants.swift` / `CharacterStats.swift`（`MoodModifier`, `computeCurrentMood`, `integrateMood`, `emotionForCurrentMood`）

毎フレーム `dtSec = dtMs / 1000.0` でアクティブ修飾子を厳密に区間積分し、好感度（`-50 ... +50`）へ反映します。`mood` のクランプ範囲は `-20.0 ... +20.0` です。

| 要因 | 機嫌（`/秒`） | 持続時間 | 好感度変化（積分値） | 下限保護 |
| :--- | :---: | :---: | :---: | :---: |
| 既定値（修飾子なし） | `-0.5`（※） | 常時 | `-0.5 / 秒` | `-40` |
| 空腹度 `< 30` | `-1.0` | 条件継続中 | `-1.0 × 持続秒` | `-50`（絶望死可） |
| 叩く（上半身タップ） | `-2.5` | `2.0 秒` | `-5.0` | `-50`（絶望死可） |
| 友達NPCに触れる（直接接触クールダウン6秒 / `NPC_action_*`） | `+2.5` | `2.0 秒` | `+5.0` | — |
| 撫でる | `+1.0` | 撫で継続 `m 秒` | `+1.0 × m` | — |
| おしゃべり（`CHAT`） | `+n`（`chatGain`） | ランダム `6〜20 秒` | `+n × m` | — |
| 仲間の死（悲嘆ショック有効時） | `-2.5` | 設定 `m 秒`（既定 `15秒`） | `-2.5 × m` | `-40` |
| アイテム消失 | `-1.0` | `2.0 秒` | `-2.0` | `-40` |

- （※）既定値は `effectiveAffectionDecayLv` により `2 / (2 + Lv)` 倍へ緩和されます。教主像（`MasterStatue`）配置時、および赤ちゃんスピキ（`BabySpeaki`）の既定値は `0.0/秒` です。
- 表情（`EmotionKind`）と Voice 選択は `mood` で決定します。
  - `mood > 0.01` → `.happy`
  - `mood < -0.55` → `.sad`
  - `-0.55 <= mood <= 0.01` → `.normal`（既定 `-0.5` は `.normal`）
- **表情上書き条件**:
  - 死亡演出中（`.dying`）: 無音で `.sad`（`sad` アイドル画像）＋黒ブレンド
  - 怯え（`friendship <= -31.0`）: `mood` に関わらず `.sad`
  - アイテム消失時（`ITEM.missing`）: `.normal`（`speaki_normal_idle_1.png`）
- **危機時の `慟哭.mp3` ループ**: 空腹度 `< 2.0` または好感度 `< -48.0` の生存中に連続ループ再生し、条件解除または死亡・破棄で即停止（NPC 除外）。
- 絶望死の判定閾値は `friendship <= -49.5`（`idle` / `walking` 時のみ `.dying` へ遷移、3秒後に `DeathWimple` 生成）。`DeathWimple` は `griefSadDurationSec` 秒で赤ちゃんスピキへ変化し、右クリック削除で対応する悲嘆ショックと `😢` を即解除。
- `PLAY_PUMPKIN` / `HAPPY_DANCE` / `SOOTHE` / `BABY_CARE` / `GIVE_CANDY` / `CRYING` などのポジティブ交流も時限 `MoodModifier` で統合済みです（例: `BABY_CARE` は `+2.5/秒 × 2秒 = +5.0`）。

### 6.2 空腹度減少仕様
- 機嫌・好感度には **依存しない一定値** に変更済み。
- `AdultOrChildDecayPolicy`: `0.5/秒 × 2 / (2 + effectiveHungerDecayLv)`（Lv.0 で `0.5/秒`、Lv.4 で `0.1667/秒`）。
- `BabyDecayPolicy` / `NPCDecayPolicy`: `0.0/秒`。

### 6.3 統合「バランス・設定調整」パネル（`TuningPanelsView.swift`）
従来の個別ポップオーバー（重なり / おしゃべり）とサイドバーフッターの設定行を統合し、種類別 5 タブ（幅 `430pt`、小見出し＋区切り線）に再配置済みです。

1. **表示・音量**（初期表示）: **音量**（BGM／キャラ個別音量・ミュート）、**一括サイズ**（`スピキ一括`＝`globalCharScale`／`Wimple` 含む、`NPC・アイテム一括`＝`globalNPCItemScale`、各 `100〜400%`）、**重なり制限**（4プリセット＋3詳細スライダ：最小距離比率・押し出しの強さ `5〜100%`・上下の余裕比率）
2. **スピキ行動**: **おしゃべり**（5プリセット＋頻度 `0〜500%`＋機嫌上昇 `+1〜+10/秒`）、**自律行動・ゆらぎ**（待機時間 最小／最大・直近リアクション重複回避数 `0〜5`）、**ステータス減衰**（解放状況に関わらず緩和 Lv 自由調整トグル・`hungerDecay`／`affectionDecay` 適用 Lv）
3. **アイテム・餌**: **反応範囲・興味**（餌に反応する範囲 `100〜2000px`・アイテム反応距離倍率（餌以外）・散歩中のアイテム興味確率）、**飽き（単調化防止）**（飽き時間・興味減衰率）、**消費・リロード**（永続アイテム使用回数上限 `0=無制限`・`cooldownReduction`）
4. **NPC**: **ポーシャー給餌**（給餌トリガー空腹度 `5〜80%`・給餌回数上限 `0=常駐`）、**ともだちNPC・帰宅復帰**（行動回数上限・再登場ルール `自動復帰`／`手動再呼出`／`プラ消費`・自動復帰 CD／プラ消費）、**NPC稼働・復帰状況**
5. **死・お別れ**: **仲間の死・悲嘆ショック**（有効トグル・届く範囲・悲しみ持続時間 `m秒`・効果＆ `DEATHウィンプル` 説明・累計お別れ数）

- プリセット: `標準`（`vanilla`） / `観賞魚`（`aquarium`） / `シビア`（`strict`）
- JSON エクスポート: パネル右上の「JSONコピー」から `playtestConfig` / `globalCharScale` / `overlapSettings` / `chatGain` / `chatFrequency` / `bgmVolume` / `voiceVolume` をクリップボードへ出力可能。
- サイドバーフッターは「バランス・設定調整」「保存」「データ初期化」「開発メモ・引用」の2行構成に整理済み。
- スピキ一覧・NPC一覧カードの個別「大きさ」スライダは廃止済み（一括サイズ 2 スライダで統一管理）。
- スピキ一覧カードの `機嫌` バーは `-5.0 ... +5.0/s` スケールで表示（`%+0.1f`）。

### 6.4 音声サービス仕様（`AudioService.swift`）
- 全58 MP3 が `44100 Hz / 2ch`。`playerFormat = 44100Hz, 2ch` 固定で `AVAudioPlayerNode -> AVAudioUnitVarispeed` を接続し、`varispeed -> voiceMixer -> mainMixer` は `format: nil` でデバイスレートに整合させています。
- **同時発音プール**: 24チャンネル事前確保。`AVVoiceHandle` は `NSLock` 保護、再生中ハンドルを `AudioChannel` が強参照＋`currentToken` 管理することでチャンネルリークを根絶。24ch 全稼働時のみ最古チャンネル（`startedAt` 最小）をスチール。
- **音量分離**: `voiceMixer.outputVolume`（`voiceVolume`、既定 `0.8`）と `bgmPlayer.volume`（`bgmVolume`、既定 `0.5`）は独立管理。`UserDefaults` キーは `mysweetspeaki_bgm_volume` / `mysweetspeaki_voice_volume`。
- `AVAudioService.activeVoiceChannelCount` によりテストからチャンネルリーク 0 を直接検証可能。

### 6.5 セーブデータ仕様（`SaveService.swift` / `SaveModels.swift`）
- 保存先: `~/Library/Application Support/MySweetSpeaki/save_v1.json`（5秒毎オートセーブ＋変更時 0.4秒デバウンス保存＋終了時保存）
- 後方互換性: `globalNPCItemScale` / `playtestConfig` / `totalDeathCount` / `npcNeedsPlasticResummon` は `Optional`、`PlaytestConfig` は `decodeIfPresent` 付き `init(from:)`（`foodReactionRadius` 既定 `500.0` 等）により旧セーブも復号可能。
- **注意**: `PlaytestConfig` 内の `griefMoodLoss` / `griefFriendshipLoss` は既存セーブ互換のためフィールドとして残していますが、現行の悲嘆ショック計算は `allyDeathMoodRate (-2.5) × griefSadDurationSec` 固定を使用しています。

---

## 7. 解決済みの主要バグと回帰防止ポイント

| 問題 | 根本原因 | 対処 | 回帰テスト |
| :--- | :--- | :--- | :--- |
| アプリ起動失敗（LaunchServices `-10825`） | CommandLineTools のデフォルト `minos` が `28.0.0` | `build_app.sh` / `run_tests.sh` に `-target "$(uname -m)-apple-macosx13.0"` を明示 | `otool -l` 確認 |
| キャラボイスが約1.5半音低い | `44.1kHz` MP3 と `48kHz` 出力の不一致 | `playerFormat = 44100Hz, 2ch` 固定、`varispeed` 以降 `format: nil` | Suite `[12/21]` |
| 音声が重なると途切れる | `AudioChannel.currentHandle` の `weak` 参照による `isBusy` 永久リーク（16ch 枯渇） | `AVVoiceHandle` 強参照＋`currentToken` 管理＋`NSLock`＋24ch 化 | Suite `[20/21]` |
| モーション・速度の異常高速化 | 赤ちゃん無音時の毎フレーム `onStateChanged` 連打、怯え逃走速度 `8.0` ＆隠れ家での押し出し往復、120Hz でのランダム振動毎フレーム更新 | 赤ちゃん待機 `1500ms` 抑制、逃走速度 `5.0`・接近上限 `5.5`・隠れ家再発動 `1200ms` ＆余裕半径、`vibrate`/`frantic`/`violent`/`glitch` の ~30Hz 正規化、`didMove` での `lastUpdateTime` リセット | Suite `[21/21]` |
| `game_approaching` 40秒スタック（旧ログ66回） | 片方が到着した瞬間に相手の `onStateChanged(.gameReaction)` を先走って呼び、相手の `isDestinationSet` を消していた | 到着した側のみ `.gameReaction` へ遷移させ、相手は目的地を維持して自力で到着する方式へ修正 | Suite `[21/21]` |
| `AVVoiceHandle.setStopAction` 競合によるチャンネル解放漏れ | 停止と停止クロージャ設定の競合で `isBusy` が残り得る | `NSLock` 下で `setStopAction` が `Bool` を返し、失敗時は即チャンネル解放 | Suite `[20/21]` |
| 複数スピキがアイテム接近中に押し出され全員獲得不能 | `targetPos` への `10px` 到着判定のみに依存していた | `itemApproachOffset` に基づくアイテム本体距離での到達判定を追加 | Suite `[24/25]` |
| アイテム消失時の `スピキガドコジャ.mp3` 無音・`DeathWimple` 孵化後の哀悼継続 | `targetItem` / `activeItem` / `carryingItem` が `weak var` で、`placedItems` 削除と同時に ARC 解放されていた | `ItemEntity.carriedBy` が `weak` で循環参照がないため 3 プロパティを強参照化し、状態遷移・死亡・破棄で解放 | Suite `[24/25]` |

---

## 8. ソークテスト診断ログと最新稼働状況

- **ログファイル**: `/Users/voodoorage/.gemini/antigravity/scratch/MySweetSpeakiMac/.diagnostics/diagnostics.jsonl`（Git 管理外、`512 KB` で `.prev.jsonl` へ自動ローテーション）
- **記録イベント**: `startup` / `heartbeat`（60秒毎: `rssMB`, `frames`, `avgDtMs`, `maxDtMs`, `slowFramesOver50ms`, `skNodeCount`, ステータス平均/最小値, `stuckRecoveriesWindow`, `saveErrorsWindow`, `audioErrorsWindow`）/ `stuck_recovery` / `death` / `npc_retired` / `save_error` / `audio_error` / `shutdown`
- **最新ビルド（PID `67247`）の稼働スナップショット**（2026-12-22 06:15 時点、Mac スリープ跨ぎ約8.2時間経過）:
  - `heartbeat`: 8回（稼働中時間ベース）
  - `rssMB`: `117.66 〜 159.48 MB`（メモリリーク兆候なし）
  - `skNodeCount`: `6 〜 7`（ノードリークなし）
  - `stuckRecoveries`: **`0` 件**（改修前の約1.5〜2分1回から完全解消）
  - `audioErrors` / `saveErrors`: **`0` 件**
  - `avgDtMs`: `33.33 〜 33.35 ms`（スリープ復帰直後の1回を除き `slowFramesOver50ms: 0〜1`）
- **定期監視オートメーション**: `/Users/voodoorage/.gemini/config/sidecars/speaki-soak-monitor/sidecar.json`（3時間毎 `CRON_TZ=Asia/Tokyo 0 */3 * * *`）が **無効状態** で配置済みです。有効化する場合はユーザー操作で有効化してください（AI からの自動有効化は禁止）。

---

## 9. 継続開発の推奨フローと次フェーズ候補

### 変更時の標準ワークフロー
1. `Sources/Core` または `Sources/App` を編集（バランス定数や微分ルールを変えた場合は `VerifyNativeGame.swift` も更新）
2. `DEVELOPER_DIR=/Library/Developer/CommandLineTools ./run_tests.sh` で **25/25** 通過を確認
3. `DEVELOPER_DIR=/Library/Developer/CommandLineTools ./build_app.sh` で再ビルドし、`otool` / `codesign` を確認
4. アプリを再起動して数時間デスクトップ稼働させ、`.diagnostics/diagnostics.jsonl` と体感を確認
5. 節目ごとにコミット＋タグ付け（例: `v0.1.1-alpha`）して `git push origin main --follow-tags`

### 今後の α/β 調整・拡張候補
- **実プレイでのバランス数値検証**:
  - 既定 `-0.5/秒` と空腹 `< 30` の `-1.0/秒` が観賞魚コンセプトとして厳しすぎないか（現状ログでは `affectionDecayLv` や `CHAT` の影響で好感度が `+42〜+50` に張り付きやすい傾向あり）
  - ポーシャー給餌トリガーと `permanentItemMaxUses` / `helperNPCMaxActions` の実用バランス（現在 `npc_retired` が約2分間隔で発生している設定か要確認）
  - 仲間の死ショック（`-2.5/秒 × m秒`）と `DeathWimple` 反応（`-1.0/秒 × 2秒`）の重なり方の調整
- **コード整理候補**:
  - `PlaytestConfig` の未使用フィールド `griefMoodLoss` / `griefFriendshipLoss` を将来のセーブバージョンアップ（`version: 2`）時に整理
  - `ItemDefinition` にある `moodGain` / `moodLoss` と `friendshipChange` の新微分モデルへのマッピング（現在は `ItemSystem.swift` で `fc / 2.0` や `totalMood / 10.0` を `2.0秒` 適用）の個別チューニング
  - 必要であれば `README.md` にビルド・テスト・運用手順を簡潔にまとめる
