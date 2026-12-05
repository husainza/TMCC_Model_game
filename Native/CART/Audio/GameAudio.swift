import AVFoundation
import Foundation

/// Shared DSP / control state safe for the audio render thread + main thread.
private final class AudioBedState: @unchecked Sendable {
    var sampleRate: Double = 44100
    var phaseA: Double = 0
    var phaseB: Double = 0
    var t: Double = 0
    private let lock = NSLock()
    private var _muted = false
    private var _intensity = 0.35

    var muted: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _muted }
        set { lock.lock(); _muted = newValue; lock.unlock() }
    }

    var intensity: Double {
        get { lock.lock(); defer { lock.unlock() }; return _intensity }
        set { lock.lock(); _intensity = min(1.2, max(0.2, newValue)); lock.unlock() }
    }
}

/// Lightweight procedural music bed + one-shot cues (no bundled audio assets).
@MainActor
final class GameAudio {
    private let engine = AVAudioEngine()
    private let bed = AudioBedState()
    private var started = false
    private var sfxMuted = false
    private var activePlayers = 0
    private let maxPlayers = 6
    private var lastKillBlip: TimeInterval = 0

    private lazy var sourceNode: AVAudioSourceNode = {
        let bed = self.bed
        return AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            let sr = bed.sampleRate
            let amp = bed.muted ? 0.0 : 0.045 * bed.intensity

            for buffer in abl {
                guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<frames {
                    bed.t += 1.0 / sr
                    let f1 = 110.0 + 8.0 * sin(bed.t * 0.15)
                    let f2 = 164.8 + 6.0 * sin(bed.t * 0.11 + 1.2)
                    bed.phaseA += 2 * .pi * f1 / sr
                    bed.phaseB += 2 * .pi * f2 / sr
                    if bed.phaseA > 2 * .pi { bed.phaseA -= 2 * .pi }
                    if bed.phaseB > 2 * .pi { bed.phaseB -= 2 * .pi }

                    let pad = sin(bed.phaseA) * 0.55 + sin(bed.phaseB) * 0.35
                    let breath = 0.65 + 0.35 * sin(bed.t * 0.4)
                    let beat = bed.t.truncatingRemainder(dividingBy: 1.6)
                    let kick = beat < 0.08 ? sin(2 * .pi * 55 * beat) * (1 - beat / 0.08) * 0.5 : 0
                    ptr[i] = Float(pad * breath * amp + kick * amp * 1.4)
                }
            }
            return noErr
        }
    }()

    func start() {
        guard !started else { return }
        do {
            #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            let main = engine.mainMixerNode
            bed.sampleRate = main.outputFormat(forBus: 0).sampleRate
            let format = AVAudioFormat(standardFormatWithSampleRate: bed.sampleRate, channels: 1)!
            engine.attach(sourceNode)
            engine.connect(sourceNode, to: main, format: format)
            try engine.start()
            started = true
        } catch {
            started = false
        }
    }

    func stop() {
        engine.stop()
        started = false
        activePlayers = 0
    }

    func setMuted(_ value: Bool) {
        bed.muted = value
        sfxMuted = value
    }

    func setMusicMuted(_ value: Bool) {
        bed.muted = value
    }

    func setSfxMuted(_ value: Bool) {
        sfxMuted = value
    }

    func setIntensity(_ value: Double) {
        bed.intensity = value
    }

    func playDeploy(targeted: Bool) {
        blip(frequency: targeted ? 660 : 440, duration: 0.12, volume: 0.2)
    }

    func playPulse() {
        blip(frequency: 880, duration: 0.18, volume: 0.22)
    }

    func playKill() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastKillBlip > 0.06 else { return }
        lastKillBlip = now
        blip(frequency: 520, duration: 0.07, volume: 0.12)
    }

    func playSurge() {
        blip(frequency: 180, duration: 0.28, volume: 0.25)
    }

    func playWin() {
        blip(frequency: 523, duration: 0.15, volume: 0.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.blip(frequency: 659, duration: 0.15, volume: 0.2)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { [weak self] in
            self?.blip(frequency: 784, duration: 0.22, volume: 0.22)
        }
    }

    func playLose() {
        blip(frequency: 220, duration: 0.35, volume: 0.22)
    }

    private func blip(frequency: Double, duration: Double, volume: Double) {
        guard started, !sfxMuted, activePlayers < maxPlayers else { return }
        let sampleRate = bed.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.mainMixerNode.outputFormat(forBus: 0), frameCapacity: frameCount) else { return }
        buffer.frameLength = frameCount
        let channels = Int(buffer.format.channelCount)
        for ch in 0..<channels {
            guard let data = buffer.floatChannelData?[ch] else { continue }
            for i in 0..<Int(frameCount) {
                let env = 1 - Double(i) / Double(frameCount)
                let sample = sin(2 * .pi * frequency * Double(i) / sampleRate) * volume * env * env
                data[i] = Float(sample)
            }
        }
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        activePlayers += 1
        player.scheduleBuffer(buffer, completionHandler: { [weak self, weak player] in
            Task { @MainActor in
                guard let self, let player else { return }
                self.engine.disconnectNodeOutput(player)
                self.engine.detach(player)
                self.activePlayers = max(0, self.activePlayers - 1)
            }
        })
        player.play()
    }
}
