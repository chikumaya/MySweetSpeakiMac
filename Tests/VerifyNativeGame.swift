import Foundation
import AVFoundation
import SpeakiCore

final class MockVoiceHandle: VoicePlaybackHandle {
    var isEnded: Bool = false
    let durationSec: Double
    let loop: Bool
    var remainingMs: Double
    var onEnded: (() -> Void)?

    init(durationSec: Double = 1.0, loop: Bool = false) {
        self.durationSec = durationSec
        self.loop = loop
        self.remainingMs = durationSec * 1000.0
    }

    func stop() {
        isEnded = true
        onEnded = nil
    }
}

final class MockAudioService: AudioPlaying {
    var isAudioEnabled: Bool = true
    var isContextSuspended: Bool = false
    var bgmVolume: Double = 0.5
    var isBGMMuted: Bool { bgmVolume <= 0.001 }
    var voiceVolume: Double = 0.8
    var isVoiceMuted: Bool { voiceVolume <= 0.001 }

    var playedSounds: [(fileName: String, pitch: Double)] = []
    var playedSequences: [(files: [String], pitch: Double, loop: Bool)] = []
    var activeHandles: [MockVoiceHandle] = []
    var soundDurations: [String: Double] = [:]

    func loadResources(catalog: GameCatalog) {}
    func startBGM() {}
    func stopBGM() {}

    func setBGMVolume(_ volume: Double, persist: Bool) -> Double {
        bgmVolume = min(1.0, max(0.0, volume))
        return bgmVolume
    }

    func toggleBGMMute() -> Double {
        bgmVolume = isBGMMuted ? 0.5 : 0.0
        return bgmVolume
    }

    func setVoiceVolume(_ volume: Double, persist: Bool) -> Double {
        voiceVolume = min(1.0, max(0.0, volume))
        return voiceVolume
    }

    func toggleVoiceMute() -> Double {
        voiceVolume = isVoiceMuted ? 0.8 : 0.0
        return voiceVolume
    }

    func playSound(fileName: String, pitch: Double) -> VoicePlaybackHandle? {
        playedSounds.append((fileName, pitch))
        let dur = soundDurations[fileName] ?? 1.0
        let h = MockVoiceHandle(durationSec: dur)
        activeHandles.append(h)
        return h
    }

    func playSequence(_ fileNames: [String], pitch: Double, loop: Bool) -> VoicePlaybackHandle? {
        playedSequences.append((fileNames, pitch, loop))
        let h = MockVoiceHandle(durationSec: 2.0, loop: loop)
        activeHandles.append(h)
        return h
    }

    func advance(dtMs: Double) {
        let snapshot = activeHandles
        for h in snapshot where !h.isEnded && !h.loop {
            h.remainingMs -= dtMs
            if h.remainingMs <= 0 {
                h.isEnded = true
                let cb = h.onEnded
                h.onEnded = nil
                cb?()
            }
        }
        activeHandles.removeAll { $0.isEnded }
    }
}

func assertTrue(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("❌ ASSERTION FAILED: \(msg)\n", stderr)
        exit(1)
    }
}

func assertNear(_ actual: Double, _ expected: Double, tol: Double = 0.05, _ msg: String) {
    if abs(actual - expected) > tol {
        fputs("❌ ASSERTION FAILED: \(msg) (actual=\(actual), expected=\(expected), tol=\(tol))\n", stderr)
        exit(1)
    }
}

func stepWorld(_ world: GameWorld, seconds: Double, dtMs: Double = 50.0) {
    let steps = Int((seconds * 1000.0 / dtMs).rounded())
    for _ in 0..<steps {
        (world.audio as? MockAudioService)?.advance(dtMs: dtMs)
        world.step(dtMs: dtMs)
    }
}

func makeTestWorld(catalog: GameCatalog, savePath: URL? = nil) -> (GameWorld, MockAudioService) {
    let audio = MockAudioService()
    let world = GameWorld(catalog: catalog, audio: audio, saveFileURL: savePath, diagnosticsEnabled: false)
    world.isGameStarted = true
    world.roomSize = (1024.0, 800.0)
    return (world, audio)
}

func runAllTests() throws {
    let catalog = try GameCatalog.loadBundledOrWorkspace()

    // 1. カタログ完全性
    assertTrue(catalog.items.count == 19, "Expected 19 items in catalog, got \(catalog.items.count)")
    assertTrue(catalog.assets.count == 10, "Expected 10 character asset trees, got \(catalog.assets.count)")
    assertTrue(!catalog.brokenHobagiSounds.isEmpty, "brokenHobagiSounds must not be empty")
    assertTrue(!catalog.brokenHobagiSounds.contains("慟哭.mp3"), "brokenHobagiSounds must exclude 慟哭.mp3")
    assertTrue(catalog.messages["speaki"] != nil && catalog.messages["baby"] != nil, "Messages for speaki and baby must exist")
    print("✓ [1/21] Catalog integrity passed")

    // 2. 食べ物 maxDurability=1 & 空腹度減少(機嫌非依存) & 空腹<30による機嫌-1/s
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        for foodId in ["Candy", "Mocaron", "Poteto"] {
            let item = world.items.addItem(id: foodId, x: 400, y: 400)
            assertTrue(item != nil, "Should place \(foodId)")
            assertTrue(item?.maxDurability == 1, "\(foodId) maxDurability must be 1")
            assertTrue(item?.consume() == true, "\(foodId) must disappear on 1st consume")
            if let item { _ = world.items.removeItem(item) }
        }

        let policy = AdultOrChildDecayPolicy()
        assertNear(policy.hungerDecayRatePerSecond(mood: 10, hungerDecayLv: 0), 0.5, "Hunger decay must stay 0.5/s at mood=+10")
        assertNear(policy.hungerDecayRatePerSecond(mood: -0.5, hungerDecayLv: 0), 0.5, "Hunger decay must stay 0.5/s at mood=-0.5")
        assertNear(policy.hungerDecayRatePerSecond(mood: -20, hungerDecayLv: 0), 0.5, "Hunger decay must stay 0.5/s at mood=-20")
        assertNear(policy.hungerDecayRatePerSecond(mood: 0, hungerDecayLv: 4), 0.5 * (2.0 / 6.0), "hungerDecayLv=4 must mitigate hunger decay")

        let hungry = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 400, friendship: -38.0, hunger: 25.0)!
        stepWorld(world, seconds: 5.0)
        assertNear(hungry.stats.mood, -1.0, tol: 0.02, "hunger < 30 must sustain mood=-1.0/s (got \(hungry.stats.mood))")
        assertNear(hungry.stats.friendship, -43.0, tol: 0.1, "hunger < 30 must push friendship past -40 toward -50 (got \(hungry.stats.friendship))")
    }
    print("✓ [2/21] Food durability=1, mood-independent hunger decay & hunger->mood passed")

    // 3. 既定機嫌 -0.5/s 下限 -40 & 赤ちゃんの好感度自然減少免除
    do {
        let (adultWorld, _) = makeTestWorld(catalog: catalog)
        let adult = adultWorld.spawnCharacter(kindRaw: "speaki", x: 300, y: 400, friendship: -39.5, hunger: 90.0)!
        stepWorld(adultWorld, seconds: 60.0)
        assertNear(adult.stats.friendship, -40.0, tol: 0.01, "Adult default baseline mood=-0.5/s stops at -40")
        assertNear(adult.stats.mood, -0.5, tol: 0.01, "Adult baseline mood remains -0.5/s")

        let (babyWorld, _) = makeTestWorld(catalog: catalog)
        let baby = babyWorld.spawnCharacter(kindRaw: "baby", x: 600, y: 400, friendship: 12.0, hunger: 50.0)!
        stepWorld(babyWorld, seconds: 60.0)
        assertNear(baby.stats.friendship, 12.0, tol: 0.01, "BabySpeaki is exempt from natural friendship decay")
        assertNear(baby.stats.mood, 0.0, tol: 0.01, "BabySpeaki baseline mood is 0.0/s")
    }
    print("✓ [3/21] Natural baseline mood=-0.5/s floor -40 & Baby exemption passed")

    // 4. 怯え状態でのドラッグ不可 + 上半分叩く(機嫌-2.5*2s=-5)で -50 (絶望死・慟哭.mp3・DeathWimple) まで低下
    do {
        let (world, audio) = makeTestWorld(catalog: catalog)
        let s = world.spawnCharacter(kindRaw: "speaki", x: 500, y: 400, friendship: -35.0, hunger: 80.0)!

        // 下半分ドラッグ試行（怯え中はドラッグ不可）
        world.input.handlePointerDown(x: s.pos.x, y: s.pos.y + 15)
        world.input.handlePointerMove(x: s.pos.x + 80, y: s.pos.y + 80)
        world.input.handlePointerUp()
        assertNear(s.pos.x, 500.0, tol: 1.0, "Fearful speaki must not be dragged")
        assertNear(s.pos.y, 400.0, tol: 1.0, "Fearful speaki must not move on drag")

        // 複数回上半分タップ（叩く：各 -2.5/s × 2s = -5）で -50 まで下がること
        for _ in 0..<4 {
            world.input.handlePointerDown(x: s.pos.x, y: s.pos.y - 20)
            world.input.handlePointerUp()
            stepWorld(world, seconds: 2.1)
            if s.state == .dying { break }
        }
        assertTrue(s.stats.friendship <= -49.5, "Slapping must push friendship down past -40 to <= -49.5 (got \(s.stats.friendship))")
        stepWorld(world, seconds: 0.5)
        assertTrue(s.state == .dying, "Despair must transition character to .dying")
        let wailCount = audio.playedSequences.filter { $0.files == ["慟哭.mp3"] && $0.loop == true }.count
        assertTrue(
            wailCount == 1,
            "Slapping below -48 toward despair death must start looping 慟哭.mp3 EXACTLY ONCE (got \(wailCount))"
        )
        assertTrue(
            !s.isCriticalWailing && s.criticalWailVoice == nil,
            "Critical wail must stop immediately when entering .dying"
        )

        // 死亡進行度(黒化演出用)が 0→1 へ進み、完了後に DeathWimple を生成
        stepWorld(world, seconds: 1.5)
        assertTrue(s.stats.deathProgress >= 0.4 && s.stats.deathProgress < 1.0, "deathProgress must advance during dying (got \(s.stats.deathProgress))")
        stepWorld(world, seconds: 2.0)
        assertTrue(world.items.placedItems.contains(where: { $0.id == "DeathWimple" }), "DeathWimple must spawn after dying")
    }
    print("✓ [4/21] Fearful drag lock + slap (-2.5*2s) to -50 despair death + looping 慟哭.mp3 stop passed")

    // 5. 仲間死亡（DeathWimple）反応で ひきつけ.mp3 ⇄ ヌンデ.mp3 リピート哀悼
    do {
        let (world, audio) = makeTestWorld(catalog: catalog)
        let mourner = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 80)!
        let dw = world.items.addItem(id: "DeathWimple", x: 430, y: 400)!
        // itemApproaching -> 外周リング到達 -> itemAction 到達まで進める
        stepWorld(world, seconds: 2.5)
        let hasMournSeq = audio.playedSequences.contains { seq in
            seq.files == ["ひきつけ.mp3", "ヌンデ.mp3"] && seq.loop == true
        }
        assertTrue(hasMournSeq || mourner.state == .itemAction, "Ally DeathWimple reaction must play looping ひきつけ.mp3/ヌンデ.mp3 sequence")
        assertTrue(hasMournSeq, "Expected looping sequence [ひきつけ.mp3, ヌンデ.mp3]")
        assertTrue(mourner.pos.distance(to: dw.pos) >= 130.0, "Mourner must stand outside DeathWimple ring (dist=\(mourner.pos.distance(to: dw.pos)))")
    }
    print("✓ [5/21] Ally death mourning repeat [ひきつけ.mp3, ヌンデ.mp3] passed")

    // 6. CHAT: ランダム時間(6-20s) + 機嫌+n*m連続積分 + 叩くのみ中断 + chatFrequency
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        let a = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 80)!
        let b = world.spawnCharacter(kindRaw: "speaki", x: 480, y: 400, friendship: 0, hunger: 80)!

        world.social.setChatGain(5)
        let started = world.social.requestSocialAction(initiator: a, target: b, actionId: "CHAT")
        assertTrue(started, "CHAT request should succeed")
        let dur = a.socialConfig?.options?.durationMs ?? 0
        assertTrue(dur >= 6000 && dur <= 20000, "CHAT duration \(dur)ms must be in 6000...20000ms")

        // 接近 -> 両者とも gameReaction (CHAT) 到達まで進める
        stepWorld(world, seconds: 2.0)
        assertTrue(world.social.isInChat(a) && world.social.isInChat(b), "Both must enter CHAT")
        assertTrue(a.state == .gameReaction && b.state == .gameReaction, "Both must reach .gameReaction (a=\(a.state), b=\(b.state))")

        let friendBefore = a.stats.friendship
        stepWorld(world, seconds: 2.0)
        assertNear(a.stats.mood, 5.0, tol: 0.05, "Active CHAT mood must equal +chatGain (got \(a.stats.mood))")
        assertNear(a.stats.friendship - friendBefore, 10.0, tol: 0.6, "Friendship must integrate +5/s * 2s = +10 during CHAT (delta=\(a.stats.friendship - friendBefore))")

        // 下半身タップ / ドラッグ / 右クリック / アイテム配置では CHAT 中止しない
        world.input.handlePointerDown(x: a.pos.x, y: a.pos.y + 15)
        world.input.handlePointerUp()
        assertTrue(world.social.isInChat(a), "Lower-half tap must NOT cancel CHAT")

        world.input.handlePointerDown(x: a.pos.x, y: a.pos.y - 20)
        world.input.handlePointerMove(x: a.pos.x + 30, y: a.pos.y - 20)
        world.input.handlePointerUp()
        assertTrue(world.social.isInChat(a), "Dragging must NOT cancel CHAT")

        world.input.handleRightClick(x: a.pos.x, y: a.pos.y)
        assertTrue(world.social.isInChat(a), "Right click must NOT cancel CHAT")

        // 上半身クイックタップ（叩く）のみで CHAT 中止
        world.input.handlePointerDown(x: a.pos.x, y: a.pos.y - 20)
        world.input.handlePointerUp()
        assertTrue(!world.social.isInChat(a) && !world.social.isInChat(b), "Slap (upper-half quick tap) MUST cancel CHAT for both")

        // chatFrequency API チェック
        _ = world.social.setChatFrequency(0.0)
        let offParams = world.social.getSocialRequestParams(baseIntervalMs: 5000, baseChance: 0.2)
        assertTrue(!offParams.allowAutoChat, "chatFrequency=0 must disable auto CHAT")
        _ = world.social.setChatFrequency(5.0)
        let highParams = world.social.getSocialRequestParams(baseIntervalMs: 5000, baseChance: 0.2)
        assertTrue(highParams.allowAutoChat && highParams.intervalMs < 5000 && highParams.chance > 0.2, "chatFrequency=5 must accelerate CHAT")

        // (1) 通常アイテム(Candy)配置では CHAT を中断しない
        do {
            let (w, _) = makeTestWorld(catalog: catalog)
            let a = w.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 60)!
            let b = w.spawnCharacter(kindRaw: "speaki", x: 480, y: 400, friendship: 0, hunger: 60)!
            assertTrue(w.social.requestSocialAction(initiator: a, target: b, actionId: "CHAT"), "CHAT must start")
            stepWorld(w, seconds: 2.0)
            assertTrue(w.social.isInChat(a) && w.social.isInChat(b), "Both must be in active CHAT")
            _ = w.items.addItem(id: "Candy", x: 440, y: 400)
            assertTrue(w.social.isInChat(a) && w.social.isInChat(b), "Normal item (Candy) must NOT interrupt CHAT")
        }

        // (2) 悲嘆範囲内の仲間が死亡(.dying)したら CHAT を中断し、両者に悲しみを付与する
        do {
            let (w, _) = makeTestWorld(catalog: catalog)
            var cfg = w.playtestConfig
            cfg.griefShockEnabled = true
            cfg.griefShockRadius = 400.0
            _ = w.setPlaytestConfig(cfg)
            let a = w.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 80)!
            let b = w.spawnCharacter(kindRaw: "speaki", x: 480, y: 400, friendship: 0, hunger: 80)!
            let c = w.spawnCharacter(kindRaw: "speaki", x: 440, y: 500, friendship: 0, hunger: 80)!
            assertTrue(w.social.requestSocialAction(initiator: a, target: b, actionId: "CHAT"), "CHAT must start")
            stepWorld(w, seconds: 2.0)
            assertTrue(a.state == .gameReaction && b.state == .gameReaction && w.social.isInChat(a) && w.social.isInChat(b), "Both must reach active CHAT")

            c.stats.hunger = 0.01
            stepWorld(w, seconds: 0.2)
            assertTrue(c.state == .dying, "Ally c must enter .dying")
            assertTrue(!w.social.isInChat(a) && !w.social.isInChat(b), "Nearby ally death must cancel CHAT for both partners")
            assertNear(a.stats.mood, -1.0, tol: 0.05, "Interrupted partner a must have mood=-1.0 (got \(a.stats.mood))")
            assertNear(b.stats.mood, -1.0, tol: 0.05, "Interrupted partner b must have mood=-1.0 (got \(b.stats.mood))")
            assertTrue(a.emotion == .sad && b.emotion == .sad, "Both interrupted partners must be .sad")
            assertTrue(a.emojiOverlay == "😢" && b.emojiOverlay == "😢", "Both interrupted partners must keep 😢 emoji (a=\(a.emojiOverlay ?? "nil"), b=\(b.emojiOverlay ?? "nil"))")
        }

        // (3) CHAT 中の当事者自身が死亡(.dying)したら相手も即座に CHAT 解除（死亡時ヌンデ.mp3は維持）
        do {
            let (w, audio) = makeTestWorld(catalog: catalog)
            let a = w.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 80)!
            let b = w.spawnCharacter(kindRaw: "speaki", x: 480, y: 400, friendship: 0, hunger: 80)!
            assertTrue(w.social.requestSocialAction(initiator: a, target: b, actionId: "CHAT"), "CHAT must start")
            stepWorld(w, seconds: 2.0)
            assertTrue(w.social.isInChat(a) && w.social.isInChat(b), "Both must be in active CHAT")

            audio.playedSounds.removeAll()
            a.stats.hunger = 0.01
            stepWorld(w, seconds: 0.2)
            assertTrue(a.state == .dying, "Partner a must enter .dying")
            assertTrue(!w.social.isInChat(a) && !w.social.isInChat(b), "Self-death must immediately cancel CHAT for partner b")
            assertTrue(audio.playedSounds.contains(where: { $0.fileName == "ヌンデ.mp3" }), "Death sound ヌンデ.mp3 must still play when dying from CHAT")
        }

        // (4) DeathWimple 出現で CHAT を中断して外周リングへ移行する
        do {
            let (w, _) = makeTestWorld(catalog: catalog)
            let a = w.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 80)!
            let b = w.spawnCharacter(kindRaw: "speaki", x: 480, y: 400, friendship: 0, hunger: 80)!
            assertTrue(w.social.requestSocialAction(initiator: a, target: b, actionId: "CHAT"), "CHAT must start")
            stepWorld(w, seconds: 2.0)
            assertTrue(w.social.isInChat(a) && w.social.isInChat(b), "Both must be in active CHAT")

            let dw = w.items.addItem(id: "DeathWimple", x: 440, y: 400)!
            assertTrue(!w.social.isInChat(a) && !w.social.isInChat(b), "DeathWimple spawn must interrupt CHAT for both")
            assertTrue((a.state == .itemApproaching || a.state == .itemAction) && (b.state == .itemApproaching || b.state == .itemAction), "Both must move toward DeathWimple ring")
            assertTrue((a.targetItem === dw || a.activeItem === dw) && (b.targetItem === dw || b.activeItem === dw), "Both must target the spawned DeathWimple")
        }

        // (5) 悲嘆範囲外の仲間が死亡しても CHAT は中断しない
        do {
            let (w, _) = makeTestWorld(catalog: catalog)
            var cfg = w.playtestConfig
            cfg.griefShockEnabled = true
            cfg.griefShockRadius = 400.0
            _ = w.setPlaytestConfig(cfg)
            let a = w.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 80)!
            let b = w.spawnCharacter(kindRaw: "speaki", x: 480, y: 400, friendship: 0, hunger: 80)!
            let c = w.spawnCharacter(kindRaw: "speaki", x: 1200, y: 400, friendship: 0, hunger: 80)!
            assertTrue(w.social.requestSocialAction(initiator: a, target: b, actionId: "CHAT"), "CHAT must start")
            stepWorld(w, seconds: 2.0)
            assertTrue(w.social.isInChat(a) && w.social.isInChat(b), "Both must be in active CHAT")

            c.stats.hunger = 0.01
            stepWorld(w, seconds: 0.2)
            assertTrue(c.state == .dying, "Far ally c must enter .dying")
            assertTrue(w.social.isInChat(a) && w.social.isInChat(b), "Far ally death outside griefShockRadius must NOT interrupt CHAT")
        }
    }
    print("✓ [6/21] CHAT duration, continuous +n*m integration, slap/ally-death cancel & frequency passed")

    // 7. BrokenHobagi ランダムサウンド & アイテム消失 スピキガドコジャ.mp3 1回制限
    do {
        let (world, audio) = makeTestWorld(catalog: catalog)
        for _ in 0..<8 {
            if let broken = world.items.addItem(id: "BrokenHobagi", x: 300, y: 300) {
                _ = world.items.removeItem(broken)
                world.items.itemCooldownsRemainingMs.removeAll()
            }
        }
        assertTrue(!audio.playedSounds.contains(where: { $0.fileName == "慟哭.mp3" }), "BrokenHobagi must NEVER play 慟哭.mp3")

        // 複数スピキが追跡中の Candy を消滅させたとき スピキガドコジャ.mp3 は 1回のみ
        audio.playedSounds.removeAll()
        let s1 = world.spawnCharacter(kindRaw: "speaki", x: 100, y: 400, hunger: 50)!
        let s2 = world.spawnCharacter(kindRaw: "speaki", x: 140, y: 430, hunger: 50)!
        let s3 = world.spawnCharacter(kindRaw: "speaki", x: 120, y: 460, hunger: 50)!
        let candy = world.items.addItem(id: "Candy", x: 700, y: 400)!
        s1.approachItem(candy, world: world)
        s2.approachItem(candy, world: world)
        s3.approachItem(candy, world: world)
        _ = world.items.removeItem(candy)
        stepWorld(world, seconds: 0.2)
        let missingEarly = audio.playedSounds.filter { $0.fileName == "スピキガドコジャ.mp3" }.count
        assertTrue(missingEarly == 0, "スピキガドコジャ.mp3 must NOT play before reaching the disappearance spot (got \(missingEarly))")
        stepWorld(world, seconds: 12.0)

        let missingCount = audio.playedSounds.filter { $0.fileName == "スピキガドコジャ.mp3" }.count
        assertTrue(missingCount == 1, "Missing item sound スピキガドコジャ.mp3 must play exactly ONCE after arriving (played \(missingCount) times)")
    }
    print("✓ [7/21] BrokenHobagi sound & single missing item sound passed")

    // 8. スピキ一括・NPC/アイテム一括スケーリング(100%-400%)分離＆連動
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        let s = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 300)!
        let uninse = world.spawnCharacter(kindRaw: "uninse", x: 400, y: 300)!
        let existingWimple = world.items.addItem(id: "Wimple", x: 450, y: 500)!
        let pumpkin = world.items.addItem(id: "ToyPumpkin", x: 550, y: 500)!
        let baseSpeed = s.getMoveSpeed()
        let baseRange = s.stats.itemReactionRange(baseRange: 500.0)
        let baseHit = s.stats.hitRadius

        _ = world.setSpeakiScale(3.5)
        assertNear(s.stats.sizeScale, 3.5, "Speaki bulk scale updated character scale to 3.5")
        assertNear(existingWimple.sizeScale, 3.5, "Existing Wimple follows Speaki bulk scale 3.5")
        assertNear(s.stats.scaledSize, 160.0 * 3.5, "scaledSize scaled 3.5x")
        assertNear(s.stats.hitRadius, baseHit * 3.5, "hitRadius scaled 3.5x")
        assertNear(s.stats.itemReactionRange(baseRange: 500.0), baseRange * 3.5, "reaction range scaled 3.5x")
        assertNear(s.getMoveSpeed(), baseSpeed * 3.5, "moveSpeed scaled 3.5x")
        assertNear(uninse.stats.sizeScale, 1.0, "NPC must stay 1.0 when Speaki bulk scale changes")
        assertNear(pumpkin.sizeScale, 1.0, "Non-Wimple item must stay 1.0 when Speaki bulk scale changes")

        let wimple = world.items.addItem(id: "Wimple", x: 500, y: 500)!
        assertNear(wimple.sizeScale, 3.5, "Newly placed Wimple inherits Speaki bulk scale 3.5")

        let (world2, _) = makeTestWorld(catalog: catalog)
        let s2 = world2.spawnCharacter(kindRaw: "speaki", x: 300, y: 300)!
        let uninse2 = world2.spawnCharacter(kindRaw: "uninse", x: 400, y: 300)!
        let w2 = world2.items.addItem(id: "Wimple", x: 450, y: 500)!
        let pumpkin2 = world2.items.addItem(id: "ToyPumpkin", x: 550, y: 500)!
        _ = world2.setSpeakiScale(3.5)
        world2.step(dtMs: 800.0)
        _ = world2.setNPCAndItemScale(2.5)
        assertNear(uninse2.stats.sizeScale, 2.5, "Existing NPC follows NPC/item bulk scale 2.5")
        assertNear(pumpkin2.sizeScale, 2.5, "Existing non-Wimple item follows NPC/item bulk scale 2.5")
        let posher = world2.spawnCharacter(kindRaw: "posher", x: 600, y: 300)!
        let candy = world2.items.addItem(id: "Candy", x: 650, y: 500)!
        assertNear(posher.stats.sizeScale, 2.5, "Newly spawned NPC inherits NPC/item bulk scale 2.5")
        assertNear(candy.sizeScale, 2.5, "Newly placed item inherits NPC/item bulk scale 2.5")
        assertNear(s2.stats.sizeScale, 3.5, "Speaki must stay 3.5 when NPC/item bulk scale changes")
        assertNear(w2.sizeScale, 3.5, "Wimple must stay 3.5 when NPC/item bulk scale changes")
    }
    print("✓ [8/21] Bulk scaling split (Speaki/Wimple vs NPC/items) passed")

    // 9. スピキ同士のみ楕円ソフト重なり制限（NPCは対象外）
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        let a = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400)!
        let b = world.spawnCharacter(kindRaw: "speaki", x: 410, y: 400)!
        let npc = world.spawnCharacter(kindRaw: "uninse", x: 405, y: 400)!
        let npcStart = npc.pos

        let strict = OverlapSettings(minDistanceRatio: 0.85, pushStrength: 0.70, verticalRatio: 0.90)
        let moved = world.overlapResolver.resolveOverlaps(characters: [a, b, npc], roomSize: world.roomSize, settings: strict, dtMs: 16.6667)
        assertTrue(moved >= 2, "Overlapping speakis must push apart")
        assertTrue(a.pos.distance(to: b.pos) > 10.0, "Distance between overlapping speakis must increase")
        assertNear(npc.pos.x, npcStart.x, tol: 0.001, "NPC must NOT be pushed by Speaki overlap resolver")

        let off = OverlapPreset.off.settings
        let movedOff = world.overlapResolver.resolveOverlaps(characters: [a, b], roomSize: world.roomSize, settings: off, dtMs: 16.6667)
        assertTrue(movedOff == 0, "Overlap off preset must disable separation")
    }
    print("✓ [9/21] Speaki-only OverlapResolver passed")

    // 10. オートセーブ・復元往復テスト
    do {
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("speaki_save_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let (world1, _) = makeTestWorld(catalog: catalog, savePath: tmpFile)
        world1.plastics = 42
        world1.happiness = 1234.0
        _ = world1.setSpeakiScale(2.25)
        _ = world1.setNPCAndItemScale(1.75)
        world1.unlocks.uninse = true
        world1.settings.uninseEnabled = true
        _ = world1.spawnCharacter(kindRaw: "uninse", x: 500, y: 300)
        _ = world1.setOverlapSettings(OverlapPreset.strict.settings)
        _ = world1.social.setChatGain(7)
        _ = world1.social.setChatFrequency(2.5)
        let s = world1.spawnCharacter(kindRaw: "speaki", x: 350, y: 450, explicitName: "てすとスピキ")!
        world1.toggleHighlight(id: s.id)
        _ = world1.items.addItem(id: "Wimple", x: 600, y: 500)
        _ = world1.items.addItem(id: "ToyPumpkin", x: 700, y: 500)
        assertTrue(world1.save.saveNow(), "saveNow must write JSON")

        let (world2, _) = makeTestWorld(catalog: catalog, savePath: tmpFile)
        world2.isGameStarted = false
        assertTrue(world2.resumeSavedGame(), "resumeSavedGame must restore saved snapshot")
        assertTrue(world2.plastics == 42, "Restored plastics must match")
        assertNear(world2.happiness, 1234.0, "Restored happiness must match")
        assertNear(world2.globalCharScale, 2.25, "Restored globalCharScale must match")
        assertNear(world2.globalNPCItemScale, 1.75, "Restored globalNPCItemScale must match")
        assertTrue(world2.chatGain == 7, "Restored chatGain must match")
        assertNear(world2.chatFrequency, 2.5, "Restored chatFrequency must match")
        assertTrue(world2.characters.first(where: { $0.kind.isPlayable })?.name == "てすとスピキ", "Restored Speaki name must match")
        assertTrue(world2.highlightedCharId == s.id, "Restored highlightedCharId must match")
        let restoredWimple = world2.items.placedItems.first(where: { $0.id == "Wimple" })
        assertTrue(restoredWimple != nil && abs((restoredWimple?.sizeScale ?? 0) - 2.25) < 0.01, "Restored Wimple scale must match 2.25")
        let restoredPumpkin = world2.items.placedItems.first(where: { $0.id == "ToyPumpkin" })
        assertTrue(restoredPumpkin != nil && abs((restoredPumpkin?.sizeScale ?? 0) - 1.75) < 0.01, "Restored ToyPumpkin scale must match 1.75")
        let restoredUninse = world2.characters.first(where: { $0.kind == .uninse })
        assertTrue(restoredUninse != nil && abs((restoredUninse?.stats.sizeScale ?? 0) - 1.75) < 0.01, "Restored uninse scale must match 1.75")
    }
    print("✓ [10/21] AutoSave & Restore roundtrip passed")

    // 11. MotionAnimator Web版準拠テスト（jump/hop, dance, lean, frozen, ghost, stretch, default decay）
    do {
        let hopAnim = MotionAnimator()
        hopAnim.setMotion("hop")
        hopAnim.update(dtMs: 240.0, state: .itemAction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertTrue(hopAnim.distortion.translateY <= -25.0 && hopAnim.distortion.translateY >= -35.0, "hop must peak around -30px (got \(hopAnim.distortion.translateY))")

        let jumpAnim = MotionAnimator()
        jumpAnim.setMotion("jump")
        jumpAnim.update(dtMs: 480.0, state: .itemAction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertTrue(jumpAnim.distortion.translateY <= -130.0, "jump must peak around -140px (got \(jumpAnim.distortion.translateY))")

        let danceAnim = MotionAnimator()
        danceAnim.setMotion("dance")
        danceAnim.update(dtMs: 1000.0, state: .gameReaction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertTrue(danceAnim.distortion.rotateYDeg > 360.0, "dance must produce >360deg Y-spin near midpoint (got \(danceAnim.distortion.rotateYDeg))")
        assertTrue(danceAnim.distortion.hueRotateDeg != nil, "dance must produce hueRotateDeg")
        danceAnim.update(dtMs: 1000.0, state: .gameReaction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertTrue(danceAnim.motionType == "swing", "dance must transition to swing after 2000ms (got \(danceAnim.motionType))")

        let leanLeft = MotionAnimator()
        leanLeft.setMotion("lean")
        leanLeft.update(dtMs: 100.0, state: .itemAction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0, facingLeft: true)
        assertNear(leanLeft.distortion.skewX, -25.0, tol: 0.1, "lean facingLeft=true must skew -25deg")

        let leanRight = MotionAnimator()
        leanRight.setMotion("lean")
        leanRight.update(dtMs: 100.0, state: .itemAction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0, facingLeft: false)
        assertNear(leanRight.distortion.skewX, 25.0, tol: 0.1, "lean facingLeft=false must skew +25deg")

        // default ("none") smoothly decays distortion instead of snapping
        leanLeft.setMotion("none")
        leanLeft.update(dtMs: 16.6667, state: .idle, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0, facingLeft: true)
        assertTrue(leanLeft.distortion.skewX < -10.0 && leanLeft.distortion.skewX > -25.0, "default motion must smoothly decay skewX (got \(leanLeft.distortion.skewX))")

        let frozenAnim = MotionAnimator()
        frozenAnim.setMotion("frozen")
        frozenAnim.update(dtMs: 50.0, state: .idle, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertNear(frozenAnim.distortion.hueRotateDeg ?? -1, 160.0, tol: 0.01, "frozen hueRotateDeg must be 160")
        assertNear(frozenAnim.distortion.brightness, 1.2, tol: 0.01, "frozen brightness must be 1.2")
        assertNear(frozenAnim.distortion.saturate, 0.8, tol: 0.01, "frozen saturate must be 0.8")
        assertNear(frozenAnim.distortion.bobOffsetY, 0.0, tol: 0.001, "frozen must stop bobOffsetY")

        let ghostAnim = MotionAnimator()
        ghostAnim.setMotion("ghost")
        ghostAnim.update(dtMs: 100.0, state: .itemAction, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertTrue(ghostAnim.distortion.opacity < 0.7, "ghost must lower opacity below 0.7 (got \(ghostAnim.distortion.opacity))")

        let stretchAnim = MotionAnimator()
        stretchAnim.setMotion("stretch")
        stretchAnim.update(dtMs: 100.0, state: .idle, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
        assertTrue(abs(stretchAnim.distortion.rotateXDeg) > 0.1, "stretch must set non-zero rotateXDeg (got \(stretchAnim.distortion.rotateXDeg))")
    }
    print("✓ [11/21] MotionAnimator Web parity passed")

    // 12. AVAudioService 44.1kHz 2ch バッファフォーマット検証
    do {
        let assetsURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/assets", isDirectory: true)
        let avAudio = AVAudioService(resourcesBaseURL: assetsURL)
        let fmt = avAudio.decodedBufferFormat(fileName: "チョワヨ.mp3")
        assertTrue(fmt != nil, "AVAudioService must decode チョワヨ.mp3")
        if let fmt {
            assertNear(fmt.sampleRate, 44100.0, tol: 0.1, "Decoded buffer sampleRate must be 44100Hz")
            assertTrue(fmt.channelCount == 2, "Decoded buffer channelCount must be 2 (got \(fmt.channelCount))")
            assertTrue(fmt == avAudio.playerFormat, "Decoded buffer format must match playerFormat")
        }
    }
    print("✓ [12/21] AVAudioService 44.1kHz 2ch buffer format passed")

    // 13. ポーシャー給餌閾値調整 & 緩和レベルの引き下げ/自由調整テスト
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        world.plastics = 10
        _ = world.unlockFeature("feeder", price: 1)
        if let p = world.characters.first(where: { $0.kind == .posher }) {
            world.removeSpeaki(id: p.id)
        }
        let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, hunger: 55.0, mood: 0.0)!
        s.state = .idle
        stepWorld(world, seconds: 0.1)
        assertTrue(!world.characters.contains(where: { $0.kind == .posher }), "Default 30% threshold must NOT spawn Posher at hunger=55")

        var cfg = world.playtestConfig
        cfg.feederHungerThreshold = 60.0
        _ = world.setPlaytestConfig(cfg)
        stepWorld(world, seconds: 0.1)
        assertTrue(world.characters.contains(where: { $0.kind == .posher }), "60% threshold MUST spawn Posher at hunger=55")

        // 緩和レベルを Lv.4 -> Lv.0 へ引き下げられること（別ワールドで Posher/Poteto の影響を分離）
        let (mitWorld, _) = makeTestWorld(catalog: catalog)
        mitWorld.unlocks.hungerDecayLv = 4
        mitWorld.unlocks.affectionDecayLv = 4
        mitWorld.unlocks.reloadReductionLv = 20
        mitWorld.setActiveMitigationLevel(id: "hungerDecay", level: 0)
        mitWorld.setActiveMitigationLevel(id: "affectionDecay", level: 0)
        mitWorld.setActiveMitigationLevel(id: "cooldownReduction", level: 0)
        assertTrue(mitWorld.effectiveHungerDecayLv == 0, "effectiveHungerDecayLv must dial down to 0")
        assertTrue(mitWorld.effectiveAffectionDecayLv == 0, "effectiveAffectionDecayLv must dial down to 0")
        assertTrue(mitWorld.effectiveReloadReductionLv == 0, "effectiveReloadReductionLv must dial down to 0")

        let s2 = mitWorld.spawnCharacter(kindRaw: "speaki", x: 500, y: 400, friendship: 10.0, hunger: 80.0)!
        stepWorld(mitWorld, seconds: 4.0)
        assertNear(s2.stats.hunger, 78.0, tol: 0.1, "With hungerDecay dialed down to 0, hunger must decay at 0.5/s (got \(s2.stats.hunger))")
        assertNear(s2.stats.friendship, 8.0, tol: 0.1, "With affectionDecay dialed down to 0, friendship must decay at 0.5/s (got \(s2.stats.friendship))")

        _ = mitWorld.items.addItem(id: "Candy", x: 300, y: 300)
        assertNear(mitWorld.items.itemCooldownsRemainingMs["Candy"] ?? 0, 10000.0, tol: 50.0, "With reloadReduction dialed down to 0, Candy cooldown must be 10000ms")
    }
    print("✓ [13/21] Feeder threshold & adjustable mitigation levels passed")

    // 14. 永続アイテムの消費上限とリアルタイム無制限化
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        var cfg = world.playtestConfig
        cfg.permanentItemMaxUses = 2
        _ = world.setPlaytestConfig(cfg)

        let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, hunger: 80.0)!
        let pumpkin = world.items.addItem(id: "ToyPumpkin", x: 420, y: 400)!
        assertTrue(pumpkin.maxDurability == 2 && pumpkin.durability == 2, "ToyPumpkin must initialize with durability=2")

        assertTrue(world.items.requestItemUsage(character: s, item: pumpkin), "1st use should succeed")
        assertTrue(pumpkin.durability == 1 && world.items.placedItems.contains(where: { $0 === pumpkin }), "ToyPumpkin must remain after 1st use")

        assertTrue(world.items.requestItemUsage(character: s, item: pumpkin), "2nd use should succeed")
        assertTrue(!world.items.placedItems.contains(where: { $0 === pumpkin }), "ToyPumpkin must be consumed and removed after 2nd use")

        let pumpkin2 = world.items.addItem(id: "ToyPumpkin", x: 420, y: 400)!
        _ = world.items.requestItemUsage(character: s, item: pumpkin2)
        assertTrue(pumpkin2.durability == 1, "pumpkin2 durability should be 1")
        cfg.permanentItemMaxUses = 0
        _ = world.setPlaytestConfig(cfg)
        assertTrue(pumpkin2.maxDurability == -1, "Switching permanentItemMaxUses to 0 must restore infinite durability")
        _ = world.items.requestItemUsage(character: s, item: pumpkin2)
        assertTrue(world.items.placedItems.contains(where: { $0 === pumpkin2 }), "Infinite durability item must remain after use")
    }
    print("✓ [14/21] Permanent item consumption & live restore passed")

    // 15. NPC 行動回数帰宅 & 3種の再登場ルール (autoCooldown / manualRecall / plasticResummon)
    do {
        // (a) autoCooldown for helper NPC
        let (w1, _) = makeTestWorld(catalog: catalog)
        w1.plastics = 10
        var c1 = w1.playtestConfig
        c1.helperNPCMaxActions = 1
        c1.npcReturnPolicy = .autoCooldown
        c1.npcReturnCooldownSec = 10.0
        _ = w1.setPlaytestConfig(c1)
        _ = w1.unlockFeature("uninse", price: 1)
        assertTrue(w1.characters.contains(where: { $0.kind == .uninse }), "Uninse should spawn on unlock")
        stepWorld(w1, seconds: 22.0)
        assertTrue(!w1.characters.contains(where: { $0.kind == .uninse }), "Uninse must retire after 1 action")
        assertTrue((w1.npcReturnCooldownsRemainingMs["uninse"] ?? 0) > 0, "Uninse must enter auto-return cooldown")
        stepWorld(w1, seconds: 10.5)
        assertTrue(w1.characters.contains(where: { $0.kind == .uninse }), "Uninse must auto-respawn after cooldown")

        // (b) manualRecall for feeder NPC
        let (w2, _) = makeTestWorld(catalog: catalog)
        w2.plastics = 10
        var c2 = w2.playtestConfig
        c2.feederMaxActions = 1
        c2.npcReturnPolicy = .manualRecall
        _ = w2.setPlaytestConfig(c2)
        _ = w2.spawnCharacter(kindRaw: "speaki", x: 512, y: 120, hunger: 20.0)!
        _ = w2.unlockFeature("feeder", price: 1)
        stepWorld(w2, seconds: 8.0)
        assertTrue(!w2.characters.contains(where: { $0.kind == .posher }), "Posher must retire after 1 feed")
        assertTrue(!w2.settings.feederEnabled, "manualRecall policy must disable feederEnabled on retirement")

        // (c) plasticResummon for helper NPC
        let (w3, _) = makeTestWorld(catalog: catalog)
        w3.plastics = 4
        var c3 = w3.playtestConfig
        c3.helperNPCMaxActions = 1
        c3.npcReturnPolicy = .plasticResummon
        c3.npcResummonPlasticCost = 2
        _ = w3.setPlaytestConfig(c3)
        _ = w3.unlockFeature("chickenspeaki", price: 1) // plastics: 3
        stepWorld(w3, seconds: 22.0)
        assertTrue(!w3.characters.contains(where: { $0.kind == .chickenspeaki }), "ChickenSpeaki must retire after 1 drop")
        assertTrue(w3.npcNeedsPlasticResummon.contains("chickenspeaki"), "plasticResummon must flag chickenspeaki")
        w3.toggleFeature("chickenspeaki")
        assertTrue(w3.plastics == 1, "Resummoning must deduct 2 plastics (got \(w3.plastics))")
        assertTrue(!w3.npcNeedsPlasticResummon.contains("chickenspeaki") && w3.characters.contains(where: { $0.kind == .chickenspeaki }), "ChickenSpeaki must respawn after paying plastic")
    }
    print("✓ [15/21] NPC action retirement & 3 return policies passed")

    // 16. 重複回避メモリ・アイテム飽きクールダウン・待機時間ゆらぎ
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        var cfg = world.playtestConfig
        cfg.antiRepeatMemory = 5
        cfg.itemBoredomCooldownSec = 10.0
        cfg.itemBoredomPenalty = 1.0
        cfg.wanderingItemInterestChance = 0.80
        cfg.idleWaitMinSec = 6.0
        cfg.idleWaitMaxSec = 7.0
        _ = world.setPlaytestConfig(cfg)

        let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 30.0, hunger: 80.0)!
        assertTrue(s.waitDurationMs >= 6000.0 && s.waitDurationMs <= 7000.0, "waitDurationMs must respect 6-7s range (got \(s.waitDurationMs))")

        let happyIdleCount = catalog.variations(charType: "speaki", category: "mood", emotionOrTarget: "happy", action: "idle")?.count ?? 0
        if happyIdleCount >= 6 {
            var seenImages: Set<String> = []
            for _ in 0..<6 {
                s.emotion = .happy
                s.currentAction = "idle"
                s.applySelectedAsset(for: .idle, world: world)
                if let img = s.currentAsset?.imagefile { seenImages.insert(img) }
            }
            assertTrue(seenImages.count == 6, "antiRepeatMemory=5 must avoid image repeats across 6 consecutive picks (unique=\(seenImages.count))")
        }

        let pumpkin = world.items.addItem(id: "ToyPumpkin", x: 430, y: 400)!
        _ = world.items.requestItemUsage(character: s, item: pumpkin)
        assertNear(s.itemBoredomRemainingMs[pumpkin.uuid] ?? 0, 10000.0, tol: 50.0, "Boredom cooldown must be set to 10000ms")

        for _ in 0..<15 {
            s.decideWanderingDestination(roomWidth: 1024, roomHeight: 800, world: world)
            assertTrue(s.targetItem !== pumpkin, "With boredom penalty=1.0, bored item must not be chosen")
        }

        stepWorld(world, seconds: 10.5)
        assertTrue(s.itemBoredomRemainingMs[pumpkin.uuid] == nil, "Boredom cooldown must expire after 10.5s")
    }
    print("✓ [16/21] Anti-repeat memory, item boredom & idle wait tuning passed")

    // 17. 死の重み（悲嘆ショック）＆ PlaytestConfig セーブ復元・後方互換性
    do {
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("speaki_playtest_save_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let (world, _) = makeTestWorld(catalog: catalog, savePath: tmpFile)
        _ = world.social.setChatFrequency(0.0)
        var cfg = world.playtestConfig
        cfg.griefShockEnabled = true
        cfg.griefShockRadius = 400.0
        cfg.griefMoodLoss = 20.0
        cfg.griefFriendshipLoss = 10.0
        cfg.griefSadDurationSec = 15.0
        cfg.feederHungerThreshold = 42.0
        cfg.permanentItemMaxUses = 6
        _ = world.setPlaytestConfig(cfg)

        let dying = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 0.01)!
        let nearFloor = world.spawnCharacter(kindRaw: "speaki", x: 500, y: 400, friendship: -38.0, hunger: 80.0)!
        let nearHealthy = world.spawnCharacter(kindRaw: "speaki", x: 450, y: 400, friendship: 10.0, hunger: 80.0)!
        let far = world.spawnCharacter(kindRaw: "speaki", x: 1200, y: 400, friendship: 10.0, hunger: 80.0)!

        stepWorld(world, seconds: 0.2)
        assertTrue(dying.state == .dying, "Starving speaki must enter .dying")
        assertTrue(world.totalDeathCount == 1, "totalDeathCount must increment to 1")
        assertNear(nearHealthy.stats.mood, -1.0, tol: 0.05, "Ally death must set mood=-1.0/s (got \(nearHealthy.stats.mood))")
        assertTrue(nearHealthy.emotion == .sad && nearHealthy.emojiOverlay == "😢", "Nearby healthy speaki must show sad emotion and crying emoji")
        assertTrue(world.pendingParticles.contains(where: { $0.kind == .grief }), "Grief shock must emit .grief particle")
        assertNear(far.stats.mood, -0.5, tol: 0.05, "Far speaki outside radius must remain at baseline mood=-0.5")
        assertTrue(far.emotion == .normal, "Far speaki at baseline mood=-0.5 must be .normal")

        // 2.0秒進める（DeathWimple 生成前）: 合計 2.2s 分 -1.0/s ≈ -2.2
        stepWorld(world, seconds: 2.0)
        assertNear(nearFloor.stats.friendship, -40.0, tol: 0.2, "Grief friendship loss must clamp safely at -40 floor (got \(nearFloor.stats.friendship))")
        assertNear(nearHealthy.stats.friendship, 7.8, tol: 0.4, "Grief shock over ~2.2s must reduce friendship by ~2.2 (got \(nearHealthy.stats.friendship))")

        // DeathWimple 反応・消失と分離するため dying を除去して残り13秒間の悲嘆ショック積分を確認
        world.removeSpeaki(id: dying.id)
        stepWorld(world, seconds: 13.0)
        assertNear(nearFloor.stats.friendship, -40.0, tol: 0.2, "Grief friendship loss must remain clamped at -40 floor (got \(nearFloor.stats.friendship))")
        assertTrue(nearHealthy.stats.friendship <= -4.5 && nearHealthy.stats.friendship >= -6.0, "Grief shock over 15s must reduce friendship by ~15.0 (got \(nearHealthy.stats.friendship))")
        assertNear(nearHealthy.stats.mood, -0.5, tol: 0.05, "After 15s grief duration, mood must return to baseline -0.5")

        // griefShockEnabled = false の場合は悲嘆ショックなし
        cfg.griefShockEnabled = false
        _ = world.setPlaytestConfig(cfg)
        let dying2 = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 0.01)!
        let near2 = world.spawnCharacter(kindRaw: "speaki", x: 460, y: 400, friendship: 10.0, hunger: 80.0)!
        stepWorld(world, seconds: 0.2)
        assertTrue(dying2.state == .dying && world.totalDeathCount == 2, "Death count still increments when grief shock disabled")
        assertNear(near2.stats.mood, -0.5, tol: 0.05, "Disabled grief shock must keep baseline mood -0.5")
        assertTrue(near2.emotion == .normal, "Disabled grief shock must not make emotion .sad")

        // PlaytestConfig 保存・復元ラウンドトリップ
        world.npcNeedsPlasticResummon = ["posher"]
        assertTrue(world.save.saveNow(), "saveNow must write PlaytestConfig")
        let (restoredWorld, _) = makeTestWorld(catalog: catalog, savePath: tmpFile)
        restoredWorld.isGameStarted = false
        assertTrue(restoredWorld.resumeSavedGame(), "resumeSavedGame must restore PlaytestConfig")
        assertNear(restoredWorld.playtestConfig.feederHungerThreshold, 42.0, tol: 0.01, "Restored feederHungerThreshold must match 42")
        assertTrue(restoredWorld.playtestConfig.permanentItemMaxUses == 6, "Restored permanentItemMaxUses must match 6")
        assertTrue(restoredWorld.totalDeathCount == 2, "Restored totalDeathCount must match 2")
        assertTrue(restoredWorld.npcNeedsPlasticResummon.contains("posher"), "Restored npcNeedsPlasticResummon must match")

        // 旧形式セーブ（playtestConfig 欠落）の後方互換復元
        let rawObj = try JSONSerialization.jsonObject(with: Data(contentsOf: tmpFile)) as! [String: Any]
        var legacyObj = rawObj
        legacyObj.removeValue(forKey: "playtestConfig")
        legacyObj.removeValue(forKey: "totalDeathCount")
        legacyObj.removeValue(forKey: "npcNeedsPlasticResummon")
        try JSONSerialization.data(withJSONObject: legacyObj).write(to: tmpFile)
        let (legacyWorld, _) = makeTestWorld(catalog: catalog, savePath: tmpFile)
        legacyWorld.isGameStarted = false
        assertTrue(legacyWorld.resumeSavedGame(), "Legacy save without PlaytestConfig must still decode cleanly")
        assertTrue(legacyWorld.playtestConfig == .default && legacyWorld.totalDeathCount == 0, "Legacy save must fall back to defaults")
    }
    print("✓ [17/21] Grief shock & PlaytestConfig save backward-compatibility passed")

    // 18. DiagnosticsLogger JSONL出力・テレメトリ集計・自動ローテーション検証
    do {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("speaki_diag_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let logURL = tmpDir.appendingPathComponent("diagnostics.jsonl")
        let (world, _) = makeTestWorld(catalog: catalog)
        let s = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 300, friendship: 5, hunger: 60, mood: 0)!

        let logger = DiagnosticsLogger(logFileURL: logURL, enabled: true, maxFileBytes: 64 * 1024, heartbeatIntervalMs: 100.0)
        logger.logStartup(world: world)
        logger.recordFrame(dtMs: 16.0, skNodeCount: 12, skCharNodeCount: 1, skItemNodeCount: 2)
        logger.recordFrame(dtMs: 34.0, skNodeCount: 14, skCharNodeCount: 1, skItemNodeCount: 3)
        logger.logStuckRecovery(character: s, reason: "movement_stuck")
        logger.update(dtMs: 120.0, world: world)
        logger.logDeath(character: s, cause: "starvation", totalDeathCount: 1)
        logger.logShutdown(world: world)
        logger.flushSync()

        let text = try String(contentsOf: logURL, encoding: .utf8)
        let lines = text.split(separator: "\n").map(String.init)
        assertTrue(lines.count == 5, "Expected 5 JSONL lines (startup, stuck_recovery, heartbeat, death, shutdown), got \(lines.count)")

        var types: [String] = []
        var foundValidHeartbeat = false
        for line in lines {
            let obj = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
            let t = obj["type"] as! String
            types.append(t)
            if t == "heartbeat" {
                let rss = obj["rssMB"] as? Double ?? -1
                let frames = obj["frames"] as? Int ?? 0
                let avgDt = obj["avgDtMs"] as? Double ?? 0
                let stuckWin = obj["stuckRecoveriesWindow"] as? Int ?? 0
                assertTrue(rss > 0, "Heartbeat rssMB must be > 0 (got \(rss))")
                assertTrue(frames == 2, "Heartbeat frames must be 2 (got \(frames))")
                assertNear(avgDt, 25.0, tol: 0.2, "Heartbeat avgDtMs must be 25.0")
                assertTrue(stuckWin == 1, "Heartbeat stuckRecoveriesWindow must be 1")
                foundValidHeartbeat = true
            }
        }
        assertTrue(types == ["startup", "stuck_recovery", "heartbeat", "death", "shutdown"], "Unexpected event sequence: \(types)")
        assertTrue(foundValidHeartbeat, "Heartbeat must be validated")

        // ローテーション検証 (maxFileBytes = 512)
        let rotURL = tmpDir.appendingPathComponent("rot.jsonl")
        let rotPrevURL = tmpDir.appendingPathComponent("rot.prev.jsonl")
        let rotLogger = DiagnosticsLogger(logFileURL: rotURL, enabled: true, maxFileBytes: 512, heartbeatIntervalMs: 50.0)
        for _ in 0..<8 {
            rotLogger.update(dtMs: 60.0, world: world)
        }
        rotLogger.flushSync()
        assertTrue(FileManager.default.fileExists(atPath: rotPrevURL.path), "Rotation must create rot.prev.jsonl")
        let activeSize = ((try? FileManager.default.attributesOfItem(atPath: rotURL.path)[.size]) as? NSNumber)?.intValue ?? 0
        assertTrue(activeSize > 0 && activeSize < 1024, "Active rotated log must remain bounded (size=\(activeSize))")
    }
    print("✓ [18/21] DiagnosticsLogger JSONL telemetry & rotation passed")

    // 19. 機嫌=好感度の微分（全ルール数値検証 & 表情連動・サブテストごとにワールド分離）
    do {
        // (a) 既定値 -0.5/s（下限 -40）& 表情 .normal
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sDefault = world.spawnCharacter(kindRaw: "speaki", x: 200, y: 400, friendship: 0, hunger: 80)!
            assertNear(sDefault.stats.mood, -0.5, tol: 0.01, "Default mood must be -0.5")
            assertTrue(sDefault.emotion == .normal, "Default mood=-0.5 must show .normal emotion")
            stepWorld(world, seconds: 4.0)
            assertNear(sDefault.stats.friendship, -2.0, tol: 0.05, "Default -0.5/s * 4s = -2.0")
        }

        // (b) 叩く -2.5/s × 2s = -5.0（下限 -50）& 表情 .sad
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sSlap = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: -40.0, hunger: 80)!
            world.input.handleSpeakiTap(sSlap)
            assertNear(sSlap.stats.mood, -2.5, tol: 0.01, "Slap mood must immediately be -2.5")
            assertTrue(sSlap.emotion == .sad, "Slap mood=-2.5 must show .sad")
            stepWorld(world, seconds: 2.0)
            assertNear(sSlap.stats.friendship, -45.0, tol: 0.05, "Slap -2.5/s * 2s = -5.0 past -40 floor")
            assertNear(sSlap.stats.mood, -0.5, tol: 0.01, "After 2s slap ends, mood returns to -0.5")
        }

        // (c1) 友達NPC接触（直接接触）+2.5/s × 2s = +5.0 & 表情 .happy
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sNPC = world.spawnCharacter(kindRaw: "speaki", x: 600, y: 400, friendship: 0, hunger: 80)!
            let _ = world.spawnCharacter(kindRaw: "uninse", x: 620, y: 400)!
            stepWorld(world, seconds: 0.1)
            assertNear(sNPC.stats.mood, 2.5, tol: 0.05, "Direct NPC touch must set mood=+2.5")
            assertTrue(sNPC.emotion == .happy, "NPC touch mood=+2.5 must show .happy")
            stepWorld(world, seconds: 2.0)
            assertNear(sNPC.stats.friendship, 5.0, tol: 0.1, "Direct NPC touch +2.5/s * 2s = +5.0")
        }

        // (c2) 友達NPC接触（NPC_action_* アイテム）+2.5/s × 2s = +5.0
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sAction = world.spawnCharacter(kindRaw: "speaki", x: 800, y: 600, friendship: 0, hunger: 80)!
            let npcItem = world.items.addItem(id: "NPC_action_Uninse", x: 800, y: 600)!
            sAction.performItemAction(npcItem, world: world)
            assertNear(sAction.stats.mood, 2.5, tol: 0.05, "NPC_action item must set mood=+2.5")
            stepWorld(world, seconds: 2.0)
            assertNear(sAction.stats.friendship, 5.0, tol: 0.1, "NPC_action item +2.5/s * 2s = +5.0")
        }

        // (d) 撫でる +1.0/s × m秒
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sPet = world.spawnCharacter(kindRaw: "speaki", x: 200, y: 600, friendship: 0, hunger: 80)!
            world.input.handlePointerDown(x: sPet.pos.x, y: sPet.pos.y - 20)
            for step in 0..<20 {
                let ox = (step % 2 == 0) ? 10.0 : -10.0
                world.input.handlePointerMove(x: sPet.pos.x + ox, y: sPet.pos.y - 20)
                stepWorld(world, seconds: 0.15)
            }
            assertNear(sPet.stats.mood, 1.0, tol: 0.05, "Petting mood must be +1.0/s")
            assertNear(sPet.stats.friendship, 3.0, tol: 0.15, "Petting 3.0s must integrate to +3.0")
            world.input.handlePointerUp()
        }

        // (e) アイテム消失 -1.0/s × 2s = -2.0
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sMiss = world.spawnCharacter(kindRaw: "speaki", x: 500, y: 600, friendship: 0, hunger: 80)!
            let vanished = world.items.addItem(id: "Candy", x: 520, y: 600)!
            _ = world.items.removeItem(vanished)
            sMiss.performItemAction(vanished, world: world)
            assertNear(sMiss.stats.mood, -1.0, tol: 0.05, "Missing item must set mood=-1.0")
            assertTrue(sMiss.emotion == .normal, "Missing item must override emotion to .normal (got \(sMiss.emotion))")
            assertTrue(sMiss.currentAsset?.imagefile == "speaki_normal_idle_1.png", "Missing item must use normal idle image (got \(sMiss.currentAsset?.imagefile ?? "nil"))")
            stepWorld(world, seconds: 2.0)
            assertNear(sMiss.stats.friendship, -2.0, tol: 0.1, "Missing item -1.0/s * 2s = -2.0")
        }

        // (e2) スピキガドコジャ.mp3 再生中は 0.2秒ごとに左右反転し、再生終了・停止・抑制時は反転しない
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            audio.soundDurations["スピキガドコジャ.mp3"] = 1.78
            let s1 = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 500, friendship: 0, hunger: 80)!
            let s2 = world.spawnCharacter(kindRaw: "speaki", x: 700, y: 500, friendship: 0, hunger: 80)!
            s1.facingLeft = true
            s2.facingLeft = true

            let vanished = world.items.addItem(id: "Candy", x: 500, y: 500)!
            _ = world.items.removeItem(vanished)
            s1.performItemAction(vanished, world: world)
            s2.performItemAction(vanished, world: world) // 2体目は音声抑制
            assertTrue(s1.currentVoiceFileName == "スピキガドコジャ.mp3", "First speaki must play スピキガドコジャ.mp3")
            assertTrue(s2.currentVoiceFileName == nil, "Suppressed second speaki must not track スピキガドコジャ.mp3")

            stepWorld(world, seconds: 0.15)
            assertTrue(s1.facingLeft == true, "Must NOT flip before 0.2s")
            assertTrue(s2.facingLeft == true, "Suppressed speaki must NOT flip")

            stepWorld(world, seconds: 0.10) // 0.25s
            assertTrue(s1.facingLeft == false, "Must flip #1 at 0.2s")
            assertTrue(s2.facingLeft == true, "Suppressed speaki must NOT flip at 0.25s")

            stepWorld(world, seconds: 0.20) // 0.45s
            assertTrue(s1.facingLeft == true, "Must flip #2 at 0.4s")

            stepWorld(world, seconds: 0.20) // 0.65s
            assertTrue(s1.facingLeft == false, "Must flip #3 at 0.6s")

            stepWorld(world, seconds: 1.20) // 1.85s (音声1.78s終了直後、8回反転して true、itemAction継続中)
            assertTrue(s1.facingLeft == true, "Must stop at 8 flips (true) after playback ends (1.85s)")
            assertTrue(s1.currentVoiceFileName == nil, "currentVoiceFileName must clear after playback ends (got \(s1.currentVoiceFileName ?? "nil"))")

            stepWorld(world, seconds: 0.50) // 2.35s
            assertTrue(s1.facingLeft == true, "Must NOT flip at 2.35s")
            assertTrue(s2.facingLeft == true, "Suppressed speaki must remain unflipped")

            // 途中停止(stopCurrentVoice)で即座に反転停止
            let (stopWorld, stopAudio) = makeTestWorld(catalog: catalog)
            stopAudio.soundDurations["スピキガドコジャ.mp3"] = 1.78
            let s3 = stopWorld.spawnCharacter(kindRaw: "speaki", x: 400, y: 650, friendship: 0, hunger: 80)!
            let vanished2 = stopWorld.items.addItem(id: "Candy", x: 420, y: 650)!
            _ = stopWorld.items.removeItem(vanished2)
            s3.performItemAction(vanished2, world: stopWorld)
            s3.facingLeft = true
            stepWorld(stopWorld, seconds: 0.25)
            assertTrue(s3.facingLeft == false, "s3 must flip #1 at 0.2s before stop")
            s3.stopCurrentVoice()
            stepWorld(stopWorld, seconds: 0.60)
            assertTrue(s3.facingLeft == false, "s3 must NOT flip after stopCurrentVoice()")
        }

        // (f) 空腹度<30 で 機嫌 -1.0 持続（下限 -50、-49.5 以下で絶望死へ移行）
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            let sStarve = world.spawnCharacter(kindRaw: "speaki", x: 700, y: 200, friendship: -40.0, hunger: 20.0)!
            stepWorld(world, seconds: 10.0)
            assertTrue(sStarve.stats.friendship <= -49.5 && sStarve.state == .dying, "Hungry sustained -1.0/s must break past -40 toward -50 despair (friendship=\(sStarve.stats.friendship), state=\(sStarve.state))")
        }

        // (g) 表情上書き：怯え（friendship <= -31）は mood が normal/happy でも .sad、死亡演出中は無音で .sad
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            let sFear = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 300, friendship: -35.0, hunger: 80.0)!
            assertTrue(sFear.emotion == .sad, "Fearful speaki at baseline mood=-0.5 must be .sad (got \(sFear.emotion))")
            sFear.stats.addMoodModifier(source: "test_happy", ratePerSec: 3.0, durationSec: 3.0)
            sFear.refreshMoodNow(world: world)
            sFear.updateBaseEmotion()
            assertTrue(sFear.stats.mood > 0 && sFear.emotion == .sad, "Fearful speaki must stay .sad even when mood is positive (mood=\(sFear.stats.mood), emo=\(sFear.emotion))")

            let sDie = world.spawnCharacter(kindRaw: "speaki", x: 600, y: 300, friendship: 0.0, hunger: 0.01)!
            sDie.stats.addMoodModifier(source: "test_happy", ratePerSec: 3.0, durationSec: 5.0)
            sDie.refreshMoodNow(world: world)
            sDie.updateBaseEmotion()
            audio.playedSounds.removeAll()
            stepWorld(world, seconds: 0.1)
            assertTrue(sDie.state == .dying, "Starving speaki must enter .dying")
            assertTrue(sDie.emotion == .sad, "Dying speaki must override emotion to .sad even with positive mood (got \(sDie.emotion))")
            assertTrue(sDie.currentAsset?.imagefile?.contains("_sad_") == true, "Dying speaki must select a sad idle image (got \(sDie.currentAsset?.imagefile ?? "nil"))")
            assertTrue(audio.playedSounds.map(\.fileName) == ["ヌンデ.mp3"], "Entering .dying must play ヌンデ.mp3 simultaneously with black blend (got \(audio.playedSounds.map(\.fileName)))")
        }
    }
    print("✓ [19/21] Derivative/integral mood full spec & emotion mapping passed")

    // 20. AVAudioService キャラ音量分離・ポリフォニー＆チャンネル非リーク検証
    do {
        let assetsURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/assets", isDirectory: true)
        let avAudio = AVAudioService(resourcesBaseURL: assetsURL)
        avAudio.isAudioEnabled = true

        // BGM と キャラ音量の独立性
        let prevBGM = avAudio.bgmVolume
        let prevVoice = avAudio.voiceVolume
        _ = avAudio.setBGMVolume(0.25, persist: false)
        _ = avAudio.setVoiceVolume(0.90, persist: false)
        assertNear(avAudio.bgmVolume, 0.25, tol: 0.001, "BGM volume updated independently")
        assertNear(avAudio.voiceVolume, 0.90, tol: 0.001, "Voice volume updated independently")
        _ = avAudio.toggleVoiceMute()
        assertTrue(avAudio.isVoiceMuted && !avAudio.isBGMMuted, "Voice mute must not mute BGM")
        _ = avAudio.toggleVoiceMute()
        assertNear(avAudio.voiceVolume, 0.90, tol: 0.001, "Voice unmute restores previous volume")
        _ = avAudio.setBGMVolume(prevBGM, persist: true)
        _ = avAudio.setVoiceVolume(prevVoice, persist: true)

        // 40回連続 play + 即 stop + 破棄でもチャンネルリーク 0（24ch プール超過ストレス）
        for _ in 0..<40 {
            let h = avAudio.playSound(fileName: "チョワヨ.mp3", pitch: 1.0)
            h?.stop()
        }
        assertTrue(avAudio.activeVoiceChannelCount == 0, "Expected 0 leaked channels after 40 play+stop cycles (got \(avAudio.activeVoiceChannelCount))")

        // 4音同時再生で互いに早期終了されないこと
        var simultaneous: [VoicePlaybackHandle] = []
        for _ in 0..<4 {
            if let h = avAudio.playSound(fileName: "チョワヨ.mp3", pitch: 1.0) {
                simultaneous.append(h)
            }
        }
        assertTrue(simultaneous.count == 4, "Expected 4 simultaneous voice handles")
        let activeCount = avAudio.activeVoiceChannelCount
        assertTrue(activeCount == 4, "Expected 4 active voice channels (got \(activeCount))")
        assertTrue(simultaneous.allSatisfy { !$0.isEnded }, "Simultaneous voices must NOT cut each other off")
        for h in simultaneous { h.stop() }
        assertTrue(avAudio.activeVoiceChannelCount == 0, "All 4 channels must release cleanly after stop")

        // 非ループ連続再生（死亡時 慟哭.mp3 × 2 回相当）が強参照保持され、stop() で完全に解放されること
        let retainedSeq = avAudio.playSequence(["無音08.mp3", "無音08.mp3"], pitch: 1.0, loop: false)
        assertTrue(retainedSeq != nil, "Non-loop sequence must start")
        assertTrue(avAudio.activeSequenceCount == 1, "Non-loop sequence must be retained until completion/stop (got \(avAudio.activeSequenceCount))")
        retainedSeq?.stop()
        assertTrue(avAudio.activeSequenceCount == 0, "Stopped sequence must be released (got \(avAudio.activeSequenceCount))")
        assertTrue(avAudio.activeVoiceChannelCount == 0, "Stopped sequence channel must release cleanly (got \(avAudio.activeVoiceChannelCount))")
    }
    print("✓ [20/21] AVAudioService voice volume, polyphony, sequence retention & zero channel leak passed")

    // 21. 速度/モーション異常 & ソーシャル待機スタック回帰テスト
    do {
        // (a) BabySpeaki が無音状態でも 16ms ごとに asset を連打リセットしない
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            audio.isAudioEnabled = false
            let baby = world.spawnCharacter(kindRaw: "baby", x: 300, y: 300)!
            baby.currentVoice = nil
            var elapsedChanges = 0
            for _ in 0..<20 {
                let beforeElapsed = baby.stateElapsedMs
                world.step(dtMs: 16.0)
                if baby.stateElapsedMs < beforeElapsed { elapsedChanges += 1 }
            }
            assertTrue(elapsedChanges == 0, "BabySpeaki must NOT hyper-cycle idle asset every frame when muted (resets=\(elapsedChanges))")
        }

        // (b) MotionAnimator vibrate が 120Hz (8.33ms) ティックで毎フレーム跳ねない
        do {
            let anim = MotionAnimator()
            anim.setMotion("vibrate")
            anim.update(dtMs: 8.33, state: .idle, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
            let firstTx = anim.distortion.translateX
            let firstTy = anim.distortion.translateY
            anim.update(dtMs: 8.33, state: .idle, isPetting: false, isFrozenSocialTurn: false, scaledSize: 160.0)
            assertNear(anim.distortion.translateX, firstTx, tol: 0.0001, "vibrate X must hold across sub-33ms 120Hz tick")
            assertNear(anim.distortion.translateY, firstTy, tol: 0.0001, "vibrate Y must hold across sub-33ms 120Hz tick")
        }

        // (c) 怯え状態の複数スピキが隠れ家で OverlapResolver と振動ループを起こさない
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            audio.isAudioEnabled = false
            let f1 = world.spawnCharacter(kindRaw: "speaki", x: 60, y: 80, friendship: -35.0, hunger: 80)!
            let f2 = world.spawnCharacter(kindRaw: "speaki", x: 100, y: 80, friendship: -35.0, hunger: 80)!
            f1.state = .idle; f2.state = .idle
            f1.stateElapsedMs = 0; f2.stateElapsedMs = 0
            stepWorld(world, seconds: 0.5)
            assertTrue(f1.state == .idle && f2.state == .idle, "Fearful speakis inside hideout comfort radius must NOT oscillate to walking")
        }

        // (d) SocialStateBehavior .gameApproaching で片方が先に到着しても相手がスタックしない
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            audio.isAudioEnabled = false
            let p1 = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 500, friendship: 0, hunger: 80)!
            let p2 = world.spawnCharacter(kindRaw: "speaki", x: 560, y: 500, friendship: 0, hunger: 80)!
            assertTrue(world.social.requestSocialAction(initiator: p1, target: p2, actionId: "CHAT"), "CHAT must start")
            p1.targetPos = p1.pos // p1 が先に到着
            stepWorld(world, seconds: 0.1)
            assertTrue(p1.state == .gameReaction, "Arrived p1 must enter .gameReaction")
            assertTrue(p2.state == .gameApproaching && p2.isDestinationSet, "Partner p2 must keep isDestinationSet=true while approaching")
            stepWorld(world, seconds: 3.0)
            assertTrue(p2.state == .gameReaction, "Partner p2 must arrive and enter .gameReaction cleanly (got \(p2.state))")
        }
    }
    print("✓ [21/22] Baby idle throttle, 120Hz jitter cap, hideout stability & social stall fix passed")

    // 22. 観察ウィンドウ対象の1分ごとランダム自動切替
    do {
        let (world, _) = makeTestWorld(catalog: catalog)
        _ = world.social.setChatFrequency(0.0)
        world.setActiveMitigationLevel(id: "hungerDecay", level: 4)
        let s1 = world.spawnCharacter(kindRaw: "speaki", x: 200, y: 300, friendship: 10, hunger: 100)!
        let s2 = world.spawnCharacter(kindRaw: "speaki", x: 450, y: 300, friendship: 10, hunger: 100)!
        let s3 = world.spawnCharacter(kindRaw: "speaki", x: 700, y: 300, friendship: 10, hunger: 100)!
        let npc = world.spawnCharacter(kindRaw: "uninse", x: 500, y: 600)!
        let dying = world.spawnCharacter(kindRaw: "speaki", x: 850, y: 600, friendship: 10, hunger: 90)!
        dying.state = .dying

        let validIds = Set([s1.id, s2.id, s3.id])

        // ウィンドウを開くと生存プレイアブルから即時自動選択される（NPC/死亡中は選ばれない）
        world.setObservationWindowOpen(true)
        guard let initialId = world.highlightedCharId else {
            assertTrue(false, "Opening observation window must auto-select a playable Speaki")
            return
        }
        assertTrue(validIds.contains(initialId) && initialId != npc.id && initialId != dying.id, "Auto-selected target must be a living playable Speaki")

        // 55秒ではまだ切り替わらない
        stepWorld(world, seconds: 55.0)
        assertTrue(world.highlightedCharId == initialId, "Observation target must NOT switch before 60s")

        // 累計61秒で別の生存プレイアブルへ切り替わる（DeathWimple 孵化の BabySpeaki も正当な生存プレイアブル）
        stepWorld(world, seconds: 6.0)
        guard let rotatedId = world.highlightedCharId else {
            assertTrue(false, "Rotated observation target must not be nil")
            return
        }
        let livingPlayableIds1 = Set(world.characters.filter { $0.kind.isPlayable && $0.state != .dying && !$0.isPendingDeletion }.map(\.id))
        assertTrue(livingPlayableIds1.contains(rotatedId) && rotatedId != initialId, "Observation target must switch to a different living playable Speaki at 60s (prev=\(initialId), cur=\(rotatedId))")

        // 手動選択時はタイマーリセットされ、再び55秒は維持・61秒で切替
        let manualId = (rotatedId == s1.id) ? s2.id : s1.id
        world.toggleHighlight(id: manualId)
        assertTrue(world.highlightedCharId == manualId, "Manual toggleHighlight must set target")
        stepWorld(world, seconds: 55.0)
        assertTrue(world.highlightedCharId == manualId, "Manual target must hold for 55s after timer reset")
        stepWorld(world, seconds: 6.0)
        let livingPlayableIds2 = Set(world.characters.filter { $0.kind.isPlayable && $0.state != .dying && !$0.isPendingDeletion }.map(\.id))
        assertTrue(world.highlightedCharId != manualId && livingPlayableIds2.contains(world.highlightedCharId ?? -1), "Target must rotate away from manual target after 60s")

        // ウィンドウを閉じている間は切り替わらない
        let closedId = world.highlightedCharId
        world.setObservationWindowOpen(false)
        stepWorld(world, seconds: 70.0)
        assertTrue(world.highlightedCharId == closedId, "Observation target must NOT rotate while window is closed")
    }
    print("✓ [22/23] Observation window 60s random auto-rotation passed")

    // 23. 慟哭.mp3 連続ループ再生（空腹度<2 または 好感度<-48 でループ開始、条件解除または死亡で停止）
    do {
        // (a) 空腹度 < 2 で連続ループし、境界回復（>= 2.0）で即停止・再悪化で再開
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            world.setActiveMitigationLevel(id: "hungerDecay", level: 4)
            let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0.0, hunger: 2.1)!
            s.state = .idle
            stepWorld(world, seconds: 1.0) // 0.1667/s 減衰 -> 約 1.93 (< 2.0)
            assertTrue(s.state != .dying, "Speaki must still be alive when hunger crosses < 2 (hunger=\(s.stats.hunger))")
            assertTrue(s.isCriticalWailing, "isCriticalWailing must be true when hunger < 2")
            assertTrue(audio.playedSequences.filter { $0.files == ["慟哭.mp3"] && $0.loop == true }.count == 1, "Hunger < 2 must start looping 慟哭.mp3 once")
            guard let h1 = s.criticalWailVoice else {
                assertTrue(false, "criticalWailVoice handle must be retained while wailing")
                return
            }

            // 継続中（0 < hunger < 2）は終了も再起動もせず単一ループを維持
            stepWorld(world, seconds: 3.0)
            assertTrue(s.stats.hunger > 0.0 && s.stats.hunger < 2.0, "Hunger should remain in (0, 2) during sustained loop check (got \(s.stats.hunger))")
            assertTrue(!h1.isEnded && s.isCriticalWailing, "Critical wail handle must stay active continuously while hunger < 2")
            assertTrue(audio.playedSequences.filter { $0.files == ["慟哭.mp3"] && $0.loop == true }.count == 1, "Looping wail must not respawn while already active")

            // 2.0 以上へ回復すると即座に停止（0.1s 減衰後も >= 2.0 を維持する 2.05 で検証）
            s.stats.hunger = 2.05
            stepWorld(world, seconds: 0.1)
            assertTrue(h1.isEnded && !s.isCriticalWailing && s.criticalWailVoice == nil, "Recovering hunger to >= 2.0 must stop looping wail immediately")

            // 再度 < 2.0 になると新しくループ開始
            s.stats.hunger = 1.5
            stepWorld(world, seconds: 0.1)
            let restartedCount = audio.playedSequences.filter { $0.files == ["慟哭.mp3"] && $0.loop == true }.count
            assertTrue(restartedCount == 2 && s.isCriticalWailing, "Dropping hunger < 2.0 again must restart looping wail (got \(restartedCount))")
        }

        // (b) 空腹度 < 2 のループ再生は餓死（.dying）で即座に停止し、再再生されない
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0.0, hunger: 2.2)!
            s.state = .idle
            stepWorld(world, seconds: 0.6)
            assertTrue(s.state != .dying && s.isCriticalWailing, "Speaki must be wailing before starvation death")
            guard let h = s.criticalWailVoice else {
                assertTrue(false, "Expected active critical wail handle")
                return
            }

            stepWorld(world, seconds: 5.0)
            let wailsAfterDeath = audio.playedSequences.filter { $0.files == ["慟哭.mp3"] && $0.loop == true }.count
            assertTrue(s.state == .dying || s.isPendingDeletion || world.characters.isEmpty, "Speaki must starve to death")
            assertTrue(h.isEnded && !s.isCriticalWailing && s.criticalWailVoice == nil, "Starvation death must stop critical wail immediately")
            assertTrue(wailsAfterDeath == 1, "Starvation death must NOT start another wail loop (got \(wailsAfterDeath))")
        }

        // (c) 好感度 < -48 のループ再生：絶望死で即停止（大人）、境界 -48.0 回復で即停止（BabySpeaki）
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: -47.0, hunger: 80.0)!
            s.state = .idle
            world.input.handlePointerDown(x: s.pos.x, y: s.pos.y - 20)
            world.input.handlePointerUp()
            stepWorld(world, seconds: 0.6) // -47.0 - 2.5*0.6 = -48.5
            assertTrue(s.state != .dying, "Speaki must still be alive at friendship ~ -48.5 (got \(s.stats.friendship))")
            assertTrue(s.isCriticalWailing, "Friendship < -48 must start looping wail")
            guard let h = s.criticalWailVoice else {
                assertTrue(false, "Expected active critical wail handle for adult friendship")
                return
            }

            stepWorld(world, seconds: 2.0)
            let wailsEnd = audio.playedSequences.filter { $0.files == ["慟哭.mp3"] && $0.loop == true }.count
            assertTrue(s.state == .dying, "Speaki must enter .dying after reaching despair threshold")
            assertTrue(h.isEnded && !s.isCriticalWailing && s.criticalWailVoice == nil, "Despair death must stop critical wail immediately")
            assertTrue(wailsEnd == 1, "Despair death must NOT start another wail loop (got \(wailsEnd))")
        }
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let baby = world.spawnCharacter(kindRaw: "baby", x: 400, y: 400, friendship: -47.0, hunger: 0.0)!
            baby.state = .idle
            baby.stats.addMoodModifier(source: "slap", ratePerSec: GameConstants.slapMoodRate, durationSec: GameConstants.slapMoodDurationSec, minFriendship: GameConstants.friendshipMin)
            stepWorld(world, seconds: 0.6)
            assertTrue(baby.state != .dying && baby.isCriticalWailing, "BabySpeaki friendship < -48 must start looping wail")
            guard let hb = baby.criticalWailVoice else {
                assertTrue(false, "Expected active critical wail handle for baby")
                return
            }
            baby.stats.friendship = -48.0
            baby.stats.moodModifiers.removeAll()
            stepWorld(world, seconds: 0.1)
            assertTrue(hb.isEnded && !baby.isCriticalWailing && baby.criticalWailVoice == nil, "Recovering BabySpeaki friendship to -48.0 must stop looping wail immediately")
        }

        // (d) OR 条件：片方だけ解除されても継続し、両方解除されて初めて停止
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            world.setActiveMitigationLevel(id: "hungerDecay", level: 4)
            let s = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: -48.5, hunger: 1.5)!
            s.state = .idle
            stepWorld(world, seconds: 0.1)
            assertTrue(s.state != .dying && s.isCriticalWailing, "Both conditions met must start wail")
            guard let h = s.criticalWailVoice else {
                assertTrue(false, "Expected active wail handle for OR check")
                return
            }
            s.stats.hunger = 50.0
            stepWorld(world, seconds: 0.1)
            assertTrue(!h.isEnded && s.isCriticalWailing, "Clearing only hunger while friendship < -48 must keep wailing")
            s.stats.friendship = -48.0
            stepWorld(world, seconds: 0.1)
            assertTrue(h.isEnded && !s.isCriticalWailing && s.criticalWailVoice == nil, "Clearing both hunger and friendship must stop wailing")
        }

        // (e) NPC は対象外
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let npc = world.spawnCharacter(kindRaw: "uninse", x: 400, y: 400)!
            npc.stats.hunger = 0.0
            npc.stats.friendship = -50.0
            stepWorld(world, seconds: 1.0)
            let npcWails = audio.playedSequences.filter { $0.files == ["慟哭.mp3"] }.count
            assertTrue(npcWails == 0 && !npc.isCriticalWailing, "NPC must NEVER trigger critical wail (got \(npcWails))")
        }

        // (f) 実 AVAudioService で loop: true の 慟哭.mp3 が stop() 後にチャンネルリーク 0 であること
        do {
            let assetsURL = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/assets", isDirectory: true)
            let realAudio = AVAudioService(resourcesBaseURL: assetsURL)
            realAudio.isAudioEnabled = true
            let loopHandle = realAudio.playSequence(["慟哭.mp3"], pitch: 1.0, loop: true)
            assertTrue(loopHandle != nil, "Real AVAudioService looping 慟哭.mp3 must start")
            usleep(40_000)
            loopHandle?.stop()
            usleep(40_000)
            assertTrue(realAudio.activeVoiceChannelCount == 0, "Stopping looping 慟哭.mp3 must release channel (got \(realAudio.activeVoiceChannelCount))")
        }
    }
    print("✓ [23/23] Looping critical wail (OR start, exact recovery stop, death stop, NPC excluded, AVAudioService release) passed")

    // 24. 08:19版連続押し出し復元・複数アイテム接近到達・消失音(ARC)回帰テスト
    do {
        // (a) 08:19仕様：通常フレームでも重なった .idle スピキは押し出し分離される（off では無効）
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            _ = world.setOverlapSettings(OverlapPreset.strict.settings)
            let a = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 10, hunger: 90)!
            let b = world.spawnCharacter(kindRaw: "speaki", x: 420, y: 400, friendship: 10, hunger: 90)!
            a.state = .idle; a.waitDurationMs = 99999.0
            b.state = .idle; b.waitDurationMs = 99999.0
            stepWorld(world, seconds: 0.5)
            assertTrue(a.pos.distance(to: b.pos) > 40.0, "Restored continuous push-out must separate overlapping idle Speakies (dist=\(a.pos.distance(to: b.pos)))")
        }
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            _ = world.setOverlapSettings(OverlapPreset.off.settings)
            let a = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 10, hunger: 90)!
            let b = world.spawnCharacter(kindRaw: "speaki", x: 420, y: 400, friendship: 10, hunger: 90)!
            a.state = .idle; a.waitDurationMs = 99999.0
            b.state = .idle; b.waitDurationMs = 99999.0
            stepWorld(world, seconds: 0.5)
            assertNear(a.pos.distance(to: b.pos), 20.0, tol: 0.001, "Overlap off preset must disable push-out")
        }

        // (d) Bug 1 回帰：同一アイテム接近中の複数スピキが押し出し下でも確実にアイテム獲得＆消失音再生
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            _ = world.setOverlapSettings(OverlapPreset.strict.settings)
            let s1 = world.spawnCharacter(kindRaw: "speaki", x: 320, y: 400, friendship: 10, hunger: 50.0)!
            let s2 = world.spawnCharacter(kindRaw: "speaki", x: 340, y: 408, friendship: 10, hunger: 50.0)!
            let s3 = world.spawnCharacter(kindRaw: "speaki", x: 360, y: 394, friendship: 10, hunger: 50.0)!
            do {
                _ = world.items.addItem(id: "Candy", x: 520, y: 400)
            }
            stepWorld(world, seconds: 3.5)
            assertTrue(world.items.placedItems.isEmpty, "Candy must be consumed even when 3 Speakies collide approaching it")
            assertTrue([s1, s2, s3].contains(where: { $0.stats.hunger > 50.0 }), "At least one Speaki must eat the Candy")
            let missingCount = audio.playedSounds.filter { $0.fileName == "スピキガドコジャ.mp3" }.count
            assertTrue(missingCount == 1, "Remaining Speakies must play スピキガドコジャ.mp3 once (got \(missingCount))")
        }
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            _ = world.setOverlapSettings(OverlapPreset.strict.settings)
            var cfg = world.playtestConfig
            cfg.permanentItemMaxUses = 0
            cfg.itemBoredomCooldownSec = 30.0
            _ = world.setPlaytestConfig(cfg)
            let s1 = world.spawnCharacter(kindRaw: "speaki", x: 340, y: 400, friendship: 10, hunger: 80.0)!
            let s2 = world.spawnCharacter(kindRaw: "speaki", x: 355, y: 405, friendship: 10, hunger: 80.0)!
            let pumpkinUUID: UUID
            do {
                pumpkinUUID = world.items.addItem(id: "ToyPumpkin", x: 520, y: 400)!.uuid
            }
            stepWorld(world, seconds: 4.0)
            assertTrue(s1.itemBoredomRemainingMs[pumpkinUUID] != nil, "Speaki 1 must reach and interact with reusable ToyPumpkin")
            assertTrue(s2.itemBoredomRemainingMs[pumpkinUUID] != nil, "Speaki 2 must deflect around Speaki 1 and interact with ToyPumpkin")
        }

        // (e) Bug 2 回帰：外部強参照なしでアイテム削除しても ARC 解放されず スピキガドコジャ.mp3 が鳴る
        do {
            let (world, audio) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let s = world.spawnCharacter(kindRaw: "speaki", x: 300, y: 400, friendship: 10, hunger: 50.0)!
            do {
                _ = world.items.addItem(id: "Candy", x: 520, y: 400)
            }
            stepWorld(world, seconds: 0.2)
            assertTrue(s.state == .itemApproaching, "Speaki must be approaching Candy")
            let removed = world.items.removeItemAt(x: 520, y: 400)
            assertTrue(removed && world.items.placedItems.isEmpty, "Candy must be removed by right-click simulation")
            stepWorld(world, seconds: 0.2)
            let missingBeforeArrival = audio.playedSounds.filter { $0.fileName == "スピキガドコジャ.mp3" }.count
            assertTrue(s.state == .itemApproaching && missingBeforeArrival == 0, "Speaki must keep walking to missing spot before playing sound (state=\(s.state), count=\(missingBeforeArrival))")
            var reachedMissingAction = false
            for _ in 0..<100 {
                world.step(dtMs: 50.0)
                if s.state == .itemAction {
                    reachedMissingAction = true
                    break
                }
            }
            let missingCount = audio.playedSounds.filter { $0.fileName == "スピキガドコジャ.mp3" }.count
            assertTrue(reachedMissingAction, "Speaki must enter missing-item .itemAction after arrival (got \(s.state))")
            assertTrue(missingCount == 1, "スピキガドコジャ.mp3 must play once without external strong ref (got \(missingCount))")
        }
        // DeathWimple 孵化時も activeItem 強参照により即座に哀悼終了すること
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let mourner = world.spawnCharacter(kindRaw: "speaki", x: 380, y: 400, friendship: 10, hunger: 80.0)!
            do {
                _ = world.items.addItem(id: "DeathWimple", x: 410, y: 400)
            }
            var reachedMourning = false
            for _ in 0..<60 {
                world.step(dtMs: 50.0)
                if mourner.state == .itemAction && mourner.currentAction == "DeathWimple" && mourner.activeItem != nil {
                    reachedMourning = true
                    break
                }
            }
            assertTrue(reachedMourning, "Mourner must hold activeItem for DeathWimple (state=\(mourner.state))")
            world.items.placedItems[0].elapsedMs = 14990.0
            world.step(dtMs: 50.0) // 孵化（placedItems から削除）
            assertTrue(world.items.placedItems.isEmpty, "DeathWimple must hatch and leave placedItems")
            world.step(dtMs: 50.0) // 次フレームで deathWimpleHatched 検出
            assertTrue(mourner.state != .itemAction, "Mourner must exit DeathWimple mourning immediately upon hatch (got \(mourner.state))")
        }
    }
    print("✓ [24/25] Restored 08:19 continuous push-out, multi-Speaki item approach & ARC missing-item sound passed")

    // 25. DeathWimple 右クリック悲しみ解除・変化時間連動・餌反応範囲・プラ探索画面外退出
    do {
        // (a) DeathWimple 右クリック削除で悲しみ状態（moodModifier & 😢）が即解除される
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            var cfg = world.playtestConfig
            cfg.griefShockEnabled = true
            cfg.griefShockRadius = 450.0
            cfg.griefSadDurationSec = 20.0
            _ = world.setPlaytestConfig(cfg)

            _ = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 0.01)!
            let bystander = world.spawnCharacter(kindRaw: "speaki", x: 700, y: 400, friendship: 10.0, hunger: 80.0)!
            bystander.state = .idle; bystander.waitDurationMs = 99999.0
            stepWorld(world, seconds: 3.2)
            guard let dw = world.items.placedItems.first(where: { $0.id == "DeathWimple" }) else {
                assertTrue(false, "DeathWimple must spawn after dying completes")
                return
            }
            assertNear(bystander.stats.mood, -1.0, tol: 0.05, "Bystander must still be grieving before DeathWimple removal")
            assertTrue(bystander.emojiOverlay == "😢", "Bystander must still show crying emoji before DeathWimple removal")

            let removed = world.items.removeItemAt(x: dw.pos.x, y: dw.pos.y)
            assertTrue(removed, "Right-click must remove DeathWimple")
            assertNear(bystander.stats.mood, -0.5, tol: 0.05, "Removing DeathWimple must restore baseline mood -0.5 immediately (got \(bystander.stats.mood))")
            assertTrue(bystander.emojiOverlay == nil, "Removing DeathWimple must clear crying emoji immediately")
        }

        // (b) DeathWimple の赤ちゃん変化時間が griefSadDurationSec と一致する
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            var cfg = world.playtestConfig
            cfg.griefSadDurationSec = 5.0
            _ = world.setPlaytestConfig(cfg)
            _ = world.items.addItem(id: "DeathWimple", x: 500, y: 400)
            stepWorld(world, seconds: 4.5)
            assertTrue(world.items.placedItems.contains(where: { $0.id == "DeathWimple" }), "DeathWimple must remain unhatched at 4.5s when duration=5s")
            stepWorld(world, seconds: 0.7)
            assertTrue(!world.items.placedItems.contains(where: { $0.id == "DeathWimple" }) && world.characters.contains(where: { $0.kind == .baby }), "DeathWimple must hatch into BabySpeaki by 5.2s")
        }
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            var cfg = world.playtestConfig
            cfg.griefSadDurationSec = 20.0
            _ = world.setPlaytestConfig(cfg)
            _ = world.items.addItem(id: "DeathWimple", x: 500, y: 400)
            stepWorld(world, seconds: 12.0)
            assertTrue(world.items.placedItems.contains(where: { $0.id == "DeathWimple" }), "DeathWimple must stay unhatched past 12s when duration=20s")
            stepWorld(world, seconds: 8.2)
            assertTrue(!world.items.placedItems.contains(where: { $0.id == "DeathWimple" }) && world.characters.contains(where: { $0.kind == .baby }), "DeathWimple must hatch into BabySpeaki by 20.2s")
        }

        // (c) foodReactionRadius スライダ（px）で餌反応範囲を制御できる
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            var cfg = world.playtestConfig
            cfg.foodReactionRadius = 200.0
            _ = world.setPlaytestConfig(cfg)
            let s = world.spawnCharacter(kindRaw: "speaki", x: 200, y: 400, friendship: 10, hunger: 50.0)!
            s.state = .idle; s.waitDurationMs = 99999.0
            _ = world.items.addItem(id: "Candy", x: 500, y: 400) // dist = 300 > 200
            assertTrue(s.state != .itemApproaching, "Speaki must NOT react to Candy outside foodReactionRadius=200")
            assertTrue(s.findNearbyFood(world: world) == nil, "findNearbyFood must return nil when Candy is outside 200px")

            cfg.foodReactionRadius = 400.0
            _ = world.setPlaytestConfig(cfg)
            assertTrue(s.findNearbyFood(world: world) != nil, "findNearbyFood must detect Candy inside 400px")
            world.items.itemCooldownsRemainingMs.removeAll()
            _ = world.items.addItem(id: "Candy", x: 500, y: 420)
            assertTrue(s.state == .itemApproaching, "Newly placed Candy inside 400px must attract Speaki")
        }

        // (d) プラスチック探索（giftLeaving）は描画範囲外へ完全に退出してから giftSearching に入る
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            _ = world.setSpeakiScale(3.0) // scaledSize = 480 -> halfWidth = 240
            let s = world.spawnCharacter(kindRaw: "speaki", x: 200, y: 400, friendship: 40, hunger: 90.0)!
            s.transition(to: .giftLeaving, world: world)
            assertTrue(s.targetPos.x <= -240.0, "giftLeaving target must exit completely offscreen (got \(s.targetPos.x))")
            var reachedSearching = false
            for _ in 0..<120 {
                world.step(dtMs: 50.0)
                if s.state == .giftSearching {
                    reachedSearching = true
                    break
                }
            }
            assertTrue(reachedSearching, "Large Speaki must reach .giftSearching")
            assertTrue(s.pos.x <= -240.0, "Speaki must be completely offscreen when entering .giftSearching (got \(s.pos.x))")
        }

        // (e) 密集した4体のスピキが DeathWimple を重ならず外周リングで囲み、右クリック削除で悲しみが解除される
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            var cfg = world.playtestConfig
            cfg.griefShockEnabled = true
            cfg.griefShockRadius = 450.0
            cfg.griefSadDurationSec = 20.0
            _ = world.setPlaytestConfig(cfg)

            let victim = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 0, hunger: 0.01)!
            stepWorld(world, seconds: 3.1)
            guard let dw = world.items.placedItems.first(where: { $0.id == "DeathWimple" }) else {
                assertTrue(false, "DeathWimple must spawn after victim dies")
                return
            }
            assertTrue(!world.characters.contains(where: { $0 === victim }), "Victim must be removed after dying")

            // 既に悲しみ状態の密集4体を配置するため、一度クリアしてから再検証用に DeathWimple を置いて密集配置
            _ = world.items.removeItem(dw)
            let m1 = world.spawnCharacter(kindRaw: "speaki", x: 392, y: 400, friendship: 10, hunger: 80)!
            let m2 = world.spawnCharacter(kindRaw: "speaki", x: 408, y: 400, friendship: 10, hunger: 80)!
            let m3 = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 392, friendship: 10, hunger: 80)!
            let m4 = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 408, friendship: 10, hunger: 80)!
            let mourners = [m1, m2, m3, m4]
            for m in mourners { m.state = .idle; m.waitDurationMs = 99999.0 }
            let placedDW = world.items.addItem(id: "DeathWimple", x: 400, y: 400)!
            placedDW.sourceCharId = 9999
            for m in mourners {
                m.emojiOverlay = "😢"
                m.emojiRemainingMs = 20000.0
                m.stats.addMoodModifier(source: "ally_death_9999", ratePerSec: GameConstants.allyDeathMoodRate, durationSec: 20.0)
                m.refreshMoodNow(world: world)
            }

            stepWorld(world, seconds: 2.5)
            for m in mourners {
                let minExpected = ItemSystem.deathWimpleRingRadius(for: m, item: placedDW) - 20.0
                let d = m.pos.distance(to: placedDW.pos)
                assertTrue(d >= minExpected, "Mourner \(m.id) must stand outside DeathWimple ring (dist=\(d), min=\(minExpected))")
                if abs(placedDW.pos.x - m.pos.x) > 1.0 && m.state == .itemAction {
                    assertTrue(m.facingLeft == (placedDW.pos.x < m.pos.x), "Mourner \(m.id) must face inward toward DeathWimple")
                }
            }
            // 互いに別スロットへ配置されていること
            var minPairDist = Double.greatestFiniteMagnitude
            for i in 0..<(mourners.count - 1) {
                for j in (i + 1)..<mourners.count {
                    minPairDist = min(minPairDist, mourners[i].pos.distance(to: mourners[j].pos))
                }
            }
            assertTrue(minPairDist >= 100.0, "4 mourners must spread around DeathWimple without clumping (minPairDist=\(minPairDist))")

            world.input.handleRightClick(x: 400, y: 400)
            assertTrue(!world.items.placedItems.contains(where: { $0.id == "DeathWimple" }), "Right-click at (400, 400) must remove DeathWimple")
            for m in mourners {
                assertTrue(m.emojiOverlay == nil, "Removing DeathWimple must clear grief emoji on mourner \(m.id)")
            }
        }

        // (f) スピキが DeathWimple の真上に重なっていても（ドラッグ中など）右クリック削除が優先される
        do {
            let (world, _) = makeTestWorld(catalog: catalog)
            _ = world.social.setChatFrequency(0.0)
            let dw = world.items.addItem(id: "DeathWimple", x: 400, y: 400)!
            dw.sourceCharId = 7777
            let blocker = world.spawnCharacter(kindRaw: "speaki", x: 400, y: 400, friendship: 10, hunger: 80)!
            blocker.isMovingByDrag = true
            blocker.isInteracting = true
            blocker.emojiOverlay = "😢"
            blocker.emojiRemainingMs = 20000.0
            blocker.stats.addMoodModifier(source: "ally_death_7777", ratePerSec: GameConstants.allyDeathMoodRate, durationSec: 20.0)
            blocker.refreshMoodNow(world: world)

            world.input.handleRightClick(x: 400, y: 400)
            assertTrue(!world.items.placedItems.contains(where: { $0.id == "DeathWimple" }), "Right-click must prioritize DeathWimple even when a Speaki overlaps it")
            assertTrue(blocker.emojiOverlay == nil, "Prioritized DeathWimple deletion must clear grief sadness")
        }
    }
    print("✓ [25/25] DeathWimple grief clear/duration sync, foodReactionRadius & offscreen gift exit passed")

    print("\n🎉 ALL 25 HEADLESS NATIVE VERIFICATION SUITES PASSED!")
}

try runAllTests()
