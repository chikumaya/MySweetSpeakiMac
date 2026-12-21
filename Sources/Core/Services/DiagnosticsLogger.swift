import Foundation
import Darwin

/// ソークテスト（長時間稼働）向けの軽量 JSONL 診断ロガー
/// 60秒ごとのハートビートと、スタック復旧・死亡・NPC帰宅・保存/音声エラーを自動ローテーション付きで記録する。
public final class DiagnosticsLogger {
    public let logFileURL: URL
    public let enabled: Bool
    public let maxFileBytes: Int
    public let heartbeatIntervalMs: Double

    private let queue = DispatchQueue(label: "com.mysweetspeaki.diagnostics", qos: .utility)
    private let stateLock = NSLock()
    private let startedAt = Date()
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    // ウィンドウ内テレメトリ集計
    private var heartbeatElapsedMs: Double = 0
    private var frameCount: Int = 0
    private var totalDtMs: Double = 0
    private var maxDtMs: Double = 0
    private var slowFramesOver50ms: Int = 0
    private var latestSKNodeCount: Int = 0
    private var latestSKCharNodeCount: Int = 0
    private var latestSKItemNodeCount: Int = 0
    private var stuckRecoveriesWindow: Int = 0
    private var saveErrorsWindow: Int = 0
    private var audioErrorsWindow: Int = 0

    public init(
        logFileURL: URL? = nil,
        enabled: Bool = true,
        maxFileBytes: Int = 512 * 1024,
        heartbeatIntervalMs: Double = 60_000.0
    ) {
        self.logFileURL = logFileURL ?? Self.defaultLogFileURL()
        self.enabled = enabled
        self.maxFileBytes = max(256, maxFileBytes)
        self.heartbeatIntervalMs = max(10.0, heartbeatIntervalMs)
    }

    public static func defaultLogFileURL() -> URL {
        let fm = FileManager.default
        let bundleParent = Bundle.main.bundleURL.deletingLastPathComponent()
        if fm.fileExists(atPath: bundleParent.appendingPathComponent("Package.swift").path) {
            return bundleParent
                .appendingPathComponent(".diagnostics", isDirectory: true)
                .appendingPathComponent("diagnostics.jsonl")
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Package.swift").path) {
            return cwd
                .appendingPathComponent(".diagnostics", isDirectory: true)
                .appendingPathComponent("diagnostics.jsonl")
        }
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("MySweetSpeaki", isDirectory: true)
            .appendingPathComponent("diagnostics.jsonl")
    }

    public static func currentRSSMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return -1.0 }
        let mb = Double(info.resident_size) / (1024.0 * 1024.0)
        return (mb * 100.0).rounded() / 100.0
    }

    private func round2(_ v: Double) -> Double {
        v.isFinite ? (v * 100.0).rounded() / 100.0 : 0.0
    }

    private func nowISO() -> String {
        isoFormatter.string(from: Date())
    }

    private func uptimeSec() -> Double {
        round2(Date().timeIntervalSince(startedAt))
    }

    public func recordFrame(dtMs: Double, skNodeCount: Int, skCharNodeCount: Int, skItemNodeCount: Int) {
        guard enabled else { return }
        let safeDt = dtMs.isFinite ? max(0.0, dtMs) : 0.0
        stateLock.lock()
        frameCount += 1
        totalDtMs += safeDt
        if safeDt > maxDtMs { maxDtMs = safeDt }
        if safeDt > 50.0 { slowFramesOver50ms += 1 }
        latestSKNodeCount = skNodeCount
        latestSKCharNodeCount = skCharNodeCount
        latestSKItemNodeCount = skItemNodeCount
        stateLock.unlock()
    }

    public func update(dtMs: Double, world: GameWorld) {
        guard enabled, dtMs > 0 else { return }
        var shouldEmit = false
        var frames = 0
        var avgDt = 0.0
        var peakDt = 0.0
        var slowFrames = 0
        var skNodes = 0
        var skChars = 0
        var skItems = 0
        var stuckWin = 0
        var saveErrWin = 0
        var audioErrWin = 0

        stateLock.lock()
        heartbeatElapsedMs += dtMs
        if heartbeatElapsedMs >= heartbeatIntervalMs {
            heartbeatElapsedMs = heartbeatElapsedMs.truncatingRemainder(dividingBy: heartbeatIntervalMs)
            shouldEmit = true
            frames = frameCount
            avgDt = frames > 0 ? totalDtMs / Double(frames) : 0.0
            peakDt = maxDtMs
            slowFrames = slowFramesOver50ms
            skNodes = latestSKNodeCount
            skChars = latestSKCharNodeCount
            skItems = latestSKItemNodeCount
            stuckWin = stuckRecoveriesWindow
            saveErrWin = saveErrorsWindow
            audioErrWin = audioErrorsWindow

            frameCount = 0
            totalDtMs = 0
            maxDtMs = 0
            slowFramesOver50ms = 0
            stuckRecoveriesWindow = 0
            saveErrorsWindow = 0
            audioErrorsWindow = 0
        }
        stateLock.unlock()

        guard shouldEmit else { return }

        let playables = world.characters.filter { $0.kind.isPlayable }
        let npcs = world.characters.filter { !$0.kind.isPlayable }
        var stateCounts: [String: Int] = [:]
        var sumH = 0.0, minH = 100.0
        var sumF = 0.0, minF = 50.0
        var sumM = 0.0, minM = 50.0
        for p in playables {
            stateCounts[p.state.rawValue, default: 0] += 1
            sumH += p.stats.hunger; if p.stats.hunger < minH { minH = p.stats.hunger }
            sumF += p.stats.friendship; if p.stats.friendship < minF { minF = p.stats.friendship }
            sumM += p.stats.mood; if p.stats.mood < minM { minM = p.stats.mood }
        }
        let pCount = playables.count
        let event = HeartbeatEvent(
            type: "heartbeat",
            ts: nowISO(),
            pid: Int(ProcessInfo.processInfo.processIdentifier),
            uptimeSec: uptimeSec(),
            rssMB: Self.currentRSSMB(),
            isGameStarted: world.isGameStarted,
            gameMode: world.gameMode.rawValue,
            playableCount: pCount,
            npcCount: npcs.count,
            itemCount: world.items.placedItems.count,
            skNodeCount: skNodes,
            skCharNodeCount: skChars,
            skItemNodeCount: skItems,
            frames: frames,
            avgDtMs: round2(avgDt),
            maxDtMs: round2(peakDt),
            slowFramesOver50ms: slowFrames,
            avgHunger: round2(pCount > 0 ? sumH / Double(pCount) : 0.0),
            minHunger: round2(pCount > 0 ? minH : 0.0),
            avgFriendship: round2(pCount > 0 ? sumF / Double(pCount) : 0.0),
            minFriendship: round2(pCount > 0 ? minF : 0.0),
            avgMood: round2(pCount > 0 ? sumM / Double(pCount) : 0.0),
            minMood: round2(pCount > 0 ? minM : 0.0),
            stateCounts: stateCounts,
            totalDeathCount: world.totalDeathCount,
            plastics: world.plastics,
            happiness: round2(world.happiness),
            stuckRecoveriesWindow: stuckWin,
            saveErrorsWindow: saveErrWin,
            audioErrorsWindow: audioErrWin
        )
        enqueueWrite(event)
    }

    public func logStartup(world: GameWorld) {
        guard enabled else { return }
        let event = StartupEvent(
            type: "startup",
            ts: nowISO(),
            pid: Int(ProcessInfo.processInfo.processIdentifier),
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            gameMode: world.gameMode.rawValue,
            isGameStarted: world.isGameStarted,
            playtestConfig: world.playtestConfig.sanitized()
        )
        enqueueWrite(event)
    }

    public func logStuckRecovery(character: CharacterEntity, reason: String) {
        guard enabled else { return }
        stateLock.lock()
        stuckRecoveriesWindow += 1
        stateLock.unlock()
        let event = StuckRecoveryEvent(
            type: "stuck_recovery",
            ts: nowISO(),
            id: character.id,
            name: character.name,
            state: character.state.rawValue,
            x: round2(character.pos.x),
            y: round2(character.pos.y),
            stuckMoveElapsedMs: round2(character.stuckMoveElapsedMs),
            stateElapsedMs: round2(character.stateElapsedMs),
            reason: reason
        )
        enqueueWrite(event)
    }

    public func logDeath(character: CharacterEntity, cause: String, totalDeathCount: Int) {
        guard enabled else { return }
        let event = DeathEvent(
            type: "death",
            ts: nowISO(),
            id: character.id,
            name: character.name,
            kind: character.characterType,
            cause: cause,
            hunger: round2(character.stats.hunger),
            friendship: round2(character.stats.friendship),
            mood: round2(character.stats.mood),
            totalDeathCount: totalDeathCount
        )
        enqueueWrite(event)
    }

    public func logNPCRetired(npcType: String, name: String, completedActions: Int, policy: String) {
        guard enabled else { return }
        let event = NPCRetiredEvent(
            type: "npc_retired",
            ts: nowISO(),
            npcType: npcType,
            name: name,
            completedActions: completedActions,
            policy: policy
        )
        enqueueWrite(event)
    }

    public func logSaveError(_ message: String) {
        guard enabled else { return }
        stateLock.lock()
        saveErrorsWindow += 1
        stateLock.unlock()
        let event = ErrorEvent(type: "save_error", ts: nowISO(), message: message)
        enqueueWrite(event)
    }

    public func logAudioError(_ message: String) {
        guard enabled else { return }
        stateLock.lock()
        audioErrorsWindow += 1
        stateLock.unlock()
        let event = ErrorEvent(type: "audio_error", ts: nowISO(), message: message)
        enqueueWrite(event)
    }

    public func logShutdown(world: GameWorld) {
        guard enabled else { return }
        let event = ShutdownEvent(
            type: "shutdown",
            ts: nowISO(),
            pid: Int(ProcessInfo.processInfo.processIdentifier),
            uptimeSec: uptimeSec(),
            rssMB: Self.currentRSSMB(),
            playableCount: world.characters.filter { $0.kind.isPlayable }.count,
            totalDeathCount: world.totalDeathCount
        )
        queue.sync {
            writeLineOnQueue(event)
        }
    }

    public func flushSync() {
        queue.sync {}
    }

    private func enqueueWrite<T: Encodable>(_ event: T) {
        queue.async { [weak self] in
            self?.writeLineOnQueue(event)
        }
    }

    private func writeLineOnQueue<T: Encodable>(_ event: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard var data = try? encoder.encode(event) else { return }
        data.append(0x0A) // '\n'

        let fm = FileManager.default
        let dir = logFileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        if let attrs = try? fm.attributesOfItem(atPath: logFileURL.path),
           let size = (attrs[.size] as? NSNumber)?.intValue,
           size >= maxFileBytes {
            let baseName = logFileURL.deletingPathExtension().lastPathComponent
            let ext = logFileURL.pathExtension
            let prevName = ext.isEmpty ? "\(baseName).prev" : "\(baseName).prev.\(ext)"
            let prevURL = dir.appendingPathComponent(prevName)
            try? fm.removeItem(at: prevURL)
            try? fm.moveItem(at: logFileURL, to: prevURL)
        }

        if fm.fileExists(atPath: logFileURL.path), let fh = try? FileHandle(forWritingTo: logFileURL) {
            defer { try? fh.close() }
            _ = try? fh.seekToEnd()
            try? fh.write(contentsOf: data)
        } else {
            try? data.write(to: logFileURL, options: .atomic)
        }
    }
}

private struct StartupEvent: Encodable {
    let type: String
    let ts: String
    let pid: Int
    let osVersion: String
    let gameMode: String
    let isGameStarted: Bool
    let playtestConfig: PlaytestConfig
}

private struct HeartbeatEvent: Encodable {
    let type: String
    let ts: String
    let pid: Int
    let uptimeSec: Double
    let rssMB: Double
    let isGameStarted: Bool
    let gameMode: String
    let playableCount: Int
    let npcCount: Int
    let itemCount: Int
    let skNodeCount: Int
    let skCharNodeCount: Int
    let skItemNodeCount: Int
    let frames: Int
    let avgDtMs: Double
    let maxDtMs: Double
    let slowFramesOver50ms: Int
    let avgHunger: Double
    let minHunger: Double
    let avgFriendship: Double
    let minFriendship: Double
    let avgMood: Double
    let minMood: Double
    let stateCounts: [String: Int]
    let totalDeathCount: Int
    let plastics: Int
    let happiness: Double
    let stuckRecoveriesWindow: Int
    let saveErrorsWindow: Int
    let audioErrorsWindow: Int
}

private struct StuckRecoveryEvent: Encodable {
    let type: String
    let ts: String
    let id: Int
    let name: String
    let state: String
    let x: Double
    let y: Double
    let stuckMoveElapsedMs: Double
    let stateElapsedMs: Double
    let reason: String
}

private struct DeathEvent: Encodable {
    let type: String
    let ts: String
    let id: Int
    let name: String
    let kind: String
    let cause: String
    let hunger: Double
    let friendship: Double
    let mood: Double
    let totalDeathCount: Int
}

private struct NPCRetiredEvent: Encodable {
    let type: String
    let ts: String
    let npcType: String
    let name: String
    let completedActions: Int
    let policy: String
}

private struct ErrorEvent: Encodable {
    let type: String
    let ts: String
    let message: String
}

private struct ShutdownEvent: Encodable {
    let type: String
    let ts: String
    let pid: Int
    let uptimeSec: Double
    let rssMB: Double
    let playableCount: Int
    let totalDeathCount: Int
}
