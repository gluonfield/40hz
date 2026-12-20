import AVFoundation
import Foundation

let clickRate = 40.0
let clickCarrier = 10_000.0
let clickOnSeconds = 0.001
let clickAmplitude = Float(0.35)
let framesPerFlash = 3
let brightFramesPerFlash = 2

func isBrightFrame(_ index: Int) -> Bool {
    let phase = index % framesPerFlash
    return phase < brightFramesPerFlash
}

func makeClickBuffer(sampleRate: Double, seconds: Double) -> AVAudioPCMBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
    let frameCount = AVAudioFrameCount(sampleRate * seconds)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
    buffer.frameLength = frameCount
    let left = buffer.floatChannelData![0]
    let right = buffer.floatChannelData![1]
    let period = sampleRate / clickRate
    let onCount = sampleRate * clickOnSeconds
    var index = 0
    while index < Int(frameCount) {
        let position = Double(index).truncatingRemainder(dividingBy: period)
        var sample = Float(0)
        if position < onCount {
            let time = Double(index) / sampleRate
            let wave = sin(2 * Double.pi * clickCarrier * time)
            sample = clickAmplitude * Float(wave)
        }
        left[index] = sample
        right[index] = sample
        index += 1
    }
    return buffer
}

struct StimulusCheck {
    let bursts: Int
    let brightCount: Int
    let darkCount: Int
}

func checkStimulus() -> StimulusCheck {
    let buffer = makeClickBuffer(sampleRate: 48_000, seconds: 1)
    let samples = buffer.floatChannelData![0]
    let bin = 48
    var bursts = 0
    var wasOn = false
    var start = 0
    while start + bin <= Int(buffer.frameLength) {
        var energy = Float(0)
        var offset = 0
        while offset < bin {
            let value = samples[start + offset]
            energy += value * value
            offset += 1
        }
        let on = energy / Float(bin) > 0.01
        if on && !wasOn {
            bursts += 1
        }
        wasOn = on
        start += bin
    }
    var bright = 0
    var dark = 0
    var frame = 0
    while frame < 120 {
        if isBrightFrame(frame) {
            bright += 1
        } else {
            dark += 1
        }
        frame += 1
    }
    return StimulusCheck(bursts: bursts, brightCount: bright, darkCount: dark)
}
