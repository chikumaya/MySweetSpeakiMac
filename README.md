# MySweetSpeakiMac

元の **`fus-ro-dah.github.io` 版**を **Swift / SwiftUI / SpriteKit / AVFoundation** でネイティブ macOS アプリへ移植したデスクトップ飼育ゲームです。

## 開発引き継ぎドキュメント

仕様詳細・アーキテクチャ・テスト結果・ソークテスト稼働状況・継続開発フローは、以下から確認できます。

- **[開発引き継ぎドキュメント（HANDOFF.md）](./HANDOFF.md)**

> [!IMPORTANT]
> **原作忠実再現の原則**: 下記に明示された変更点以外は、元の `fus-ro-dah.github.io` 版の仕様・挙動・演出・データ（画像 / 音声 / メッセージ）を忠実に再現しています。

## 元の `fus-ro-dah.github.io` 版からの明示的な変更点（要約）

1. **ネイティブ macOS 移植**: Web 版（HTML / CSS / JS + WebAudio + `localStorage`）→ Swift / SwiftUI / SpriteKit（Metal）/ AVFoundation + JSON ファイル保存
2. **機嫌（`mood`）の定義刷新**: 好感度の時間微分 `d(friendship)/dt` とし、好感度は機嫌の時間積分で算出（表情・Voice は `mood` パラメータで決定）
3. **空腹度と機嫌の因果逆転**: 空腹度減少は機嫌非依存の一定値（緩和 Lv のみ連動）とし、空腹度 `< 30` が機嫌 `-1.0/秒`（下限 `-50`）に影響
4. **α/β プレイテスト調整機能**: ポーシャー給餌トリガー可変化、緩和 Lv 任意調整、永続アイテム消費化、NPC 行動回数制限＆再登場ルール、反復回避・飽き・待機ゆらぎ、仲間の死の悲嘆ショック、プリセット＆ JSON エクスポート
5. **キャラ音量分離と設定 UI 集約**: BGM と独立したキャラ音量・ミュート調整を追加し、一括サイズ・重なり制限・おしゃべり・音量を「バランス・設定調整」パネル（5タブ）へ集約
6. **長時間稼働診断ログ・安定化ガード**: `.diagnostics/diagnostics.jsonl` への 60 秒ハートビート記録、24ch 音声プールでのリーク防止、120Hz ランダム振動正規化、交流スタック防止

詳細は [HANDOFF.md §2](./HANDOFF.md#2-原作fus-ro-dahgithubio-版との設計原則変更点一覧) を参照してください。

## クイックスタート

```bash
# ヘッドレス検証テスト (21/21 スイート)
DEVELOPER_DIR=/Library/Developer/CommandLineTools ./run_tests.sh

# アプリビルド & 署名確認
DEVELOPER_DIR=/Library/Developer/CommandLineTools ./build_app.sh
DEVELOPER_DIR=/Library/Developer/CommandLineTools otool -l MySweetSpeaki.app/Contents/MacOS/MySweetSpeaki | grep -A3 LC_BUILD_VERSION
codesign --verify --deep --strict MySweetSpeaki.app

# 起動
open MySweetSpeaki.app
```

## ロールバック基準タグ

- `v0.1.0-alpha`（`8a6699b`）: `git checkout -b rollback-alpha v0.1.0-alpha`
