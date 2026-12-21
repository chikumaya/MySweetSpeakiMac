import Foundation
import AVFoundation

/// 再生中ボイスのハンドル（テストでモック可能にするためプロトコル化）
public protocol VoicePlaybackHandle: AnyObject {
    var isEnded: Bool { get }
    var durationSec: Double { get }
    var onEnded: (() -> Void)? { get set }
    func stop()
}

/// 音声再生サービスプロトコル
public protocol AudioPlaying: AnyObject {
    var isAudioEnabled: Bool { get set }
    var isContextSuspended: Bool { get }
    var bgmVolume: Double { get }
    var isBGMMuted: Bool { get }
    var voiceVolume: Double { get }
    var isVoiceMuted: Bool { get }

    func loadResources(catalog: GameCatalog)
    func startBGM()
    func stopBGM()
    @discardableResult func setBGMVolume(_ volume: Double, persist: Bool) -> Double
    @discardableResult func toggleBGMMute() -> Double
    @discardableResult func setVoiceVolume(_ volume: Double, persist: Bool) -> Double
    @discardableResult func toggleVoiceMute() -> Double

    @discardableResult
    func playSound(fileName: String, pitch: Double) -> VoicePlaybackHandle?

    @discardableResult
    func playSequence(_ fileNames: [String], pitch: Double, loop: Bool) -> VoicePlaybackHandle?
}

/// AVAudioEngine + AVAudioPlayer を使った低負荷ネイティブ音声サービス
public final class AVAudioService: AudioPlaying {
    public var isAudioEnabled: Bool = false
    public var isContextSuspended: Bool { false }
    public private(set) var bgmVolume: Double = 0.5
    public var isBGMMuted: Bool { bgmVolume <= 0.001 }
    public private(set) var voiceVolume: Double = 0.8
    public var isVoiceMuted: Bool { voiceVolume <= 0.001 }

    private static let bgmVolumeKey = "mysweetspeaki_bgm_volume"
    private static let voiceVolumeKey = "mysweetspeaki_voice_volume"
    private var lastNonZeroBGMVolume: Double = 0.5
    private var lastNonZeroVoiceVolume: Double = 0.8

    public let playerFormat = AVAudioFormat(standardFormatWithSampleRate: 44100.0, channels: 2)!

    private let engine = AVAudioEngine()
    private let voiceMixer = AVAudioMixerNode()
    private var bufferCache: [String: AVAudioPCMBuffer] = [:]
    private let cacheLock = NSLock()
    private var configObserver: NSObjectProtocol?

    // 軽量再生チャンネルプール（ノード大量生成によるリーク・負荷を防止）
    private final class AudioChannel {
        let player = AVAudioPlayerNode()
        let varispeed = AVAudioUnitVarispeed()
        var isBusy: Bool = false
        var currentHandle: AVVoiceHandle?
        var currentToken: UInt64 = 0
        var startedAt: CFAbsoluteTime = 0
    }

    private var channels: [AudioChannel] = []
    private let channelQueue = DispatchQueue(label: "com.mysweetspeaki.audio.channels")
    private var nextPlaybackToken: UInt64 = 0
    private var activeSequences: [ObjectIdentifier: SequenceVoiceHandle] = [:]
    private let sequenceLock = NSLock()
    private var bgmPlayer: AVAudioPlayer?
    private var shouldPlayBGM: Bool = false
    private let resourcesBaseURL: URL
    public var onAudioError: ((String) -> Void)?

    public var activeVoiceChannelCount: Int {
        channelQueue.sync {
            channels.reduce(0) { $0 + ($1.isBusy ? 1 : 0) }
        }
    }

    public var activeSequenceCount: Int {
        sequenceLock.lock()
        defer { sequenceLock.unlock() }
        return activeSequences.count
    }

    public final class AVVoiceHandle: VoicePlaybackHandle {
        private let lock = NSLock()
        private var _isEnded: Bool = false
        private var _onEnded: (() -> Void)?
        private var _stopAction: (() -> Void)?

        public var isEnded: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _isEnded
        }

        public let durationSec: Double

        public var onEnded: (() -> Void)? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _onEnded
            }
            set {
                lock.lock()
                if _isEnded {
                    _onEnded = nil
                    lock.unlock()
                    return
                }
                _onEnded = newValue
                lock.unlock()
            }
        }

        init(durationSec: Double) {
            self.durationSec = durationSec
        }

        fileprivate func setStopAction(_ action: @escaping () -> Void) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !_isEnded else { return false }
            _stopAction = action
            return true
        }

        fileprivate func markEnded(invokeCallback: Bool) {
            lock.lock()
            guard !_isEnded else {
                lock.unlock()
                return
            }
            _isEnded = true
            let cb = invokeCallback ? _onEnded : nil
            _onEnded = nil
            _stopAction = nil
            lock.unlock()
            cb?()
        }

        fileprivate func finishNaturally() {
            markEnded(invokeCallback: true)
        }

        public func stop() {
            lock.lock()
            guard !_isEnded else {
                lock.unlock()
                return
            }
            _isEnded = true
            _onEnded = nil
            let action = _stopAction
            _stopAction = nil
            lock.unlock()
            action?()
        }
    }

    public init(resourcesBaseURL: URL? = nil) {
        if let url = resourcesBaseURL {
            self.resourcesBaseURL = url
        } else if let bundled = Bundle.main.resourceURL?.appendingPathComponent("assets") {
            self.resourcesBaseURL = bundled
        } else {
            self.resourcesBaseURL = URL(fileURLWithPath: "/Users/voodoorage/.gemini/antigravity/scratch/MySweetSpeakiMac/Resources/assets")
        }

        self.bgmVolume = Self.loadSavedBGMVolume()
        self.lastNonZeroBGMVolume = self.bgmVolume > 0 ? self.bgmVolume : 0.5
        self.voiceVolume = Self.loadSavedVoiceVolume()
        self.lastNonZeroVoiceVolume = self.voiceVolume > 0 ? self.voiceVolume : 0.8
        setupEngine()
    }

    deinit {
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        stopBGM()
        engine.stop()
    }

    private func setupEngine() {
        let mainMixer = engine.mainMixerNode
        engine.attach(voiceMixer)
        engine.connect(voiceMixer, to: mainMixer, format: nil)
        voiceMixer.outputVolume = Float(voiceVolume)

        // 最大24同時発音チャンネルを事前確保（44.1kHz 2ch 固定で varispeed -> voiceMixer -> mainMixer へ接続）
        for _ in 0..<24 {
            let ch = AudioChannel()
            engine.attach(ch.player)
            engine.attach(ch.varispeed)
            engine.connect(ch.player, to: ch.varispeed, format: playerFormat)
            engine.connect(ch.varispeed, to: voiceMixer, format: nil)
            ch.player.volume = 0.6
            channels.append(ch)
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.channelQueue.async {
                if !self.engine.isRunning {
                    self.engine.prepare()
                    do {
                        try self.engine.start()
                    } catch {
                        self.onAudioError?("engine.start failed on config change: \(error.localizedDescription)")
                    }
                }
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            onAudioError?("engine.start failed on setup: \(error.localizedDescription)")
        }
    }

    private static func loadSavedBGMVolume() -> Double {
        guard let obj = UserDefaults.standard.object(forKey: bgmVolumeKey) as? NSNumber else {
            return 0.5
        }
        let v = obj.doubleValue
        guard v.isFinite else { return 0.5 }
        return min(1.0, max(0.0, v))
    }

    private static func loadSavedVoiceVolume() -> Double {
        guard let obj = UserDefaults.standard.object(forKey: voiceVolumeKey) as? NSNumber else {
            return 0.8
        }
        let v = obj.doubleValue
        guard v.isFinite else { return 0.8 }
        return min(1.0, max(0.0, v))
    }

    public func loadResources(catalog: GameCatalog) {
        let sounds = catalog.allSoundFiles()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            for file in sounds {
                _ = self.loadPCMBuffer(fileName: file)
            }
        }
    }

    public func decodedBufferFormat(fileName: String) -> AVAudioFormat? {
        loadPCMBuffer(fileName: fileName)?.format
    }

    private func loadPCMBuffer(fileName: String) -> AVAudioPCMBuffer? {
        cacheLock.lock()
        if let cached = bufferCache[fileName] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let url = resourcesBaseURL.appendingPathComponent("sounds").appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        do {
            let file = try AVAudioFile(forReading: url)
            let targetFormat = playerFormat
            let srcFormat = file.processingFormat
            let frameCount = AVAudioFrameCount(file.length)
            guard let srcBuffer = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: frameCount) else { return nil }
            try file.read(into: srcBuffer)

            let finalBuffer: AVAudioPCMBuffer
            if srcFormat.sampleRate == targetFormat.sampleRate &&
                srcFormat.channelCount == targetFormat.channelCount &&
                srcFormat.commonFormat == targetFormat.commonFormat &&
                !srcFormat.isInterleaved {
                finalBuffer = srcBuffer
            } else if let converter = AVAudioConverter(from: srcFormat, to: targetFormat) {
                let ratio = targetFormat.sampleRate / max(1, srcFormat.sampleRate)
                let outFrames = AVAudioFrameCount(ceil(Double(frameCount) * ratio)) + 64
                guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else { return nil }
                var error: NSError?
                var didProvide = false
                converter.convert(to: converted, error: &error) { _, outStatus in
                    if didProvide {
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    didProvide = true
                    outStatus.pointee = .haveData
                    return srcBuffer
                }
                finalBuffer = converted
            } else {
                finalBuffer = srcBuffer
            }

            cacheLock.lock()
            bufferCache[fileName] = finalBuffer
            cacheLock.unlock()
            return finalBuffer
        } catch {
            onAudioError?("loadPCMBuffer(\(fileName)) failed: \(error.localizedDescription)")
            return nil
        }
    }

    public func startBGM() {
        shouldPlayBGM = true
        if bgmPlayer == nil {
            let bgmURL = resourcesBaseURL.appendingPathComponent("music/he-jitsu-no-joh.mp3")
            if FileManager.default.fileExists(atPath: bgmURL.path),
               let player = try? AVAudioPlayer(contentsOf: bgmURL) {
                player.numberOfLoops = -1
                player.volume = Float(bgmVolume)
                player.prepareToPlay()
                bgmPlayer = player
            }
        }
        bgmPlayer?.volume = Float(bgmVolume)
        if bgmPlayer?.isPlaying == false {
            bgmPlayer?.play()
        }
    }

    public func stopBGM() {
        shouldPlayBGM = false
        bgmPlayer?.stop()
        bgmPlayer = nil
    }

    @discardableResult
    public func setBGMVolume(_ volume: Double, persist: Bool = true) -> Double {
        guard volume.isFinite else { return bgmVolume }
        let clamped = min(1.0, max(0.0, volume))
        bgmVolume = clamped
        if clamped > 0 { lastNonZeroBGMVolume = clamped }
        bgmPlayer?.volume = Float(clamped)
        if persist {
            UserDefaults.standard.set(clamped, forKey: Self.bgmVolumeKey)
        }
        return clamped
    }

    @discardableResult
    public func toggleBGMMute() -> Double {
        if isBGMMuted {
            return setBGMVolume(lastNonZeroBGMVolume > 0 ? lastNonZeroBGMVolume : 0.5, persist: true)
        }
        return setBGMVolume(0.0, persist: true)
    }

    @discardableResult
    public func setVoiceVolume(_ volume: Double, persist: Bool = true) -> Double {
        guard volume.isFinite else { return voiceVolume }
        let clamped = min(1.0, max(0.0, volume))
        voiceVolume = clamped
        if clamped > 0 { lastNonZeroVoiceVolume = clamped }
        voiceMixer.outputVolume = Float(clamped)
        if persist {
            UserDefaults.standard.set(clamped, forKey: Self.voiceVolumeKey)
        }
        return clamped
    }

    @discardableResult
    public func toggleVoiceMute() -> Double {
        if isVoiceMuted {
            return setVoiceVolume(lastNonZeroVoiceVolume > 0 ? lastNonZeroVoiceVolume : 0.8, persist: true)
        }
        return setVoiceVolume(0.0, persist: true)
    }

    @discardableResult
    public func playSound(fileName: String, pitch: Double = 1.0) -> VoicePlaybackHandle? {
        guard isAudioEnabled, !fileName.isEmpty else { return nil }
        guard let buffer = loadPCMBuffer(fileName: fileName) else { return nil }

        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                onAudioError?("engine.start failed in playSound: \(error.localizedDescription)")
            }
        }

        let safePitch = min(3.0, max(0.25, pitch.isFinite ? pitch : 1.0))
        let durationSec = Double(buffer.frameLength) / max(1.0, buffer.format.sampleRate)
        let handle = AVVoiceHandle(durationSec: durationSec)

        // handle を強参照で保持し、fire-and-forget 再生や直後の stop() でもチャンネルリークを起こさない
        channelQueue.async { [weak self] in
            guard let self, !handle.isEnded else { return }
            let channel = self.channels.first(where: { !$0.isBusy })
                ?? self.channels.min(by: { $0.startedAt < $1.startedAt })
            guard let channel else { return }

            if channel.isBusy {
                let previous = channel.currentHandle
                channel.currentHandle = nil
                channel.currentToken = 0
                previous?.markEnded(invokeCallback: false)
            }

            if channel.player.isPlaying {
                channel.player.stop()
            }
            channel.varispeed.rate = Float(safePitch)

            self.nextPlaybackToken &+= 1
            if self.nextPlaybackToken == 0 {
                self.nextPlaybackToken = 1
            }
            let token = self.nextPlaybackToken
            channel.currentToken = token
            channel.startedAt = CFAbsoluteTimeGetCurrent()
            channel.isBusy = true
            channel.currentHandle = handle

            let attached = handle.setStopAction { [weak self, weak channel] in
                guard let self else { return }
                self.channelQueue.async {
                    guard let channel, channel.currentToken == token else { return }
                    channel.player.stop()
                    channel.isBusy = false
                    channel.currentHandle = nil
                    channel.currentToken = 0
                }
            }
            guard attached else {
                channel.isBusy = false
                channel.currentHandle = nil
                channel.currentToken = 0
                return
            }

            channel.player.scheduleBuffer(
                buffer,
                at: nil,
                options: .interrupts,
                completionCallbackType: .dataPlayedBack
            ) { [weak self, weak channel] _ in
                guard let self else { return }
                self.channelQueue.async {
                    if let channel, channel.currentToken == token {
                        channel.isBusy = false
                        channel.currentHandle = nil
                        channel.currentToken = 0
                    }
                    DispatchQueue.main.async {
                        handle.finishNaturally()
                    }
                }
            }
            channel.player.play()
        }

        return handle
    }

    @discardableResult
    public func playSequence(_ fileNames: [String], pitch: Double = 1.0, loop: Bool = false) -> VoicePlaybackHandle? {
        guard isAudioEnabled, !fileNames.isEmpty else { return nil }
        guard let seq = SequenceVoiceHandle(audio: self, fileNames: fileNames, pitch: pitch, loop: loop) else {
            return nil
        }
        // 非ループの連続再生（死亡時の慟哭2回など）は呼び出し側がハンドルを手放しても完走させる
        if !loop && !seq.isEnded {
            let key = ObjectIdentifier(seq)
            sequenceLock.lock()
            activeSequences[key] = seq
            sequenceLock.unlock()
            seq.onRelease = { [weak self] in
                guard let self else { return }
                self.sequenceLock.lock()
                self.activeSequences.removeValue(forKey: key)
                self.sequenceLock.unlock()
            }
        }
        return seq
    }
}

/// 音声ファイル配列の連続・リピート再生を管理する合成ハンドル
public final class SequenceVoiceHandle: VoicePlaybackHandle {
    public private(set) var isEnded: Bool = false
    public private(set) var durationSec: Double = 0
    public var onEnded: (() -> Void)?
    internal var onRelease: (() -> Void)?

    private weak var audio: AudioPlaying?
    private let fileNames: [String]
    private let pitch: Double
    private let loop: Bool
    private var activeChild: VoicePlaybackHandle?

    public init?(audio: AudioPlaying, fileNames: [String], pitch: Double, loop: Bool) {
        guard !fileNames.isEmpty else { return nil }
        self.audio = audio
        self.fileNames = fileNames
        self.pitch = pitch
        self.loop = loop
        if !playIndex(0) {
            return nil
        }
    }

    @discardableResult
    private func playIndex(_ idx: Int) -> Bool {
        guard !isEnded, let audio else { return false }
        guard let child = audio.playSound(fileName: fileNames[idx], pitch: pitch) else {
            isEnded = true
            let release = onRelease
            onRelease = nil
            release?()
            return false
        }
        activeChild = child
        if idx == 0 && child.durationSec.isFinite {
            durationSec = child.durationSec
        }
        child.onEnded = { [weak self, weak child] in
            guard let self else { return }
            if self.activeChild === child {
                self.activeChild = nil
            }
            guard !self.isEnded else { return }
            let nextIdx = idx + 1
            if nextIdx < self.fileNames.count {
                _ = self.playIndex(nextIdx)
            } else if self.loop {
                _ = self.playIndex(0)
            } else {
                self.isEnded = true
                let cb = self.onEnded
                self.onEnded = nil
                let release = self.onRelease
                self.onRelease = nil
                cb?()
                release?()
            }
        }
        return true
    }

    public func stop() {
        guard !isEnded else { return }
        isEnded = true
        onEnded = nil
        let release = onRelease
        onRelease = nil
        let child = activeChild
        activeChild = nil
        child?.onEnded = nil
        child?.stop()
        release?()
    }
}
