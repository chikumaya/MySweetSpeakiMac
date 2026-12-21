import Foundation

public struct VisualDistortion: Equatable {
    public var translateX: Double = 0
    public var translateY: Double = 0
    public var scaleX: Double = 1.0
    public var scaleY: Double = 1.0
    public var skewX: Double = 0
    public var rotateXDeg: Double = 0
    public var rotateYDeg: Double = 0
    public var rotateZDeg: Double = 0
    public var bobOffsetY: Double = 0
    public var opacity: Double = 1.0
    public var hueRotateDeg: Double? = nil
    public var brightness: Double = 1.0
    public var saturate: Double = 1.0
    public var contrast: Double = 1.0

    public mutating func reset() {
        translateX = 0
        translateY = 0
        scaleX = 1.0
        scaleY = 1.0
        skewX = 0
        rotateXDeg = 0
        rotateYDeg = 0
        rotateZDeg = 0
        bobOffsetY = 0
        opacity = 1.0
        hueRotateDeg = nil
        brightness = 1.0
        saturate = 1.0
        contrast = 1.0
    }
}

/// CSS風のアニメ・歪み挙動（shake, pulse, swing, dance, hop, jump, ghost, glitch等）を Web 版準拠で計算するクラス
public final class MotionAnimator {
    public var motionType: String = "none"
    public private(set) var motionTimerMs: Double = 0
    public private(set) var distortion = VisualDistortion()
    public var targetPetSkewX: Double = 0
    public var targetPetRotateX: Double = 0
    public var targetPetScale: Double = 1.0
    public let bobPhaseOffset: Double = Double.random(in: 0...(Double.pi * 2))

    private var bobElapsedSec: Double
    private var glitchTx: Double = 0
    private var glitchSkewX: Double = 0
    private var jitterAccumMs: Double = 33.3
    private var jitterTx: Double = 0
    private var jitterTy: Double = 0
    private var jitterRotZ: Double = 0
    private var jitterScaleX: Double = 1.0
    private var jitterScaleY: Double = 1.0
    private var jitterHue: Double? = nil
    private var jitterGlitchBright: Double = 1.0
    private var jitterGlitchScaleX: Double = 1.0

    public init() {
        self.bobElapsedSec = Double.random(in: 0..<1.4)
    }

    public func setMotion(_ type: String?) {
        let next = type ?? "none"
        if next != motionType {
            motionType = next
            motionTimerMs = 0
        }
        distortion.hueRotateDeg = nil
        distortion.brightness = 1.0
        distortion.saturate = 1.0
        distortion.contrast = 1.0
        distortion.opacity = 1.0
        glitchTx = 0
        glitchSkewX = 0
        jitterAccumMs = 33.3
        jitterTx = 0
        jitterTy = 0
        jitterRotZ = 0
        jitterScaleX = 1.0
        jitterScaleY = 1.0
        jitterHue = nil
        jitterGlitchBright = 1.0
        jitterGlitchScaleX = 1.0
        targetPetSkewX = 0
        targetPetRotateX = 0
        targetPetScale = 1.0
    }

    public func resetTimer() {
        motionTimerMs = 0
    }

    private func resetTransformAndFilters() {
        distortion.translateX = 0
        distortion.translateY = 0
        distortion.scaleX = 1.0
        distortion.scaleY = 1.0
        distortion.skewX = 0
        distortion.rotateXDeg = 0
        distortion.rotateYDeg = 0
        distortion.rotateZDeg = 0
        distortion.opacity = 1.0
        distortion.hueRotateDeg = nil
        distortion.brightness = 1.0
        distortion.saturate = 1.0
        distortion.contrast = 1.0
    }

    public func update(
        dtMs: Double,
        state: CharacterState,
        isPetting: Bool,
        isFrozenSocialTurn: Bool,
        scaledSize: Double,
        facingLeft: Bool = true
    ) {
        // ボビング（Web 版 speakiBob: 1.4s周期、frozen と dying 以外は常時揺れる）
        if motionType != "frozen" && state != .dying {
            bobElapsedSec = (bobElapsedSec + max(0.0, dtMs) / 1000.0).truncatingRemainder(dividingBy: 1.4)
            let bobAmount = (scaledSize / 30.0).rounded()
            let phase = (bobElapsedSec / 1.4) * Double.pi * 2.0
            distortion.bobOffsetY = -((1.0 - cos(phase)) * 0.5) * bobAmount
        } else {
            distortion.bobOffsetY = 0
        }

        guard !isFrozenSocialTurn else { return }
        motionTimerMs += dtMs

        // ランダム振動系は ~30Hz (33.3ms) に正規化し、120Hz ProMotion 環境での過剰高速化を防ぐ
        jitterAccumMs += max(0.0, dtMs)
        let shouldStepJitter = jitterAccumMs >= 33.3
        if shouldStepJitter {
            jitterAccumMs = jitterAccumMs.truncatingRemainder(dividingBy: 33.3)
        }

        let frameUnits = max(0.0, dtMs) / 16.6667
        let decayFactor = pow(0.85, frameUnits)
        let lerpFactor = 1.0 - decayFactor

        if isPetting {
            distortion.skewX += (targetPetSkewX - distortion.skewX) * lerpFactor
            distortion.rotateXDeg += (targetPetRotateX - distortion.rotateXDeg) * lerpFactor
            distortion.scaleX += (targetPetScale - distortion.scaleX) * lerpFactor
            distortion.scaleY += (targetPetScale - distortion.scaleY) * lerpFactor
            distortion.hueRotateDeg = nil
            distortion.brightness = 1.0
            distortion.saturate = 1.0
            distortion.contrast = 1.0
            distortion.opacity = 1.0
            return
        }

        switch motionType {
        case "twitch":
            resetTransformAndFilters()
            let base = sin(motionTimerMs * 0.05)
            let mod = sin(motionTimerMs * 0.017)
            let noise = sin(motionTimerMs * 0.037) * 0.3
            let tw = base * (0.05 + abs(mod) * 0.15) + noise * 0.05
            distortion.scaleX = 1.0 + tw
            distortion.scaleY = 1.0 + tw

        case "pulse":
            resetTransformAndFilters()
            let t = motionTimerMs.truncatingRemainder(dividingBy: 1000.0) / 1000.0
            let amt: Double
            if t < 0.25 {
                amt = (t / 0.25) * 0.2
            } else if t < 0.5 {
                amt = (1.0 - (t - 0.25) / 0.25) * 0.2
            } else {
                amt = 0
            }
            distortion.scaleX = 1.0 + amt
            distortion.scaleY = 1.0 - amt

        case "vibrate":
            resetTransformAndFilters()
            if shouldStepJitter {
                jitterTx = Double.random(in: -3...3)
                jitterTy = Double.random(in: -3...3)
                jitterScaleX = 1.0 + Double.random(in: -0.025...0.025)
                jitterScaleY = 1.0 + Double.random(in: -0.025...0.025)
            }
            distortion.translateX = jitterTx
            distortion.translateY = jitterTy
            distortion.scaleX = jitterScaleX
            distortion.scaleY = jitterScaleY

        case "lean":
            resetTransformAndFilters()
            let progress = min(1.0, motionTimerMs / 100.0)
            let eased = 1.0 - pow(1.0 - progress, 4.0)
            distortion.skewX = (facingLeft ? -1.0 : 1.0) * eased * 25.0
            distortion.scaleY = 1.0 + eased * 0.3

        case "frantic":
            resetTransformAndFilters()
            if shouldStepJitter {
                jitterTx = Double.random(in: -20...20)
                jitterTy = Double.random(in: -20...20)
                jitterRotZ = Double.random(in: -15...15)
                jitterScaleX = Double.random(in: 0.5...1.5)
                jitterScaleY = Double.random(in: 0.5...1.5)
            }
            distortion.translateX = jitterTx
            distortion.translateY = jitterTy
            distortion.rotateZDeg = jitterRotZ
            distortion.scaleX = jitterScaleX
            distortion.scaleY = jitterScaleY

        case "violent":
            resetTransformAndFilters()
            if shouldStepJitter {
                jitterTx = Double.random(in: -40...40)
                jitterTy = Double.random(in: -40...40)
                jitterRotZ = Double.random(in: -60...60)
                jitterScaleX = Double.random(in: 0.2...2.2)
                jitterScaleY = Double.random(in: 0.2...2.2)
                jitterHue = Double.random(in: 0...360)
            }
            distortion.translateX = jitterTx
            distortion.translateY = jitterTy
            distortion.rotateZDeg = jitterRotZ
            distortion.scaleX = jitterScaleX
            distortion.scaleY = jitterScaleY
            distortion.hueRotateDeg = jitterHue
            distortion.contrast = 2.0

        case "frozen":
            resetTransformAndFilters()
            distortion.hueRotateDeg = 160.0
            distortion.brightness = 1.2
            distortion.saturate = 0.8

        case "shake":
            resetTransformAndFilters()
            distortion.skewX = sin(motionTimerMs * 0.05) * 10.0

        case "stretch":
            resetTransformAndFilters()
            let stretch = sin(motionTimerMs * 0.01) * 0.1
            distortion.scaleX = 1.0 - stretch * 0.5
            distortion.scaleY = 1.0 + stretch
            distortion.rotateXDeg = stretch * -50.0

        case "bounce":
            resetTransformAndFilters()
            let bounce = abs(sin(motionTimerMs * 0.01)) * 0.1
            distortion.scaleX = 1.0 + bounce * 0.5
            distortion.scaleY = 1.0 + bounce

        case "swing":
            resetTransformAndFilters()
            let swing = sin(motionTimerMs * 0.005)
            distortion.skewX = swing * 15.0
            distortion.scaleX = 1.0 + abs(swing) * 0.1
            distortion.scaleY = 1.0 + abs(swing) * 0.25

        case "fast_swing":
            resetTransformAndFilters()
            let fswing = sin(motionTimerMs * 0.01)
            distortion.skewX = fswing * 15.0
            distortion.scaleX = 1.0 + abs(fswing) * 0.1
            distortion.scaleY = 1.0 + abs(fswing) * 0.25

        case "dance":
            resetTransformAndFilters()
            let cycle = 2000.0
            if motionTimerMs >= cycle {
                motionType = "swing"
                motionTimerMs = 0
                return
            }
            let t = motionTimerMs.truncatingRemainder(dividingBy: cycle) / cycle
            distortion.translateX = sin(t * Double.pi * 2.0) * 100.0
            distortion.rotateYDeg = (1.0 - abs(t - 0.5) * 2.0) * 720.0
            distortion.hueRotateDeg = (motionTimerMs.truncatingRemainder(dividingBy: 500.0) / 500.0) * 360.0

        case "hop":
            resetTransformAndFilters()
            let dCycle = 600.0
            if motionTimerMs >= dCycle * 4.0 {
                motionType = "swing"
                motionTimerMs = 0
                return
            }
            let pt = motionTimerMs.truncatingRemainder(dividingBy: dCycle) / dCycle
            if pt < 0.15 {
                let squash = sin((pt / 0.15) * Double.pi) * 0.2
                distortion.scaleX = 1.0 + squash * 0.3
                distortion.scaleY = 1.0 - squash
            } else if pt < 0.65 {
                let height = sin(((pt - 0.15) / 0.5) * Double.pi)
                distortion.translateY = -height * 30.0
                let stretch = height * 0.15
                distortion.scaleX = 1.0 - stretch * 0.2
                distortion.scaleY = 1.0 + stretch
            } else if pt < 0.85 {
                let impact = sin(((pt - 0.65) / 0.2) * Double.pi) * 0.25
                distortion.scaleX = 1.0 + impact * 0.4
                distortion.scaleY = 1.0 - impact
            }

        case "jump":
            resetTransformAndFilters()
            let jumpCycle = 1200.0
            if motionTimerMs >= jumpCycle * 2.0 {
                motionType = "swing"
                motionTimerMs = 0
                return
            }
            let jt = motionTimerMs.truncatingRemainder(dividingBy: jumpCycle) / jumpCycle
            if jt < 0.15 {
                let squash = sin((jt / 0.15) * Double.pi) * 0.35
                distortion.scaleX = 1.0 + squash * 0.5
                distortion.scaleY = 1.0 - squash
            } else if jt < 0.65 {
                let height = sin(((jt - 0.15) / 0.5) * Double.pi)
                distortion.translateY = -height * 140.0
                let stretch = height > 0.8 ? (1.0 - height) * 0.4 : height * 0.3
                distortion.scaleX = 1.0 - stretch * 0.2
                distortion.scaleY = 1.0 + stretch
            } else if jt < 0.85 {
                let impact = sin(((jt - 0.65) / 0.2) * Double.pi) * 0.45
                distortion.scaleX = 1.0 + impact * 0.6
                distortion.scaleY = 1.0 - impact
            }

        case "ghost":
            resetTransformAndFilters()
            distortion.opacity = 0.4 + sin(motionTimerMs * 0.003) * 0.2
            distortion.translateX = sin(motionTimerMs * 0.002) * 20.0
            distortion.translateY = sin(motionTimerMs * 0.001) * 10.0 - 20.0
            distortion.skewX = sin(motionTimerMs * 0.002) * 10.0

        case "glitch":
            distortion.translateY = 0
            distortion.scaleY = 1.0
            distortion.rotateXDeg = 0
            distortion.rotateYDeg = 0
            distortion.rotateZDeg = 0
            distortion.opacity = 1.0
            distortion.saturate = 1.0
            distortion.contrast = 1.0
            if shouldStepJitter {
                if Double.random(in: 0..<1) < 0.15 {
                    glitchTx = Double.random(in: -25...25)
                    glitchSkewX = Double.random(in: -20...20)
                    jitterGlitchScaleX = Double.random(in: 0.8...1.2)
                } else {
                    glitchTx *= 0.7
                    glitchSkewX *= 0.7
                    jitterGlitchScaleX = 1.0
                }
                if Double.random(in: 0..<1) < 0.05 {
                    jitterHue = Double.random(in: 0...360)
                    jitterGlitchBright = 2.0
                } else {
                    jitterHue = nil
                    jitterGlitchBright = 1.0
                }
            }
            distortion.scaleX = jitterGlitchScaleX
            distortion.translateX = glitchTx
            distortion.skewX = glitchSkewX
            distortion.hueRotateDeg = jitterHue
            distortion.brightness = jitterGlitchBright

        default:
            distortion.skewX *= decayFactor
            distortion.rotateXDeg *= decayFactor
            distortion.rotateYDeg *= decayFactor
            distortion.rotateZDeg *= decayFactor
            distortion.translateX *= decayFactor
            distortion.translateY *= decayFactor
            distortion.scaleX += (1.0 - distortion.scaleX) * lerpFactor
            distortion.scaleY += (1.0 - distortion.scaleY) * lerpFactor
            distortion.hueRotateDeg = nil
            distortion.brightness = 1.0
            distortion.saturate = 1.0
            distortion.contrast = 1.0
            distortion.opacity = 1.0
        }
    }
}
