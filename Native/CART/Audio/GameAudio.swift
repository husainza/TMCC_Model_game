import AVFoundation
import Foundation

/// Lightweight procedural music bed + one-shot cues (no bundled audio assets).
@MainActor
final class GameAudio {
    private let engine = AVAudioEngine()
    private var sampleRate: Double = 44100
    private var phaseA: Double = 0
    private var phaseB: Double = 0
    private var t: Double = 0
    private var intensity: Double = 0.35
    private var muted = false
    private var started = false

    private lazy var sourceNode: AVAudioSourceNode = {
        AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            let sr = self.sampleRate
            let amp = self.muted ? 0.0 : 0.045 * self.intensity

            for buffer in abl {
                guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<frames {
                    self.t += 1.0 / sr
                    // Two slow detuned sines + soft pulse for "lab ambient"
                    let f1 = 110.0 + 8.0 * sin(self.t * 0.15)
                    let f2 = 164.8 + 6.0 * sin(self.t * 0.11 + 1.2)
                    self.phaseA += 2 * .pi * f1 / sr
                    self.phaseB += 2 * .pi * f2 / sr
                    if self.phaseA > 2 * .pi { self.phaseA -= 2 * .pi }
                    if self.phaseB > 2 * .pi { self.phaseB -= 2 * .pi }

                    let pad = sin(self.phaseA) * 0.55 + sin(self.phaseB) * 0.35
                    let breath = 0.65 + 0.35 * sin(self.t * 0.4)
                    // Gentle kick every ~1.6s
                    let beat = self.t.truncatingRemainder(dividingBy: 1.6)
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
            sampleRate = main.outputFormat(forBus: 0).sampleRate
            let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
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
    }

    func setMuted(_ value: Bool) {
        muted = value
    }

    func setIntensity(_ value: Double) {
        intensity = min(1.2, max(0.2, value))
    }

    func playDeploy(targeted: Bool) {
        blip(frequency: targeted ? 660 : 440, duration: 0.12, volume: 0.2)
    }

    func playPulse() {
        blip(frequency: 880, duration: 0.18, volume: 0.22)
    }

    func playKill() {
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
        guard started, !muted else { return }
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
        player.scheduleBuffer(buffer, completionHandler: { [weak self, weak player] in
            Task { @MainActor in
                guard let self, let player else { return }
                self.engine.disconnectNodeOutput(player)
                self.engine.detach(player)
            }
        })
        player.play()
    }
}
