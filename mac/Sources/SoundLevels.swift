// Measures how loud the music is, so the panels can move with it.

import Accelerate
import AVFoundation
import MediaToolbox
import os

/// Listens in on the player and keeps the last second or so of levels, from bass to treble.
///
/// It has to be attached before a stream starts, or macOS never calls it. The measuring itself only
/// happens while `isWatching` is on, which is while a panel is open. Otherwise the sound passes straight through.
final class SoundLevels: @unchecked Sendable {
    static let bandCount = 12

    struct Reading {
        var time: CFTimeInterval = 0
        var bands = [Float](repeating: 0, count: SoundLevels.bandCount)
        var overall: Float = 0
    }

    private struct Shared {
        var isWatching = false
        var readings: [Reading] = []
    }

    private static let windowSize = 1024
    private let shared = OSAllocatedUnfairLock(initialState: Shared())

    // Only touched on the audio thread.
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                                     count: SoundLevels.windowSize, isHalfWindow: false)
    private var latest = Reading()
    private var loudest = [Float](repeating: -40, count: SoundLevels.bandCount)

    var isWatching: Bool {
        get { shared.withLock { $0.isWatching } }
        set {
            shared.withLock {
                $0.isWatching = newValue
                if !newValue { $0.readings = [] }
            }
        }
    }

    /// The levels right now, or nil when there's nothing to go on.
    func current() -> Reading? {
        let now = CACurrentMediaTime()
        return shared.withLock { state in
            guard let reading = state.readings.last(where: { $0.time <= now }) ?? state.readings.first,
                  abs(now - reading.time) < 1 else { return nil }
            return reading
        }
    }

    func attach(to item: AVPlayerItem) {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<SoundLevels>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: nil,
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr
                else { return }
                let levels = Unmanaged<SoundLevels>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue()
                if levels.isWatching { levels.measure(buffers, frames: framesOut.pointee) }
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                         kMTAudioProcessingTapCreationFlag_PreEffects, &tap) == noErr else {
            Unmanaged.passUnretained(self).release()
            return
        }
        let input = AVMutableAudioMixInputParameters(track: nil)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        item.audioMix = mix
    }

    private func measure(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard let buffer = UnsafeMutableAudioBufferListPointer(buffers).first, let data = buffer.mData else { return }
        // One buffer per channel is usual. If they're interleaved, step over the other channels.
        let step = max(1, Int(buffer.mNumberChannels))
        let samples = data.assumingMemoryBound(to: Float.self)
        let count = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / step)
        let start = CACurrentMediaTime()

        var fresh: [Reading] = []
        var offset = 0
        while offset + Self.windowSize <= count {
            let piece = (0..<Self.windowSize).map { samples[(offset + $0) * step] }
            fresh.append(analyze(piece, at: start + Double(offset) / 48_000))
            offset += Self.windowSize
        }
        shared.withLock { [fresh] state in
            state.readings.append(contentsOf: fresh)
            state.readings.removeFirst(max(0, state.readings.count - 60))
        }
    }

    private func analyze(_ samples: [Float], at time: CFTimeInterval) -> Reading {
        let half = Self.windowSize / 2
        var real = vDSP.multiply(samples, window)
        var imaginary = [Float](repeating: 0, count: Self.windowSize)
        var power = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realPointer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                var split = DSPSplitComplex(realp: realPointer.baseAddress!, imagp: imaginaryPointer.baseAddress!)
                if let setup = Self.complexSetup {
                    vDSP_fft_zip(setup, &split, 1, 10, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
                }
            }
        }

        latest.time = time
        for band in 0..<Self.bandCount {
            let range = Self.bandEdges[band]..<Self.bandEdges[band + 1]
            let decibels = 10 * log10(power[range].reduce(0, +) / Float(range.count) + 1e-9)
            // Each band is judged against its own recent peak, so quiet treble moves as much as loud bass.
            loudest[band] = max(decibels, loudest[band] - 0.04, -30)
            let level = max(0, min(1, 1 + (decibels - loudest[band]) / 24))
            latest.bands[band] = max(level, latest.bands[band] * 0.86)
        }
        latest.overall = latest.bands.reduce(0, +) / Float(Self.bandCount)
        return latest
    }

    private static let complexSetup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))
    /// Roughly even steps to the ear, from 50 Hz to 14 kHz.
    private static let bandEdges = [1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144, 215, 300]
}
