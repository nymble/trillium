// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Holds the local voice for an audio engine: MIDI goes in from any thread,
// the engine's render block pulls samples without ever waiting. Accepts any
// SynthVoice (HandpanVoice, BellVoice, or a future Rust motion-synth FFI
// backend).

import Foundation

public final class VoiceSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var voice: (any SynthVoice)?
    /// Render thread only: the voice seen last time the lock was free.
    private var renderVoice: (any SynthVoice)?

    public init() {}

    /// Install (or remove) the voice. Main thread.
    public func install(_ v: (any SynthVoice)?) {
        lock.lock(); voice = v; lock.unlock()
    }

    public var current: (any SynthVoice)? {
        lock.lock(); defer { lock.unlock() }; return voice
    }

    /// Play one routed MIDI message. Any thread. Dropped if no voice is installed.
    public func handle(_ bytes: [UInt8]) {
        current?.handle(bytes)
    }

    /// Render thread: the voice to play now, without blocking.
    public func voiceForRender() -> (any SynthVoice)? {
        if lock.try() {
            renderVoice = voice
            lock.unlock()
        }
        return renderVoice
    }
}

#if canImport(AVFAudio)
import AVFAudio

extension VoiceSlot {
    /// Fill a non-interleaved float buffer list from the voice (the same
    /// signal on every channel), or with silence. For AVAudioSourceNode.
    public func fill(_ list: UnsafeMutablePointer<AudioBufferList>, frames: AVAudioFrameCount,
                     silence: UnsafeMutablePointer<ObjCBool>) {
        let abl = UnsafeMutableAudioBufferListPointer(list)
        guard let v = voiceForRender(), let first = abl.first?.mData,
              Int(abl[0].mDataByteSize) >= Int(frames) * MemoryLayout<Float>.size else {
            for b in abl { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
            silence.pointee = true
            return
        }
        v.render(first.assumingMemoryBound(to: Float.self), frames: Int(frames))
        let bytes = Int(frames) * MemoryLayout<Float>.size
        for i in 1..<abl.count {
            if let d = abl[i].mData { memcpy(d, first, min(bytes, Int(abl[i].mDataByteSize))) }
        }
        silence.pointee = false
    }
}
#endif

#if os(macOS) && canImport(AVFAudio)
/// The local voice on the Mac: its own small engine on the default output
/// (macOS has no background suspension, so no keep-alive is needed).
public final class LocalVoicePlayer {
    public let slot = VoiceSlot()
    public private(set) var lastError: String?
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var observer: NSObjectProtocol?
    private var wanted = false

    public init() {
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                                          queue: .main) { [weak self] _ in
            guard let self, self.wanted else { return }
            // The output device changed: rebuild at its rate.
            self.stop()
            self.wanted = true
            _ = self.start()
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    public var isRunning: Bool { engine.isRunning }

    /// Start or stop the voice.
    public func setActive(_ on: Bool) {
        wanted = on
        if on { _ = start() } else { stop() }
    }

    private func start() -> Bool {
        if engine.isRunning, slot.current != nil { return true }
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48_000, channels: 2) else {
            lastError = "no audio format"; return false
        }
        slot.install(BellVoice(sampleRate: fmt.sampleRate))
        if node == nil {
            let s = slot
            let n = AVAudioSourceNode(format: fmt) { silence, _, frames, list in
                s.fill(list, frames: frames, silence: silence)
                return noErr
            }
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: fmt)
            node = n
        }
        do {
            engine.prepare()
            try engine.start()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func stop() {
        wanted = false
        engine.stop()
        if let n = node { engine.detach(n); node = nil }
        slot.install(nil)
    }
}
#endif
